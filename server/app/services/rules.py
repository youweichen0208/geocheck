"""Consistency rule engine — pure functions, no IO, no clock.

GeoIP radius is an estimation area, never a hard boundary. Every evaluation
carries ``radius_not_boundary`` so the interpretation travels with the record.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

RULE_VERSION = "geocheck-rule/1"
EARTH_RADIUS_KM = 6371.0088
MIN_DIFFERENCE_KM = 50.0
MAX_USABLE_ACCURACY_M = 50_000.0

REASON_RADIUS_NOT_BOUNDARY = "radius_not_boundary"


@dataclass(frozen=True)
class GpsSample:
    lat: float
    lon: float
    accuracy_m: float | None


@dataclass(frozen=True)
class GeoIpSample:
    lat: float | None
    lon: float | None
    radius_km: float | None


@dataclass(frozen=True)
class Evaluation:
    result: str
    distance_km: float | None
    rule_version: str
    reasons: list[str]


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    delta_phi = phi2 - phi1
    delta_lambda = math.radians(lon2 - lon1)
    a = (
        math.sin(delta_phi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2) ** 2
    )
    return 2 * EARTH_RADIUS_KM * math.asin(min(1.0, math.sqrt(a)))


def _unknown(reason: str) -> Evaluation:
    return Evaluation(
        result="unknown",
        distance_km=None,
        rule_version=RULE_VERSION,
        reasons=[reason, REASON_RADIUS_NOT_BOUNDARY],
    )


def _decidable(result: str, distance_km: float, reasons: list[str]) -> Evaluation:
    return Evaluation(
        result=result,
        distance_km=round(distance_km, 3),
        rule_version=RULE_VERSION,
        reasons=[*reasons, REASON_RADIUS_NOT_BOUNDARY],
    )


def evaluate(gps: GpsSample | None, geoip: GeoIpSample | None) -> Evaluation:
    if gps is None:
        return _unknown("no_location")
    if geoip is None:
        return _unknown("no_network")
    if geoip.lat is None or geoip.lon is None:
        return _unknown("geoip_unresolved")
    if geoip.radius_km is None:
        return _unknown("geoip_no_radius")
    if (
        gps.accuracy_m is None
        or not math.isfinite(gps.accuracy_m)
        or gps.accuracy_m < 0
        or gps.accuracy_m > MAX_USABLE_ACCURACY_M
    ):
        return _unknown("gps_low_quality")

    distance = haversine_km(gps.lat, gps.lon, geoip.lat, geoip.lon)
    gps_radius = gps.accuracy_m / 1000
    overshoot = distance - (gps_radius + geoip.radius_km)

    if overshoot <= 0:
        return _decidable("compatible", distance, [])
    if overshoot >= max(MIN_DIFFERENCE_KM, 2 * gps_radius):
        return _decidable("different", distance, ["distance_over_threshold"])
    return _decidable("compatible", distance, ["within_tolerance_band"])