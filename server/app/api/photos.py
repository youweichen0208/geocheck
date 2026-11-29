from __future__ import annotations

from fastapi import APIRouter, Depends, File, Request, UploadFile
from sqlalchemy.orm import Session

from app.api.deps import get_session
from app.core.auth import require_owner
from app.core.clock import utcnow_iso
from app.core.errors import ApiError
from app.core.ids import new_ulid
from app.models.samples import Photo
from app.repositories import experiments as repo
from app.services import storage

router = APIRouter(prefix="/api/v1/experiments", tags=["photos"])


@router.post("/{experiment_id}/photo", status_code=201)
async def upload_photo(
    experiment_id: str,
    request: Request,
    file: UploadFile = File(...),
    owner_id: str = Depends(require_owner),
    session: Session = Depends(get_session),
) -> dict:
    settings = request.app.state.settings
    experiment = repo.get_experiment(session, owner_id, experiment_id)
    if experiment is None:
        raise ApiError(404, "not_found", "experiment not found")
    if repo.get_photo(session, experiment_id) is not None:
        raise ApiError(409, "photo_exists", "this experiment already has a photo")

    if file.content_type != "image/jpeg":
        raise ApiError(415, "unsupported_media_type", "only image/jpeg is accepted")

    content = await file.read(settings.max_upload_bytes + 1)
    await file.close()
    if len(content) > settings.max_upload_bytes:
        raise ApiError(413, "payload_too_large", "uploaded image exceeds the size limit")
    if not content.startswith(storage.JPEG_MAGIC):
        raise ApiError(415, "invalid_image", "payload is not a JPEG image")

    key, digest, size = storage.save(
        settings.photo_dir, owner_id, experiment_id, content
    )
    created_at = utcnow_iso()
    session.add(
        Photo(
            id=new_ulid(),
            experiment_id=experiment_id,
            storage_key=key,
            sha256=digest,
            size_bytes=size,
            created_at=created_at,
        )
    )
    experiment.status = "completed"
    experiment.updated_at = created_at
    session.commit()

    return {"sha256": digest, "size_bytes": size, "created_at": created_at}