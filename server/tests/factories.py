import base64

SYNTHETIC_TOKYO = {
    "mode": "synthetic",
    "fixture_id": "fx-tokyo-01",
    "location": {
        "lat": 35.68,
        "lon": 139.76,
        "accuracy_m": 30,
        "source": "synthetic",
        "permission_state": "granted",
        "captured_at": "2026-11-29T10:00:00Z",
    },
}

OBSERVED = {
    "mode": "observed",
    "location": {
        "lat": 35.68,
        "lon": 139.76,
        "accuracy_m": 30,
        "source": "device",
        "permission_state": "granted",
        "captured_at": "2026-11-29T10:00:00Z",
    },
}

# A real 1x1 JPEG: the upload path checks the SOI marker, so fake bytes are useless.
ONE_PIXEL_JPEG = base64.b64decode(
    "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRof"
    "Hh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPDc0NDL/wAALCAABAAEBAREA/8QAFAAB"
    "AAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AKp//2Q=="
)