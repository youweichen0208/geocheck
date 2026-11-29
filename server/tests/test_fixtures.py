import ipaddress
import json

import pytest

from app.services.fixtures import load_fixtures

RFC5737 = [
    ipaddress.ip_network("192.0.2.0/24"),
    ipaddress.ip_network("198.51.100.0/24"),
    ipaddress.ip_network("203.0.113.0/24"),
]


def test_bundled_fixtures_use_documentation_addresses_only():
    fixtures = load_fixtures()

    assert len(fixtures) >= 3
    for fixture in fixtures.values():
        address = ipaddress.ip_address(fixture.ip)
        assert any(address in network for network in RFC5737), fixture.id


def test_bundled_fixtures_include_resolvable_and_unresolvable_samples():
    fixtures = load_fixtures().values()

    assert any(f.lat is not None for f in fixtures)
    assert any(f.lat is None for f in fixtures)


def test_loader_rejects_real_world_addresses(tmp_path):
    path = tmp_path / "fixtures.json"
    path.write_text(
        json.dumps(
            {
                "items": [
                    {
                        "id": "fx-real",
                        "label": "bad",
                        "ip": "8.8.8.8",
                        "country": "US",
                        "city": None,
                        "lat": 1.0,
                        "lon": 1.0,
                        "radius_km": 10,
                    }
                ]
            }
        ),
        encoding="utf-8",
    )

    with pytest.raises(ValueError, match="documentation"):
        load_fixtures(path)


def test_fixtures_endpoint_lists_samples(client, auth):
    response = client.get("/api/v1/fixtures", headers=auth)

    assert response.status_code == 200
    items = response.json()["items"]
    assert {item["id"] for item in items} >= {"fx-tokyo-01", "fx-saopaulo-01", "fx-unknown-01"}
    for item in items:
        assert item["db_version"] == "fixture/1"


def test_fixtures_endpoint_requires_auth(client):
    assert client.get("/api/v1/fixtures").status_code == 401