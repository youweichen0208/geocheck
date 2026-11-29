from datetime import datetime, timedelta, timezone

from factories import ONE_PIXEL_JPEG, SYNTHETIC_TOKYO
from sqlalchemy import select

from app.models.experiment import Experiment
from app.services.retention import purge_expired


def iso_days_ago(days: int) -> str:
    moment = datetime.now(timezone.utc) - timedelta(days=days)
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def backdate(test_client, experiment_id: str, days: int) -> None:
    factory = test_client.app.state.session_factory
    with factory() as session:
        experiment = session.get(Experiment, experiment_id)
        experiment.created_at = iso_days_ago(days)
        session.commit()


def make_experiment(api, auth) -> str:
    created = api.post("/api/v1/experiments", json=SYNTHETIC_TOKYO, headers=auth).json()
    api.post(
        f"/api/v1/experiments/{created['id']}/photo",
        files={"file": ("photo.jpg", ONE_PIXEL_JPEG, "image/jpeg")},
        headers=auth,
    )
    return created["id"]


def test_purge_removes_expired_experiments_and_files(api, auth, tmp_path):
    old_id = make_experiment(api, auth)
    backdate(api, old_id, 8)
    settings = api.app.state.settings
    factory = api.app.state.session_factory

    with factory() as session:
        deleted = purge_expired(session, settings.photo_dir, settings.retention_days)

    assert deleted == [old_id]
    assert not list((tmp_path / "data" / "photos").rglob("*.jpg"))
    assert api.get(f"/api/v1/experiments/{old_id}", headers=auth).status_code == 404


def test_purge_keeps_recent_experiments(api, auth):
    recent_id = make_experiment(api, auth)
    settings = api.app.state.settings
    factory = api.app.state.session_factory

    with factory() as session:
        deleted = purge_expired(session, settings.photo_dir, settings.retention_days)
        assert deleted == []
        assert session.scalars(select(Experiment)).all()

    assert api.get(f"/api/v1/experiments/{recent_id}", headers=auth).status_code == 200


def test_purge_is_idempotent(api, auth):
    old_id = make_experiment(api, auth)
    backdate(api, old_id, 30)
    settings = api.app.state.settings
    factory = api.app.state.session_factory

    with factory() as session:
        assert purge_expired(session, settings.photo_dir, settings.retention_days) == [old_id]
    with factory() as session:
        assert purge_expired(session, settings.photo_dir, settings.retention_days) == []