def test_protected_route_rejects_missing_token(client):
    response = client.get("/api/v1/experiments")

    assert response.status_code == 401
    assert response.json() == {
        "error": {"code": "unauthorized", "message": "missing or invalid bearer token"}
    }
    assert response.headers["cache-control"] == "no-store"


def test_protected_route_rejects_wrong_token(client):
    response = client.get(
        "/api/v1/experiments", headers={"Authorization": "Bearer nope"}
    )

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "unauthorized"


def test_protected_route_rejects_non_bearer_scheme(client):
    response = client.get(
        "/api/v1/experiments", headers={"Authorization": "Basic dGVzdC10b2tlbg=="}
    )

    assert response.status_code == 401


def test_protected_route_accepts_valid_token(client, auth):
    response = client.get("/api/v1/experiments", headers=auth)

    assert response.status_code == 200
    assert response.json() == {"items": [], "next_cursor": None}


def test_unknown_experiment_returns_404_envelope(client, auth):
    response = client.get("/api/v1/experiments/does-not-exist", headers=auth)

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"