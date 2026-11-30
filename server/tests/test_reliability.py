import hashlib
from concurrent.futures import ThreadPoolExecutor

from factories import ONE_PIXEL_JPEG, SYNTHETIC_TOKYO

BASE = "/api/v1/experiments"


def test_snapshot_and_tombstone(api, auth):
    headers = {**auth, "Idempotency-Key": "create-key"}
    first = api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers)
    path = BASE + "/" + first.json()["id"]
    api.post(path + "/evaluate", headers=auth)
    replay = api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers)
    assert replay.status_code == 200
    assert replay.json() == first.json()
    assert api.delete(path, headers=auth).status_code == 204
    assert api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers).status_code == 410


def test_concurrent_create(api, auth):
    def create(_):
        return api.post(
            BASE, json=SYNTHETIC_TOKYO, headers={**auth, "Idempotency-Key": "race"}
        )

    with ThreadPoolExecutor(4) as pool:
        responses = list(pool.map(create, range(4)))
    assert sorted(r.status_code for r in responses) == [200, 200, 200, 201]
    assert len({r.json()["id"] for r in responses}) == 1


def test_upload_replay_and_delete(api, auth, tmp_path):
    experiment = api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()
    path = BASE + "/" + experiment["id"]
    api.post(path + "/evaluate", headers=auth)

    def upload(_):
        return api.post(
            path + "/photo",
            files={"file": ("p.jpg", ONE_PIXEL_JPEG, "image/jpeg")},
            headers={**auth, "Idempotency-Key": "photo-race"},
        )

    with ThreadPoolExecutor(4) as pool:
        responses = list(pool.map(upload, range(4)))
    assert sorted(r.status_code for r in responses) == [200, 200, 200, 201]
    assert all(r.json() == responses[0].json() for r in responses)
    files = list((tmp_path / "data/photos").rglob("*.jpg"))
    assert len(files) == 1
    assert (
        hashlib.sha256(files[0].read_bytes()).hexdigest()
        == responses[0].json()["sha256"]
    )
    api.delete(path, headers=auth)
    assert upload(0).status_code == 410


def test_cleanup_failure_is_retried(api, auth, tmp_path, monkeypatch):
    from app.services import storage
    from app.services.retention import retry_cleanup

    experiment = api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()
    path = BASE + "/" + experiment["id"]
    api.post(path + "/evaluate", headers=auth)
    api.post(
        path + "/photo",
        files={"file": ("p.jpg", ONE_PIXEL_JPEG, "image/jpeg")},
        headers=auth,
    )
    original = storage.remove

    def fail(*args):
        raise OSError("injected unlink failure")

    monkeypatch.setattr(storage, "remove", fail)
    assert api.delete(path, headers=auth).status_code == 204
    assert list((tmp_path / "data/photos").rglob("*.jpg"))
    monkeypatch.setattr(storage, "remove", original)
    with api.app.state.session_factory() as session:
        retry_cleanup(session, tmp_path / "data/photos")
    assert not list((tmp_path / "data/photos").rglob("*.jpg"))


def test_different_concurrent_photos_never_overwrite(api, auth, tmp_path):
    from io import BytesIO

    from PIL import Image

    image = BytesIO()
    Image.new("RGB", (2, 2), "red").save(image, format="JPEG")
    contents = [ONE_PIXEL_JPEG, image.getvalue()]
    experiment = api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()
    path = BASE + "/" + experiment["id"]
    api.post(path + "/evaluate", headers=auth)

    def upload(content):
        return api.post(
            path + "/photo",
            files={"file": ("p.jpg", content, "image/jpeg")},
            headers=auth,
        )

    with ThreadPoolExecutor(2) as pool:
        responses = list(pool.map(upload, contents))
    assert sorted(r.status_code for r in responses) == [201, 409]
    winner = next(r.json() for r in responses if r.status_code == 201)
    files = list((tmp_path / "data/photos").rglob("*.jpg"))
    assert len(files) == 1
    assert hashlib.sha256(files[0].read_bytes()).hexdigest() == winner["sha256"]
    assert api.get(path, headers=auth).json()["photo"]["sha256"] == winner["sha256"]


