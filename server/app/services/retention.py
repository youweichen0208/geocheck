from datetime import datetime, timedelta, timezone
from pathlib import Path

from sqlalchemy import select

from app.core.clock import utcnow_iso
from app.db import begin_write
from app.models.experiment import Experiment
from app.models.samples import FileCleanup, IdempotencyRecord, Photo
from app.services import storage


def delete_resource(session, experiment, deleted_at=None):
    photo = session.scalar(select(Photo).where(Photo.experiment_id == experiment.id))
    if photo:
        session.add(FileCleanup(storage_key=photo.storage_key, created_at=utcnow_iso()))
    for record in session.scalars(
        select(IdempotencyRecord).where(IdempotencyRecord.resource_id == experiment.id)
    ):
        record.deleted_at = deleted_at or utcnow_iso()
        record.response_json = None
        record.request_hash = ""
        record.resource_id = ""
    session.delete(experiment)


def retry_cleanup(session, photo_dir):
    begin_write(session)
    for task in session.scalars(select(FileCleanup)).all():
        try:
            storage.remove(photo_dir, task.storage_key)
        except OSError:
            continue
        session.delete(task)
    session.commit()


def purge_expired(
    session, photo_dir: Path, retention_days: int, now=None, tombstone_days=7
):
    now = now or datetime.now(timezone.utc)
    cutoff = (now - timedelta(days=retention_days)).strftime("%Y-%m-%dT%H:%M:%SZ")
    begin_write(session)
    expired = list(
        session.scalars(select(Experiment).where(Experiment.created_at < cutoff))
    )
    deleted = [row.id for row in expired]
    for row in expired:
        delete_resource(session, row, now.strftime("%Y-%m-%dT%H:%M:%SZ"))
    tombstone_cutoff = (now - timedelta(days=tombstone_days)).strftime(
        "%Y-%m-%dT%H:%M:%SZ"
    )
    for record in session.scalars(
        select(IdempotencyRecord).where(IdempotencyRecord.deleted_at < tombstone_cutoff)
    ):
        session.delete(record)
    session.commit()
    retry_cleanup(session, photo_dir)
    # Hold the same lock as upload while identifying/removing abandoned files.
    begin_write(session)
    referenced = set(session.scalars(select(Photo.storage_key)))
    pending = set(session.scalars(select(FileCleanup.storage_key)))
    for path in photo_dir.rglob("*.jpg"):
        key = str(path.relative_to(photo_dir))
        if (
            key not in referenced | pending
            and path.stat().st_mtime < now.timestamp() - 3600
        ):
            session.add(FileCleanup(storage_key=key, created_at=utcnow_iso()))
    session.commit()
    retry_cleanup(session, photo_dir)
    return deleted
