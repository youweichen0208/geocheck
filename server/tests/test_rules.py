import math

import pytest

from app.services.rules import RULE_VERSION, GeoIpSample, GpsSample, evaluate

CASES = [
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=30),
        GeoIpSample(lat=35.6895, lon=139.6917, radius_km=80),
        "compatible",
        None,
        id="full_overlap",
    ),
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=50),
        GeoIpSample(lat=-23.55, lon=-46.63, radius_km=50),
        "different",
        None,
        id="typical_difference",
    ),
    pytest.param(
        GpsSample(lat=0.0, lon=0.0, accuracy_m=30),
        GeoIpSample(lat=0.0, lon=0.70, radius_km=50),
        "compatible",
        "within_tolerance_band",
        id="just_outside_radius_within_band",
    ),
    pytest.param(
        GpsSample(lat=0.0, lon=0.0, accuracy_m=30),
        GeoIpSample(lat=0.0, lon=1.716, radius_km=50),
        "different",
        "distance_over_threshold",
        id="beyond_tolerance_band",
    ),
    pytest.param(
        None,
        GeoIpSample(lat=35.6895, lon=139.6917, radius_km=80),
        "unknown",
        "no_location",
        id="location_missing",
    ),
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=30),
        None,
        "unknown",
        "no_network",
        id="network_missing",
    ),
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=30),
        GeoIpSample(lat=None, lon=None, radius_km=None),
        "unknown",
        "geoip_unresolved",
        id="network_without_coordinates",
    ),
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=30),
        GeoIpSample(lat=35.6895, lon=139.6917, radius_km=None),
        "unknown",
        "geoip_no_radius",
        id="network_without_radius",
    ),
    pytest.param(
        GpsSample(lat=35.68, lon=139.76, accuracy_m=60_000),
        GeoIpSample(lat=35.6895, lon=139.6917, radius_km=80),
        "unknown",
        "gps_low_quality",
        id="low_quality_location",
    ),
    pytest.param(
        GpsSample(lat=90.0, lon=180.0, accuracy_m=10),
        GeoIpSample(lat=90.0, lon=180.0, radius_km=10),
        "compatible",
        None,
        id="extreme_coordinates",
    ),
]


@pytest.mark.parametrize("gps,geoip,expected_result,expected_reason", CASES)
def test_evaluation_matches_rule_table(gps, geoip, expected_result, expected_reason):
    evaluation = evaluate(gps, geoip)

    assert evaluation.result == expected_result
    assert evaluation.rule_version == RULE_VERSION
    if expected_reason is not None:
        assert expected_reason in evaluation.reasons


def test_every_evaluation_declares_radius_is_not_a_boundary():
    for gps, geoip, _result, _reason in [c.values[0:4] for c in CASES]:
        assert "radius_not_boundary" in evaluate(gps, geoip).reasons


def test_distance_is_reported_in_kilometres_for_decidable_cases():
    evaluation = evaluate(
        GpsSample(lat=0.0, lon=0.0, accuracy_m=30),
        GeoIpSample(lat=0.0, lon=1.0, radius_km=50),
    )

    expected = 6371.0088 * math.radians(1.0)
    assert evaluation.distance_km == pytest.approx(expected, abs=0.001)


def test_unknown_result_has_no_distance():
    evaluation = evaluate(None, GeoIpSample(lat=0.0, lon=0.0, radius_km=10))

    assert evaluation.distance_km is None


def test_accuracy_none_is_unknown_not_a_crash():
    evaluation = evaluate(
        GpsSample(lat=1.0, lon=1.0, accuracy_m=None),
        GeoIpSample(lat=1.0, lon=1.0, radius_km=10),
    )

    assert evaluation.result == "unknown"
    assert "gps_low_quality" in evaluation.reasons


def test_reasons_are_stable_and_ordered():
    evaluation = evaluate(
        GpsSample(lat=0.0, lon=0.0, accuracy_m=30),
        GeoIpSample(lat=0.0, lon=1.716, radius_km=50),
    )

    assert evaluation.reasons == ["distance_over_threshold", "radius_not_boundary"]