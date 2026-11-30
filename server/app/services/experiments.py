from __future__ import annotations

import ipaddress
import json

from sqlalchemy.orm import Session

from app.api.schemas import CreateExperimentRequest
from app.core.clock import utcnow_iso
from app.core.errors import ApiError
from app.core.ids import new_ulid
from app.models.experiment import Experiment
from app.models.samples import Evaluation, LocationSample, NetworkSample
from app.repositories import experiments as repo
from app.services.client_ip import is_public
from app.services.fixtures import FIXTURE_DB_VERSION, Fixture
from app.services.masking import hash_ip, mask_ip
from app.services.rules import GeoIpSample, GpsSample, evaluate

_EXPECTED_LOCATION_SOURCE = {"observed": "device", "synthetic": "synthetic"}


def _invalid(field: str, message: str) -> ApiError:
    return ApiError(
        422, "validation_error", "request payload rejected", {field: message}
    )


def validate_payload(
    payload: CreateExperimentRequest, fixtures: dict[str, Fixture]
) -> Fixture | None:
    fixture: Fixture | None = None

    if payload.mode == "synthetic":
        if payload.fixture_id is None:
            raise _invalid("fixture_id", "required for synthetic experiments")
        fixture = fixtures.get(payload.fixture_id)
        if fixture is None:
            raise _invalid("fixture_id", "unknown fixture")
    elif payload.fixture_id is not None:
        raise _invalid("fixture_id", "not allowed for observed experiments")

    if payload.location is not None:
        expected = _EXPECTED_LOCATION_SOURCE[payload.mode]
        if payload.location.source != expected:
            raise _invalid(
                "location.source", f"must be '{expected}' for mode '{payload.mode}'"
            )
        if (
            payload.location.permission_state != "granted"
            or payload.permission_state not in (None, "granted")
        ):
            raise _invalid(
                "permission_state", "must be 'granted' when a location is provided"
            )
    elif payload.permission_state not in ("denied", "unavailable"):
        raise _invalid(
            "permission_state",
            "must be 'denied' or 'unavailable' when location is null",
        )

    return fixture


def _fixture_network_sample(
    fixture: Fixture, experiment_id: str, salt: str, captured_at: str
) -> NetworkSample:
    return NetworkSample(
        id=new_ulid(),
        experiment_id=experiment_id,
        source="fixture",
        masked_ip=mask_ip(fixture.ip),
        ip_hash=hash_ip(fixture.ip, salt),
        fixture_id=fixture.id,
        country=fixture.country,
        city=fixture.city,
        lat=fixture.lat,
        lon=fixture.lon,
        radius_km=fixture.radius_km,
        db_version=FIXTURE_DB_VERSION,
        captured_at=captured_at,
    )


def _observed_network_sample(
    experiment_id: str, client_ip: str, salt: str, geoip, captured_at: str
) -> NetworkSample:
    base = dict(
        id=new_ulid(),
        experiment_id=experiment_id,
        source="server_observed",
        masked_ip=mask_ip(client_ip),
        ip_hash=hash_ip(client_ip, salt),
        fixture_id=None,
        captured_at=captured_at,
    )
    if not is_public(ipaddress.ip_address(client_ip)):
        return NetworkSample(**base, db_version=geoip.db_version)

    result = geoip.lookup(client_ip)
    return NetworkSample(
        **base,
        country=result.country,
        city=result.city,
        lat=result.lat,
        lon=result.lon,
        radius_km=result.radius_km,
        db_version=geoip.db_version,
    )


def create_experiment(
    session: Session,
    *,
    owner_id: str,
    payload: CreateExperimentRequest,
    fixtures: dict[str, Fixture],
    client_ip: str | None,
    geoip,
    salt: str,
    idempotency_key: str | None = None,
) -> Experiment:
    fixture = validate_payload(payload, fixtures)
    if payload.mode == "observed" and client_ip is None:
        raise ApiError(
            422, "client_ip_unavailable", "cannot observe the client address"
        )

    now = utcnow_iso()
    experiment = Experiment(
        id=new_ulid(),
        owner_id=owner_id,
        mode=payload.mode,
        status="created",
        fixture_id=fixture.id if fixture else None,
        idempotency_key=idempotency_key,
        created_at=now,
        updated_at=now,
    )
    session.add(experiment)
    session.flush()

    if payload.location is not None:
        session.add(
            LocationSample(
                id=new_ulid(),
                experiment_id=experiment.id,
                lat=payload.location.lat,
                lon=payload.location.lon,
                accuracy_m=payload.location.accuracy_m,
                source=payload.location.source,
                permission_state=payload.location.permission_state,
                captured_at=payload.location.captured_at,
            )
        )

    if fixture is not None:
        session.add(_fixture_network_sample(fixture, experiment.id, salt, now))
    else:
        session.add(
            _observed_network_sample(experiment.id, client_ip, salt, geoip, now)
        )

    session.flush()
    return experiment


def evaluate_experiment(session: Session, experiment: Experiment) -> Evaluation:
    location = repo.location_sample(session, experiment.id)
    network = repo.network_sample(session, experiment.id)

    gps = (
        GpsSample(lat=location.lat, lon=location.lon, accuracy_m=location.accuracy_m)
        if location is not None
        else None
    )
    geoip_sample = (
        GeoIpSample(lat=network.lat, lon=network.lon, radius_km=network.radius_km)
        if network is not None
        else None
    )
    outcome = evaluate(gps, geoip_sample)

    evaluated_at = utcnow_iso()
    row = Evaluation(
        id=new_ulid(),
        experiment_id=experiment.id,
        result=outcome.result,
        distance_km=outcome.distance_km,
        rule_version=outcome.rule_version,
        reasons=json.dumps(outcome.reasons),
        evaluated_at=evaluated_at,
    )
    if experiment.status != "completed":
        experiment.status = "evaluated"
    experiment.updated_at = evaluated_at
    session.add(row)
    session.commit()
    return row
