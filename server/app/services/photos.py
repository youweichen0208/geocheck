from __future__ import annotations

from fastapi import File, Request, Response, UploadFile
from sqlalchemy.orm import Session

from app.core.clock import utcnow_iso
from app.core.errors import ApiError
from app.core.ids import new_ulid
from app.models.samples import Photo
from app.repositories import experiments as repo
from app.services import storage


def upload_photo(
    experiment_id: str,
    request: Request,
    response: Response,
    file: UploadFile = File(...),
    owner_id: str = None,
    session: Session = None,
) -> dict:
    if file.content_type != "image/jpeg":
        raise ApiError(415, "unsupported_media_type", "only image/jpeg is accepted")
    settings = request.app.state.settings
    from app.db import begin_write

    # Read and validate before taking the cross-process write lock.
    content = file.file.read(settings.max_upload_bytes + 1)
    file.file.close()
    if len(content) > settings.max_upload_bytes:
        raise ApiError(
            413, "payload_too_large", "uploaded image exceeds the size limit"
        )
    from io import BytesIO

    from PIL import Image

    try:
        with Image.open(BytesIO(content)) as image:
            if (
                image.format != "JPEG"
                or image.width * image.height > settings.max_image_pixels
            ):
                raise ValueError("invalid image or pixel limit exceeded")
            image.load()
    except (OSError, ValueError, Image.DecompressionBombError) as exc:
        raise ApiError(
            415, "invalid_image", "invalid JPEG or pixel limit exceeded"
        ) from exc
    import hashlib

    from app.services import idempotency

    idempotency_key = idempotency.validate_key(request.headers.get("idempotency-key"))
    fingerprint = hashlib.sha256(
        (experiment_id + ":" + hashlib.sha256(content).hexdigest()).encode()
    ).hexdigest()
    begin_write(session)
    previous = idempotency.replay(
        session, owner_id, idempotency_key, "upload_photo", fingerprint
    )
    if previous is not None:
        response.status_code = 200
        return previous
    experiment = repo.get_experiment(session, owner_id, experiment_id)
    if experiment is None:
        raise ApiError(404, "not_found", "experiment not found")
    if repo.get_photo(session, experiment_id) is not None:
        raise ApiError(409, "photo_exists", "this experiment already has a photo")

    if repo.latest_evaluation(session, experiment_id) is None:
        raise ApiError(409, "invalid_state", "evaluate before uploading")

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
    result = {"sha256": digest, "size_bytes": size, "created_at": created_at}
    idempotency.remember(
        session,
        owner_id,
        idempotency_key,
        "upload_photo",
        fingerprint,
        experiment_id,
        result,
    )
    try:
        session.commit()
    except Exception:
        session.rollback()
        try:
            storage.remove(settings.photo_dir, key)
        except OSError:
            pass  # Orphan sweep retries after the one-hour grace period.
        raise

    return {"sha256": digest, "size_bytes": size, "created_at": created_at}
