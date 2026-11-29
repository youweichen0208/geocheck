from __future__ import annotations

import datetime
from dataclasses import dataclass
from pathlib import Path

import maxminddb


@dataclass(frozen=True)
class GeoIpResult:
    resolved: bool
    country: str | None = None
    city: str | None = None
    lat: float | None = None
    lon: float | None = None
    radius_km: float | None = None
    notes: tuple[str, ...] = ()


class GeoIpService:
    """Reads a MaxMind database if present; degrades to unresolved otherwise."""

    def __init__(self, path: Path, opener=maxminddb.open_database) -> None:
        self.path = path
        self.loaded = False
        self.db_version: str | None = None
        self._reader = None
        self._opener = opener
        self._open()

    def _open(self) -> None:
        try:
            reader = self._opener(str(self.path))
        except (OSError, ValueError, maxminddb.InvalidDatabaseError):
            self.loaded = False
            self.db_version = None
            self._reader = None
            return
        metadata = reader.metadata()
        built = datetime.datetime.fromtimestamp(
            metadata.build_epoch, datetime.timezone.utc
        ).strftime("%Y-%m-%d")
        self.db_version = f"{metadata.database_type} {built}"
        self._reader = reader
        self.loaded = True

    def lookup(self, ip: str) -> GeoIpResult:
        if not self.loaded:
            return GeoIpResult(resolved=False, notes=("geoip_unavailable",))
        try:
            record = self._reader.get(ip)
        except (ValueError, maxminddb.InvalidDatabaseError):
            record = None
        if not isinstance(record, dict):
            return GeoIpResult(resolved=False, notes=("geoip_unresolved",))

        city = ((record.get("city") or {}).get("names") or {}).get("en")
        country = (record.get("country") or {}).get("iso_code")
        location = record.get("location") or {}
        lat = location.get("latitude")
        lon = location.get("longitude")
        radius = location.get("accuracy_radius")

        if lat is None or lon is None:
            return GeoIpResult(
                resolved=False,
                country=country,
                city=city,
                notes=("geoip_unresolved",),
            )
        notes = () if radius is not None else ("geoip_no_radius",)
        return GeoIpResult(
            resolved=True,
            country=country,
            city=city,
            lat=float(lat),
            lon=float(lon),
            radius_km=float(radius) if radius is not None else None,
            notes=notes,
        )