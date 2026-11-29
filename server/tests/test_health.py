def test_healthz_returns_ok_without_auth(client):
    response = client.get("/healthz")

    assert response.status_code == 200
    assert response.json()["status"] == "ok"
    assert response.json()["version"] == "0.1.0"


def test_healthz_leaks_no_secrets(client, settings):
    body = client.get("/healthz").text

    assert settings.api_token not in body
    assert settings.ip_hash_salt not in body
    assert "data" not in client.get("/healthz").json()


def test_healthz_reports_geoip_state(client):
    body = client.get("/healthz").json()

    assert body["geoip"]["loaded"] is False
    assert body["geoip"]["db_version"] is None


def test_responses_are_not_cached(client):
    assert client.get("/healthz").headers["cache-control"] == "no-store"