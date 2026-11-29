from __future__ import annotations

import ipaddress
import json
from dataclasses import dataclass
from pathlib import Path

RFC5737_NETWORKS = (
    ipaddress.ip_network("192.0.2.0/24"),
    ipaddress.ip_network("198.51.100.0/24"),
    ipaddress.ip_network("203.0.113.0/24"),
)

DEFAULT_PATH = Path(__file__).resolve().parent.parent / "data" / "fixtures.json"
FIXTURE_DB_VERSION = "fixture/1"


@dataclass(frozen=True)
class Fixture:
    id: str
    label: str
    ip: str
    country: str | None
    city: str | None
    lat: float | None
    lon: float | None
    radius_km: float | None

    def as_payload(self) -> dict:
        return {
            "id": self.id,
            "label": self.label,
            "ip": self.ip,
            "country": self.country,
            "city": self.city,
            "lat": self.lat,
            "lon": self.lon,
            "radius_km": self.radius_km,
            "db_version": FIXTURE_DB_VERSION,
        }


def load_fixtures(path: Path | None = None) -> dict[str, Fixture]:
    source = path or DEFAULT_PATH
    raw = json.loads(source.read_text(encoding="utf-8"))
    fixtures: dict[str, Fixture] = {}
    for item in raw["items"]:
        address = ipaddress.ip_address(item["ip"])
        if not any(address in network for network in RFC5737_NETWORKS):
            raise ValueError(
                f"fixture {item['id']} uses a non-documentation address: {item['ip']}"
            )
        fixtures[item["id"]] = Fixture(
            id=item["id"],
            label=item["label"],
            ip=item["ip"],
            country=item.get("country"),
            city=item.get("city"),
            lat=item.get("lat"),
            lon=item.get("lon"),
            radius_km=item.get("radius_km"),
        )
    return fixtures