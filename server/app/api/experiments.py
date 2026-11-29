from __future__ import annotations

import hashlib
import json

from fastapi import APIRouter, Depends, Query, Request, Response
from sqlalchemy.orm import Session

from app.api import serializers
from app.api.deps import get_session
from app.api.schemas import CreateExperimentRequest
from app.core.auth import require_owner
from app.core.clock import utcnow_iso
from app.core.errors import ApiError
from app.core.ids import new_ulid
from app.models.experiment import Experiment
from app.models.samples import IdempotencyRecord
from app.repositories import experiments as repo
from app.services import experiments as service
from app.services import storage
from app.services.client_ip import resolve_client_ip

router = APIRouter(prefix="/api/v1/experiments", tags=["experiments"])


def _detail(session: Session, experiment: Experiment) -> dict:
    evaluation = repo.latest_evaluation(session, experiment.id)
    return {
        "id": experiment.id,
        "mode": experiment.mode,
        "status": experiment.status,
        "fixture_id": experiment.fixture_id,
        "created_at": experiment.created_at,
        "updated_at": experiment.updated_at,
        "location_sample": serializers.location_payload(
            repo.location_sample(session, experiment.id)
        ),
        "network_sample": serializers.network_payload(
            repo.network_sample(session, experiment.id)
        ),
        "evaluation": serializers.evaluation_payload(evaluation),
        "photo": serializers.photo_payload(repo.get_photo(session, experiment.id)),
    }


def _load(session: Session, owner_id: str, experiment_id: str) -> Experiment:
    experiment = repo.get_experiment(session, owner_id, experiment_id)
    if experiment is None:
        raise ApiError(404, "not_found", "experiment not found")
    return experiment


def _payload_hash(payload: CreateExperimentRequest) -> str:
    canonical = json.dumps(
        payload.model_dump(mode="json"), sort_keys=True, separators=(",", ":")
    )
    return hashlib.sha256(canonical.encode()).hexdigest()


@router.get("")
def list_experiments(
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
    limit: int = Query(20, ge=1, le=50),
    cursor: str | None = Query(None),
) -> dict:
    page, next_cursor = repo.list_experiments(session, owner_id, limit, cursor)
    return {
        "items": [
            serializers.summary_payload(
                experiment, repo.latest_evaluation(session, experiment.id)
            )
            for experiment in page
        ],
        "next_cursor": next_cursor,
    }


@router.post("", status_code=201)
def create_experiment(
    payload: CreateExperimentRequest,
    request: Request,
    response: Response,
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    settings = request.app.state.settings
    idempotency_key = request.headers.get("idempotency-key")
    fingerprint = _payload_hash(payload) if idempotency_key else None

    if idempotency_key:
        record = repo.find_idempotency(
            session, owner_id, idempotency_key, repo.IDEMPOTENCY_SCOPE_CREATE
        )
        if record is not None:
            if record.request_hash != fingerprint:
                raise ApiError(
                    409, "idempotency_conflict", "same key with a different payload"
                )
            replay = repo.get_experiment(session, owner_id, record.resource_id)
            if replay is not None:
                response.status_code = 200
                return _detail(session, replay)

    experiment = service.create_experiment(
        session,
        owner_id=owner_id,
        payload=payload,
        fixtures=request.app.state.fixtures,
        client_ip=resolve_client_ip(request, settings.trusted_proxy_count),
        geoip=request.app.state.geoip,
        salt=settings.ip_hash_salt,
        idempotency_key=idempotency_key,
    )
    if idempotency_key:
        session.add(
            IdempotencyRecord(
                id=new_ulid(),
                owner_id=owner_id,
                key=idempotency_key,
                scope=repo.IDEMPOTENCY_SCOPE_CREATE,
                resource_id=experiment.id,
                status_code=201,
                request_hash=fingerprint,
                created_at=utcnow_iso(),
            )
        )
        session.commit()

    return _detail(session, experiment)


@router.post("/{experiment_id}/evaluate")
def evaluate_experiment(
    experiment_id: str,
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    experiment = _load(session, owner_id, experiment_id)
    row = service.evaluate_experiment(session, experiment)
    return serializers.evaluation_payload(row)


@router.get("/{experiment_id}")
def get_experiment(
    experiment_id: str,
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    return _detail(session, _load(session, owner_id, experiment_id))


@router.delete("/{experiment_id}", status_code=204)
def delete_experiment(
    experiment_id: str,
    request: Request,
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> Response:
    experiment = _load(session, owner_id, experiment_id)
    photo = repo.get_photo(session, experiment.id)
    if photo is not None:
        storage.remove(request.app.state.settings.photo_dir, photo.storage_key)
    session.delete(experiment)
    session.commit()
    return Response(status_code=204)