from __future__ import annotations

import json

from app.models.experiment import Experiment
from app.models.samples import Evaluation, LocationSample, NetworkSample


def location_payload(sample: LocationSample | None) -> dict | None:
    if sample is None:
        return None
    return {
        "lat": sample.lat,
        "lon": sample.lon,
        "accuracy_m": sample.accuracy_m,
        "source": sample.source,
        "permission_state": sample.permission_state,
        "captured_at": sample.captured_at,
    }


def network_payload(sample: NetworkSample | None) -> dict | None:
    if sample is None:
        return None
    return {
        "source": sample.source,
        "masked_ip": sample.masked_ip,
        "fixture_id": sample.fixture_id,
        "country": sample.country,
        "city": sample.city,
        "lat": sample.lat,
        "lon": sample.lon,
        "radius_km": sample.radius_km,
        "db_version": sample.db_version,
        "captured_at": sample.captured_at,
    }


def evaluation_payload(row: Evaluation | None) -> dict | None:
    if row is None:
        return None
    return {
        "result": row.result,
        "distance_km": row.distance_km,
        "rule_version": row.rule_version,
        "reasons": json.loads(row.reasons),
        "evaluated_at": row.evaluated_at,
    }


def summary_payload(experiment: Experiment, evaluation: Evaluation | None) -> dict:
    return {
        "id": experiment.id,
        "mode": experiment.mode,
        "status": experiment.status,
        "created_at": experiment.created_at,
        "evaluation": (
            {"result": evaluation.result} if evaluation is not None else None
        ),
    }

def photo_payload(photo) -> dict | None:
    if photo is None:
        return None
    return {
        "sha256": photo.sha256,
        "size_bytes": photo.size_bytes,
        "created_at": photo.created_at,
    }
