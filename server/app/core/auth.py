import secrets

from fastapi import Request

from app.core.errors import ApiError

OWNER_ID = "local-owner"


def require_owner(request: Request) -> str:
    """Single shared token; ownership is constant for the POC."""
    header = request.headers.get("authorization", "")
    scheme, _, credential = header.partition(" ")
    expected = request.app.state.settings.api_token
    if scheme.lower() != "bearer" or not credential:
        raise ApiError(401, "unauthorized", "missing or invalid bearer token")
    if not secrets.compare_digest(credential, expected):
        raise ApiError(401, "unauthorized", "missing or invalid bearer token")
    return OWNER_ID