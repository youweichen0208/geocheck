from __future__ import annotations

import hashlib
import uuid
from pathlib import Path

JPEG_MAGIC = b"\xff\xd8\xff"


def storage_key(owner_id: str, experiment_id: str) -> str:
    return f"{owner_id}/{experiment_id}-{uuid.uuid4().hex}.jpg"


def storage_path(photo_dir: Path, key: str) -> Path:
    return photo_dir / key


def save(
    photo_dir: Path, owner_id: str, experiment_id: str, content: bytes
) -> tuple[str, str, int]:
    key = storage_key(owner_id, experiment_id)
    path = storage_path(photo_dir, key)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(content)
    return key, hashlib.sha256(content).hexdigest(), len(content)


def remove(photo_dir: Path, key: str) -> None:
    storage_path(photo_dir, key).unlink(missing_ok=True)
