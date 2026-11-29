import base64

from factories import OBSERVED, SYNTHETIC_TOKYO  # noqa: F401  (payloads under test)


def create(api, auth, body, headers=None):
    return api.post("/api/v1/experiments", json=body, headers={**auth, **(headers or {})})


def test_create_synthetic_experiment_records_both_samples(api, auth):
    response = create(api, auth, SYNTHETIC_TOKYO)

    assert response.status_code == 201
    body = response.json()
    assert body["mode"] == "synthetic"
    assert body["status"] == "created"
    assert body["fixture_id"] == "fx-tokyo-01"
    assert body["location_sample"]["lat"] == 35.68
    assert body["location_sample"]["source"] == "synthetic"
    assert body["network_sample"]["source"] == "fixture"
    assert body["network_sample"]["fixture_id"] == "fx-tokyo-01"
    assert body["network_sample"]["country"] == "JP"
    assert body["evaluation"] is None


def test_observed_experiment_uses_server_side_observation(api, auth):
    response = create(api, auth, OBSERVED)

    assert response.status_code == 201
    network = response.json()["network_sample"]
    assert network["source"] == "server_observed"
    assert network["fixture_id"] is None
    assert network["masked_ip"] == "81.2.69.x"


def test_client_cannot_inject_an_ip(api, auth):
    body = {**OBSERVED, "ip": "1.2.3.4", "network_sample": {"masked_ip": "1.2.3.x"}}

    response = create(api, auth, body)

    assert response.status_code == 201
    assert response.json()["network_sample"]["masked_ip"] == "81.2.69.x"


def test_synthetic_requires_fixture_id(api, auth):
    body = {**SYNTHETIC_TOKYO}
    body.pop("fixture_id")

    assert create(api, auth, body).status_code == 422


def test_synthetic_rejects_unknown_fixture(api, auth):
    assert create(api, auth, {**SYNTHETIC_TOKYO, "fixture_id": "fx-nope"}).status_code == 422


def test_observed_rejects_fixture_id(api, auth):
    assert create(api, auth, {**OBSERVED, "fixture_id": "fx-tokyo-01"}).status_code == 422


def test_location_source_must_match_mode(api, auth):
    body = {**OBSERVED, "location": {**OBSERVED["location"], "source": "synthetic"}}

    assert create(api, auth, body).status_code == 422


def test_out_of_range_coordinates_are_rejected(api, auth):
    body = {**OBSERVED, "location": {**OBSERVED["location"], "lat": 91.0}}

    assert create(api, auth, body).status_code == 422


def test_missing_location_requires_denied_permission(api, auth):
    granted = {**OBSERVED, "location": None}

    response = create(api, auth, granted)

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


def test_denied_permission_still_creates_an_experiment(api, auth):
    body = {
        "mode": "observed",
        "permission_state": "denied",
        "location": None,
    }

    response = create(api, auth, body)

    assert response.status_code == 201
    assert response.json()["location_sample"] is None


def test_evaluate_marks_compatible_for_overlapping_samples(api, auth):
    created = create(api, auth, SYNTHETIC_TOKYO).json()

    response = api.post(
        f"/api/v1/experiments/{created['id']}/evaluate", headers=auth, json={}
    )

    assert response.status_code == 200
    evaluation = response.json()
    assert evaluation["result"] == "compatible"
    assert evaluation["rule_version"] == "geocheck-rule/1"
    assert evaluation["distance_km"] < 10
    assert "radius_not_boundary" in evaluation["reasons"]

    detail = api.get(f"/api/v1/experiments/{created['id']}", headers=auth).json()
    assert detail["status"] == "evaluated"
    assert detail["evaluation"]["result"] == "compatible"


def test_evaluate_without_location_is_unknown(api, auth):
    created = create(
        api, auth, {"mode": "synthetic", "fixture_id": "fx-tokyo-01", "location": None,
                    "permission_state": "unavailable"}
    ).json()

    evaluation = api.post(
        f"/api/v1/experiments/{created['id']}/evaluate", headers=auth, json={}
    ).json()

    assert evaluation["result"] == "unknown"
    assert "no_location" in evaluation["reasons"]


def test_evaluate_missing_experiment_is_404(api, auth):
    response = api.post("/api/v1/experiments/nope/evaluate", headers=auth, json={})

    assert response.status_code == 404


def test_idempotent_create_replays_the_first_response(api, auth):
    first = create(api, auth, SYNTHETIC_TOKYO, {"Idempotency-Key": "k1"})
    second = create(api, auth, SYNTHETIC_TOKYO, {"Idempotency-Key": "k1"})

    assert first.status_code == 201
    assert second.status_code == 200
    assert first.json()["id"] == second.json()["id"]


def test_idempotency_conflict_for_different_payload(api, auth):
    create(api, auth, SYNTHETIC_TOKYO, {"Idempotency-Key": "k2"})
    other = {**SYNTHETIC_TOKYO, "fixture_id": "fx-saopaulo-01"}

    response = create(api, auth, other, {"Idempotency-Key": "k2"})

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "idempotency_conflict"


def test_listing_is_paginated_without_duplicates(api, auth):
    ids = {create(api, auth, SYNTHETIC_TOKYO).json()["id"] for _ in range(3)}

    seen, cursor, pages, cursors = set(), None, 0, []
    while True:
        params = {"limit": 2}
        if cursor:
            params["cursor"] = cursor
        payload = api.get("/api/v1/experiments", headers=auth, params=params).json()
        seen.update(item["id"] for item in payload["items"])
        pages += 1
        cursor = payload["next_cursor"]
        if cursor is not None:
            cursors.append(cursor)
        if cursor is None:
            break

    assert seen == ids
    assert pages == 2
    assert len(cursors) == 1
    decoded = base64.urlsafe_b64decode(cursors[0] + "=" * (-len(cursors[0]) % 4))
    created_at, _, cursor_id = decoded.decode().partition("|")
    assert created_at.endswith("Z")
    assert cursor_id in ids


def test_delete_removes_the_experiment(api, auth):
    created = create(api, auth, SYNTHETIC_TOKYO).json()

    assert api.delete(f"/api/v1/experiments/{created['id']}", headers=auth).status_code == 204
    assert api.get(f"/api/v1/experiments/{created['id']}", headers=auth).status_code == 404


def test_operations_require_auth(api):
    assert api.get("/api/v1/experiments/x").status_code == 401
    assert api.delete("/api/v1/experiments/x").status_code == 401
    assert api.post("/api/v1/experiments", json=SYNTHETIC_TOKYO).status_code == 401