"""Idempotency helpers; caller holds the write transaction."""

import json

from app.core.clock import utcnow_iso
from app.core.errors import ApiError
from app.core.ids import new_ulid
from app.models.samples import IdempotencyRecord
from app.repositories.experiments import find_idempotency


def validate_key(key):
    if key is not None and (
        not 1 <= len(key) <= 128 or any(ord(c) < 33 or ord(c) > 126 for c in key)
    ):
        raise ApiError(422, "validation_error", "invalid Idempotency-Key")
    return key


def replay(session, owner, key, scope, fingerprint):
    if key is None:
        return None
    record = find_idempotency(session, owner, key, scope)
    if record is None:
        return None
    if record.deleted_at:
        raise ApiError(410, "resource_deleted", "original resource was deleted")
    if record.request_hash != fingerprint:
        raise ApiError(409, "idempotency_conflict", "same key with different content")
    if record.response_json is None:
        raise RuntimeError("idempotency record missing snapshot; run migration")
    return json.loads(record.response_json)


def remember(session, owner, key, scope, fingerprint, resource, result):
    if key is not None:
        session.add(
            IdempotencyRecord(
                id=new_ulid(),
                owner_id=owner,
                key=key,
                scope=scope,
                request_hash=fingerprint,
                resource_id=resource,
                status_code=201,
                created_at=utcnow_iso(),
                response_json=json.dumps(result),
            )
        )
