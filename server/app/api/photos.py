from __future__ import annotations

from fastapi import APIRouter, Depends, File, Request, Response, UploadFile
from sqlalchemy.orm import Session

from app.api.deps import get_session
from app.core.auth import require_owner

router = APIRouter(prefix="/api/v1/experiments", tags=["photos"])


@router.post("/{experiment_id}/photo", status_code=201)
def upload_photo(
    experiment_id: str,
    request: Request,
    response: Response,
    file: UploadFile = File(...),
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    from app.services.photos import upload_photo as operation

    return operation(experiment_id, request, response, file, owner_id, session)
