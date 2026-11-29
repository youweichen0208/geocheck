from __future__ import annotations

from datetime import datetime, timedelta, timezone
from pathlib import Path

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.experiment import Experiment
from app.models.samples import Photo
from app.services import storage


def purge_expired(
    session: Session,
    photo_dir: Path,
    retention_days: int,
    now: datetime | None = None,
) -> list[str]:
    """Delete experiments older than the retention window, files included."""
    cutoff = (now or datetime.now(timezone.utc)) - timedelta(days=retention_days)
    cutoff_iso = cutoff.strftime("%Y-%m-%dT%H:%M:%SZ")
    expired = list(
        session.scalars(
            select(Experiment).where(Experiment.created_at < cutoff_iso)
        ).all()
    )
    if not expired:
        return []

    photos = {
        photo.experiment_id: photo
        for photo in session.scalars(
            select(Photo).where(Photo.experiment_id.in_([row.id for row in expired]))
        ).all()
    }
    deleted: list[str] = []
    for experiment in expired:
        photo = photos.get(experiment.id)
        if photo is not None:
            storage.remove(photo_dir, photo.storage_key)
        session.delete(experiment)
        deleted.append(experiment.id)
    session.commit()
    return deleted