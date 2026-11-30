import importlib.util
import json
import shutil
from pathlib import Path

from app.migrate import upgrade
from sqlalchemy import create_engine, text


def test_legacy_upgrade_and_restore(tmp_path):
    spec = importlib.util.spec_from_file_location(
        "baseline", Path(__file__).parents[1] / "migrations/versions/0001_baseline.py"
    )
    baseline = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(baseline)
    database = tmp_path / "old.sqlite"
    engine = create_engine(f"sqlite:///{database}")
    with engine.begin() as connection:
        for statement in baseline.statements:
            connection.exec_driver_sql(statement)
        connection.exec_driver_sql(
            "INSERT INTO experiments VALUES ('e', 'owner', 'observed', 'completed', NULL, 'k', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z')"
        )
        connection.exec_driver_sql(
            "INSERT INTO network_samples (id,experiment_id,source,masked_ip,ip_hash,captured_at) VALUES ('n','e','server_observed','1.2.3.*','hash','2026-01-01T00:00:00Z')"
        )
        connection.exec_driver_sql(
            "INSERT INTO idempotency_records VALUES ('i','owner','k','create_experiment','e',201,'hash','2026-01-01T00:00:00Z')"
        )
        connection.exec_driver_sql(
            "INSERT INTO idempotency_records VALUES ('j','owner','deleted','create_experiment','gone',201,'hash','2026-01-01T00:00:00Z')"
        )
    with engine.begin() as connection:
        connection.exec_driver_sql("INSERT INTO photos VALUES ('photo-id','e','owner/e.jpg', '" + 'a' * 64 + "',14,'2026-01-02T00:00:00Z')")
    photo = tmp_path / "photo.jpg"
    photo.write_bytes(b"original-photo")
    engine.dispose()
    shutil.copy2(database, tmp_path / "backup.sqlite")
    shutil.copy2(photo, tmp_path / "backup.jpg")
    upgrade(engine)
    upgrade(engine)
    with engine.connect() as connection:
        snapshot = json.loads(
            connection.execute(
                text("SELECT response_json FROM idempotency_records WHERE id='i'")
            ).scalar()
        )
        assert snapshot["status"] == "created"
        assert snapshot["evaluation"] is None and snapshot["photo"] is None
        assert connection.execute(
            text("SELECT deleted_at FROM idempotency_records WHERE id='j'")
        ).scalar()
        assert (
            connection.execute(text("SELECT status FROM experiments")).scalar()
            == "completed"
        )
    with engine.connect() as connection:
        assert connection.exec_driver_sql("SELECT storage_key FROM photos").scalar() == 'owner/e.jpg'
    assert photo.read_bytes() == b"original-photo"
    engine.dispose()
    shutil.copy2(tmp_path / "backup.sqlite", database)
    shutil.copy2(tmp_path / "backup.jpg", photo)
    with engine.connect() as connection:
        assert "response_json" not in [
            row[1]
            for row in connection.exec_driver_sql(
                "PRAGMA table_info(idempotency_records)"
            )
        ]
    with engine.connect() as connection:
        assert connection.exec_driver_sql("SELECT storage_key FROM photos").scalar() == 'owner/e.jpg'
    assert photo.read_bytes() == b"original-photo"


def test_unrecoverable_record_diagnosed_without_schema_change(tmp_path):
    import pytest

    spec = importlib.util.spec_from_file_location(
        "baseline", Path(__file__).parents[1] / "migrations/versions/0001_baseline.py"
    )
    baseline = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(baseline)
    engine = create_engine(f"sqlite:///{tmp_path / 'broken.sqlite'}")
    with engine.begin() as connection:
        for statement in baseline.statements:
            connection.exec_driver_sql(statement)
        connection.exec_driver_sql(
            "INSERT INTO idempotency_records VALUES ('broken-id','owner','k','unknown','gone',201,'hash','2026-01-01T00:00:00Z')"
        )
    for _ in range(2):
        with pytest.raises(RuntimeError, match="broken-id"):
            upgrade(engine)
    with engine.connect() as connection:
        assert "response_json" not in [
            row[1]
            for row in connection.exec_driver_sql(
                "PRAGMA table_info(idempotency_records)"
            )
        ]
        assert (
            connection.exec_driver_sql(
                "SELECT count(*) FROM idempotency_records"
            ).scalar()
            == 1
        )