def test_commit_failure_cleans_upload(api, auth, tmp_path, monkeypatch):
    import pytest
    from sqlalchemy.orm import Session

    experiment = api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()
    path = BASE + "/" + experiment["id"]
    api.post(path + "/evaluate", headers=auth)

    def fail(session):
        session.flush()
        raise RuntimeError("injected commit failure")

    with monkeypatch.context() as patch:
        patch.setattr(Session, "commit", fail)
        with pytest.raises(RuntimeError, match="injected commit failure"):
            api.post(
                path + "/photo",
                files={"file": ("p.jpg", ONE_PIXEL_JPEG, "image/jpeg")},
                headers=auth,
            )
    assert not list((tmp_path / "data/photos").rglob("*.jpg"))
    assert api.get(path, headers=auth).json()["photo"] is None


def test_invalid_inputs_are_structured(api, auth):
    import copy

    for change in ["permission", "time"]:
        payload = copy.deepcopy(SYNTHETIC_TOKYO)
        payload["location"][
            "permission_state" if change == "permission" else "captured_at"
        ] = "denied" if change == "permission" else "not-a-time"
        response = api.post(BASE, json=payload, headers=auth)
        assert response.status_code == 422
        assert response.json()["error"]["code"] == "validation_error"
    assert api.get(BASE + "?cursor=garbage", headers=auth).status_code == 422
    assert (
        api.post(
            BASE, json=SYNTHETIC_TOKYO, headers={**auth, "Idempotency-Key": " "}
        ).status_code
        == 422
    )


def test_lock_timeout_is_retryable(api, auth):
    import pytest
    from app.core.errors import ApiError
    from app.db import begin_write
    from sqlalchemy import text
    from sqlalchemy.orm import Session

    engine = api.app.state.session_factory.kw["bind"]
    with engine.connect() as blocker:
        blocker.exec_driver_sql("BEGIN IMMEDIATE")
        with Session(engine) as contender:
            contender.execute(text("PRAGMA busy_timeout=1"))
            with pytest.raises(ApiError) as error:
                begin_write(contender)
            assert error.value.status_code == 503
            assert error.value.code == "database_busy"
        blocker.rollback()


def test_expiry_clears_snapshot_and_tombstone_can_expire(api, auth, tmp_path):
    from datetime import datetime, timedelta, timezone

    from app.models.experiment import Experiment
    from app.models.samples import IdempotencyRecord
    from app.services.retention import purge_expired
    from sqlalchemy import select

    headers = {**auth, "Idempotency-Key": "expiry"}
    first = api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers).json()
    now = datetime.now(timezone.utc)
    with api.app.state.session_factory() as session:
        row = session.get(Experiment, first["id"])
        row.created_at = (now - timedelta(days=8)).strftime("%Y-%m-%dT%H:%M:%SZ")
        session.commit()
        purge_expired(session, tmp_path / "data/photos", 7, now=now)
        record = session.scalar(select(IdempotencyRecord))
        assert (
            record.response_json is None
            and record.request_hash == ""
            and record.resource_id == ""
        )
    assert api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers).status_code == 410
    with api.app.state.session_factory() as session:
        purge_expired(session, tmp_path / "data/photos", 7, now=now + timedelta(days=8))
    assert api.post(BASE, json=SYNTHETIC_TOKYO, headers=headers).status_code == 201


def test_create_commit_failure_is_atomic(api, auth, monkeypatch):
    import pytest
    from app.models.experiment import Experiment
    from app.models.samples import IdempotencyRecord, LocationSample, NetworkSample
    from sqlalchemy import func, select
    from sqlalchemy.orm import Session

    def fail(session):
        session.flush()
        raise RuntimeError("commit failure")

    with monkeypatch.context() as patch:
        patch.setattr(Session, "commit", fail)
        with pytest.raises(RuntimeError, match="commit failure"):
            api.post(
                BASE,
                json=SYNTHETIC_TOKYO,
                headers={**auth, "Idempotency-Key": "atomic"},
            )
    with api.app.state.session_factory() as session:
        for model in [Experiment, NetworkSample, LocationSample, IdempotencyRecord]:
            assert session.scalar(select(func.count()).select_from(model)) == 0


