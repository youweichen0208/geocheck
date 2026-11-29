import pathlib
import shutil

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app
from app.services.geoip import GeoIpService

TOKEN = "test-token"
AUTH = {"Authorization": f"Bearer {TOKEN}"}
MMDB = pathlib.Path(__file__).parent / "fixtures" / "GeoIP2-City-Test.mmdb"


def build_app(tmp_path, *, with_geoip: bool, trusted_proxy_count: int = 0):
    settings = Settings(
        api_token=TOKEN,
        ip_hash_salt="test-salt",
        data_dir=tmp_path / "data",
        trusted_proxy_count=trusted_proxy_count,
    )
    if with_geoip:
        settings.geoip_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(MMDB, settings.geoip_path)
    return create_app(settings)


def observe(app, peer_ip: str, headers: dict | None = None):
    with TestClient(app, client=(peer_ip, 12345)) as test_client:
        return test_client.get(
            "/api/v1/network/observe", headers={**AUTH, **(headers or {})}
        )


def test_forwarded_for_is_ignored_when_no_proxy_is_trusted(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=0)

    body = observe(app, "81.2.69.142", {"X-Forwarded-For": "8.8.8.8"}).json()

    assert body["observed_ip_masked"] == "81.2.69.x"
    assert body["source"] == "server_observed"


def test_forwarded_for_is_used_when_one_proxy_is_trusted(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=1)

    body = observe(app, "10.1.1.1", {"X-Forwarded-For": "81.2.69.142"}).json()

    assert body["observed_ip_masked"] == "81.2.69.x"


def test_forwarded_chain_uses_the_rightmost_trusted_hop(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=1)

    body = observe(app, "10.1.1.1", {"X-Forwarded-For": "6.6.6.6, 81.2.69.142"}).json()

    assert body["observed_ip_masked"] == "81.2.69.x"


def test_malformed_forwarded_for_falls_back_to_peer(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=1)

    body = observe(app, "81.2.69.142", {"X-Forwarded-For": "not-an-ip"}).json()

    assert body["observed_ip_masked"] == "81.2.69.x"


def test_private_peer_is_reported_unresolved(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=0)

    body = observe(app, "10.0.0.5").json()

    assert body["resolved"] is False
    assert "private_address" in body["notes"]
    assert body["country"] is None
    assert body["lat"] is None


def test_missing_database_degrades_without_failing(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=0)

    response = observe(app, "81.2.69.142")

    assert response.status_code == 200
    body = response.json()
    assert body["resolved"] is False
    assert "geoip_unavailable" in body["notes"]
    with TestClient(app) as test_client:
        assert test_client.get("/healthz").json()["geoip"]["loaded"] is False


@pytest.mark.skipif(not MMDB.exists(), reason="test GeoIP database not present")
def test_public_peer_resolves_against_real_database(tmp_path):
    app = build_app(tmp_path, with_geoip=True, trusted_proxy_count=0)

    body = observe(app, "81.2.69.142").json()

    assert body["resolved"] is True
    assert body["country"] == "GB"
    assert body["city"] == "London"
    assert body["lat"] == pytest.approx(51.5074, abs=0.01)
    assert body["lon"] == pytest.approx(-0.1198, abs=0.01)
    assert body["radius_km"] and body["radius_km"] > 0
    assert body["db_version"].startswith("GeoIP2-City")


def test_observation_never_exposes_the_full_address(tmp_path):
    app = app_with_record(tmp_path, TOKYO_RECORD)

    text = observe(app, "81.2.69.142").text

    assert "81.2.69.142" not in text
    assert "81.2.69.x" in text


def test_observation_is_marked_preview_only(tmp_path):
    app = build_app(tmp_path, with_geoip=False, trusted_proxy_count=0)

    assert observe(app, "81.2.69.142").json()["preview_only"] is True


class _Meta:
    database_type = "GeoLite2-City"
    build_epoch = 1699999999


class _StubReader:
    def __init__(self, record):
        self._record = record

    def metadata(self):
        return _Meta()

    def get(self, _ip):
        return self._record


TOKYO_RECORD = {
    "country": {"iso_code": "JP"},
    "city": {"names": {"en": "Tokyo"}},
    "location": {"latitude": 35.6895, "longitude": 139.6917, "accuracy_radius": 80},
}


def app_with_record(tmp_path, record):
    service = GeoIpService(tmp_path / "stub.mmdb", opener=lambda _p: _StubReader(record))
    settings = Settings(
        api_token=TOKEN,
        ip_hash_salt="test-salt",
        data_dir=tmp_path / "data",
        trusted_proxy_count=0,
    )
    return create_app(settings, geoip=service)


def test_database_record_is_mapped_to_observation(tmp_path):
    app = app_with_record(tmp_path, TOKYO_RECORD)

    body = observe(app, "81.2.69.142").json()

    assert body["resolved"] is True
    assert body["country"] == "JP"
    assert body["city"] == "Tokyo"
    assert body["lat"] == 35.6895
    assert body["radius_km"] == 80.0
    assert body["db_version"] == "GeoLite2-City 2023-11-14"
    assert body["notes"] == []


def test_record_without_coordinates_is_unresolved(tmp_path):
    app = app_with_record(tmp_path, {"country": {"iso_code": "JP"}})

    body = observe(app, "81.2.69.142").json()

    assert body["resolved"] is False
    assert "geoip_unresolved" in body["notes"]
    assert body["lat"] is None


def test_record_without_radius_keeps_coordinates_but_flags_radius(tmp_path):
    record = {**TOKYO_RECORD, "location": {"latitude": 35.0, "longitude": 139.0}}
    app = app_with_record(tmp_path, record)

    body = observe(app, "81.2.69.142").json()

    assert body["resolved"] is True
    assert body["radius_km"] is None
    assert "geoip_no_radius" in body["notes"]