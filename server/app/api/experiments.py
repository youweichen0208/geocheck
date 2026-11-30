from __future__ import annotations

from fastapi import APIRouter, Depends, Query, Request, Response
from sqlalchemy.orm import Session

from app.api import serializers
from app.api.deps import get_session
from app.api.schemas import CreateExperimentRequest
from app.core.auth import require_owner
from app.repositories import experiments as repo

router = APIRouter(prefix="/api/v1/experiments", tags=["experiments"])


from app.services.operations import _detail, _load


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
    from app.services.operations import create_experiment as operation

    return operation(payload, request, response, owner_id, session)


@router.post("/{experiment_id}/evaluate")
def evaluate_experiment(
    experiment_id: str,
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    from app.services.operations import evaluate_experiment as operation

    return operation(experiment_id, owner_id, session)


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
    from app.services.operations import delete_experiment as operation

    return operation(experiment_id, request, owner_id, session)