def test_pixels_and_truncation_rejected(api, auth):
    experiment = api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()
    path = BASE + "/" + experiment["id"] + "/photo"
    assert (
        api.post(
            path,
            files={"file": ("p.jpg", ONE_PIXEL_JPEG[:-4], "image/jpeg")},
            headers=auth,
        ).status_code
        == 415
    )
    api.app.state.settings.max_image_pixels = 0
    assert (
        api.post(
            path, files={"file": ("p.jpg", ONE_PIXEL_JPEG, "image/jpeg")}, headers=auth
        ).status_code
        == 415
    )


def test_upload_fingerprint_includes_resource_and_bytes(api, auth):
    from io import BytesIO

    from PIL import Image

    headers = {**auth, "Idempotency-Key": "upload-conflict"}
    ids = [
        api.post(BASE, json=SYNTHETIC_TOKYO, headers=auth).json()["id"]
        for _ in range(2)
    ]
    for id in ids:
        api.post(BASE + "/" + id + "/evaluate", headers=auth)

    def upload(id, content):
        return api.post(
            BASE + "/" + id + "/photo",
            files={"file": ("p.jpg", content, "image/jpeg")},
            headers=headers,
        )

    assert upload(ids[0], ONE_PIXEL_JPEG).status_code == 201
    assert upload(ids[1], ONE_PIXEL_JPEG).status_code == 409
    image = BytesIO()
    Image.new("RGB", (2, 2), "blue").save(image, "JPEG")
    assert upload(ids[0], image.getvalue()).status_code == 409


def test_orphan_sweep_preserves_recent_files(api, tmp_path):
    import os
    import time

    from app.services.retention import purge_expired

    directory = tmp_path / "data/photos"
    old = directory / "abandoned.jpg"
    recent = directory / "recent.jpg"
    old.write_bytes(ONE_PIXEL_JPEG)
    recent.write_bytes(ONE_PIXEL_JPEG)
    os.utime(old, (time.time() - 7200, time.time() - 7200))
    with api.app.state.session_factory() as session:
        purge_expired(session, directory, 7)
    assert not old.exists()
    assert recent.exists()


def test_cross_process_writer_lock(api, auth):
    import subprocess
    import sys

    from app.db import begin_write

    database = str(api.app.state.settings.db_path)
    with api.app.state.session_factory() as session:
        begin_write(session)
        result = subprocess.run(
            [
                sys.executable,
                "-c",
                """
import sqlite3, sys
connection = sqlite3.connect(sys.argv[1], timeout=0.01)
try:
    connection.execute('BEGIN IMMEDIATE')
except sqlite3.OperationalError as error:
    assert 'locked' in str(error)
    sys.exit(0)
sys.exit(1)
""",
                database,
            ],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 0, result.stderr
        session.rollback()


def test_utc_normalization_and_permission_agreement(api, auth):
    import copy

    payload = copy.deepcopy(SYNTHETIC_TOKYO)
    payload["location"]["captured_at"] = "2026-11-29T18:00:00+08:00"
    result = api.post(BASE, json=payload, headers=auth)
    assert result.status_code == 201
    assert result.json()["location_sample"]["captured_at"] == "2026-11-29T10:00:00Z"
    payload["permission_state"] = "denied"
    assert api.post(BASE, json=payload, headers=auth).status_code == 422


def test_commit_lock_timeout_rolls_back(api):
    import sqlite3

    import pytest
    from app.core.errors import ApiError
    from app.db import begin_write
    from sqlalchemy import text

    reader = sqlite3.connect(api.app.state.settings.db_path)
    try:
        reader.execute("BEGIN")
        reader.execute("SELECT * FROM experiments").fetchall()
        with api.app.state.session_factory() as writer:
            writer.execute(text("PRAGMA busy_timeout=1"))
            begin_write(writer)
            writer.execute(
                text(
                    "INSERT INTO file_cleanup VALUES ('rollback.jpg', '2026-11-30T00:00:00Z')"
                )
            )
            with pytest.raises(ApiError) as error:
                writer.commit()
            assert error.value.status_code == 503
            assert not writer.in_transaction()
        reader.rollback()
        assert reader.execute("SELECT count(*) FROM file_cleanup").fetchone()[0] == 0
    finally:
        reader.close()
