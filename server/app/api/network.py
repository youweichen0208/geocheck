from __future__ import annotations

import ipaddress

from fastapi import APIRouter, Depends, Request

from app.core.auth import require_owner
from app.core.clock import utcnow_iso
from app.services.client_ip import is_public, resolve_client_ip
from app.services.masking import mask_ip

router = APIRouter(prefix="/api/v1/network", tags=["network"])

_EMPTY_GEOLOCATION = {
    "country": None,
    "city": None,
    "lat": None,
    "lon": None,
    "radius_km": None,
}


@router.get("/observe")
def observe(request: Request, owner_id: str = Depends(require_owner)) -> dict:
    """Preview only: nothing is persisted, and no experiment evidence is created."""
    settings = request.app.state.settings
    geoip = request.app.state.geoip
    payload = {
        "source": "server_observed",
        "captured_at": utcnow_iso(),
        "preview_only": True,
        "db_version": geoip.db_version,
    }

    client_ip = resolve_client_ip(request, settings.trusted_proxy_count)
    if client_ip is None:
        return {
            **payload,
            "observed_ip_masked": None,
            "resolved": False,
            **_EMPTY_GEOLOCATION,
            "notes": ["client_ip_unknown"],
        }

    address = ipaddress.ip_address(client_ip)
    if not is_public(address):
        return {
            **payload,
            "observed_ip_masked": mask_ip(client_ip),
            "resolved": False,
            **_EMPTY_GEOLOCATION,
            "notes": ["private_address"],
        }

    result = geoip.lookup(client_ip)
    return {
        **payload,
        "observed_ip_masked": mask_ip(client_ip),
        "resolved": result.resolved,
        "country": result.country,
        "city": result.city,
        "lat": result.lat,
        "lon": result.lon,
        "radius_km": result.radius_km,
        "db_version": geoip.db_version,
        "notes": list(result.notes),
    }