from __future__ import annotations

import hashlib
import json

from fastapi import Request, Response
from sqlalchemy.orm import Session

from app.api import serializers
from app.api.schemas import CreateExperimentRequest
from app.core.errors import ApiError
from app.models.experiment import Experiment
from app.repositories import experiments as repo
from app.services import experiments as service
from app.services.client_ip import resolve_client_ip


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


def create_experiment(
    payload: CreateExperimentRequest,
    request: Request,
    response: Response,
    owner_id: str = None,
    session: Session = None,
) -> dict:
    from app.db import begin_write

    begin_write(session)
    settings = request.app.state.settings
    idempotency_key = request.headers.get("idempotency-key")
    from app.services import idempotency

    idempotency.validate_key(idempotency_key)
    fingerprint = _payload_hash(payload)
    previous = idempotency.replay(
        session, owner_id, idempotency_key, repo.IDEMPOTENCY_SCOPE_CREATE, fingerprint
    )
    if previous is not None:
        response.status_code = 200
        return previous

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
    result = _detail(session, experiment)
    idempotency.remember(
        session,
        owner_id,
        idempotency_key,
        repo.IDEMPOTENCY_SCOPE_CREATE,
        fingerprint,
        experiment.id,
        result,
    )
    session.commit()
    return result


def evaluate_experiment(
    experiment_id: str,
    owner_id: str = None,
    session: Session = None,
) -> dict:
    from app.db import begin_write

    begin_write(session)
    experiment = _load(session, owner_id, experiment_id)
    row = service.evaluate_experiment(session, experiment)
    return serializers.evaluation_payload(row)


def delete_experiment(
    experiment_id: str,
    request: Request,
    owner_id: str = None,
    session: Session = None,
) -> Response:
    from app.db import begin_write

    begin_write(session)
    experiment = _load(session, owner_id, experiment_id)
    from app.services.retention import delete_resource, retry_cleanup

    delete_resource(session, experiment)
    session.commit()
    retry_cleanup(session, request.app.state.settings.photo_dir)
    return Response(status_code=204)
