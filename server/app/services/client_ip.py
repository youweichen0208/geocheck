from __future__ import annotations

import ipaddress

from fastapi import Request

_PRIVATE_FLAGS = (
    "is_private",
    "is_loopback",
    "is_link_local",
    "is_reserved",
    "is_multicast",
    "is_unspecified",
)


def is_public(address: ipaddress.IPv4Address | ipaddress.IPv6Address) -> bool:
    return not any(getattr(address, flag) for flag in _PRIVATE_FLAGS)


def _valid(candidate: str | None) -> str | None:
    if not candidate:
        return None
    try:
        return str(ipaddress.ip_address(candidate.strip()))
    except ValueError:
        return None


def _peer(request: Request) -> str | None:
    client = request.client
    return _valid(client.host) if client else None


def resolve_client_ip(request: Request, trusted_proxy_count: int) -> str | None:
    """Rightmost trusted hop of X-Forwarded-For, else the socket peer.

    ``trusted_proxy_count == 0`` ignores the header entirely, so a direct
    connection cannot forge its own address. Nginx overwrites the header with
    ``$remote_addr``, hence one trusted hop in the compose deployment.
    """
    if trusted_proxy_count <= 0:
        return _peer(request)

    forwarded = request.headers.get("x-forwarded-for")
    if not forwarded:
        return _peer(request)

    hops = [hop.strip() for hop in forwarded.split(",") if hop.strip()]
    if len(hops) < trusted_proxy_count:
        return _peer(request)
    return _valid(hops[-trusted_proxy_count]) or _peer(request)