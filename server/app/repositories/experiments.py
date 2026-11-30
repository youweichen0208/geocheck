from __future__ import annotations

import base64

from sqlalchemy import and_, or_, select
from sqlalchemy.orm import Session

from app.models.experiment import Experiment
from app.models.samples import (
    Evaluation,
    IdempotencyRecord,
    LocationSample,
    NetworkSample,
)

IDEMPOTENCY_SCOPE_CREATE = "create_experiment"


def encode_cursor(created_at: str, experiment_id: str) -> str:
    raw = f"{created_at}|{experiment_id}".encode()
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def decode_cursor(cursor: str) -> tuple[str, str]:
    from datetime import datetime

    from app.core.errors import ApiError

    try:
        padded = cursor + "=" * (-len(cursor) % 4)
        created_at, experiment_id = (
            base64.b64decode(padded, altchars=b"-_", validate=True).decode().split("|")
        )
        datetime.fromisoformat(created_at.replace("Z", "+00:00"))
        if len(experiment_id) != 26:
            raise ValueError("invalid id")
        return created_at, experiment_id
    except (ValueError, UnicodeError) as exc:
        raise ApiError(422, "validation_error", "invalid cursor") from exc


def get_experiment(
    session: Session, owner_id: str, experiment_id: str
) -> Experiment | None:
    return session.scalar(
        select(Experiment).where(
            Experiment.id == experiment_id, Experiment.owner_id == owner_id
        )
    )


def list_experiments(
    session: Session, owner_id: str, limit: int, cursor: str | None
) -> tuple[list[Experiment], str | None]:
    statement = select(Experiment).where(Experiment.owner_id == owner_id)
    if cursor:
        created_at, last_id = decode_cursor(cursor)
        statement = statement.where(
            or_(
                Experiment.created_at < created_at,
                and_(Experiment.created_at == created_at, Experiment.id < last_id),
            )
        )
    statement = statement.order_by(
        Experiment.created_at.desc(), Experiment.id.desc()
    ).limit(limit + 1)

    rows = list(session.scalars(statement).all())
    has_more = len(rows) > limit
    page = rows[:limit]
    next_cursor = encode_cursor(page[-1].created_at, page[-1].id) if has_more else None
    return page, next_cursor


def latest_evaluation(session: Session, experiment_id: str) -> Evaluation | None:
    return session.scalar(
        select(Evaluation)
        .where(Evaluation.experiment_id == experiment_id)
        .order_by(Evaluation.evaluated_at.desc(), Evaluation.id.desc())
        .limit(1)
    )


def location_sample(session: Session, experiment_id: str) -> LocationSample | None:
    return session.scalar(
        select(LocationSample).where(LocationSample.experiment_id == experiment_id)
    )


def network_sample(session: Session, experiment_id: str) -> NetworkSample | None:
    return session.scalar(
        select(NetworkSample).where(NetworkSample.experiment_id == experiment_id)
    )


def find_idempotency(
    session: Session, owner_id: str, key: str, scope: str
) -> IdempotencyRecord | None:
    return session.scalar(
        select(IdempotencyRecord).where(
            IdempotencyRecord.owner_id == owner_id,
            IdempotencyRecord.key == key,
            IdempotencyRecord.scope == scope,
        )
    )


def get_photo(session: Session, experiment_id: str):
    from app.models.samples import Photo

    return session.scalar(select(Photo).where(Photo.experiment_id == experiment_id))
