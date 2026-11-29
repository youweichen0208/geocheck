from __future__ import annotations

from fastapi import APIRouter, Depends, Request

from app.core.auth import require_owner

router = APIRouter(prefix="/api/v1/fixtures", tags=["fixtures"])


@router.get("")
def list_fixtures(request: Request, owner_id: str = Depends(require_owner)) -> dict:
    fixtures = request.app.state.fixtures
    return {"items": [fixture.as_payload() for fixture in fixtures.values()]}