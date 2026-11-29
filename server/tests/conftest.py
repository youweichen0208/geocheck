import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app

TOKEN = "test-token"


@pytest.fixture
def settings(tmp_path):
    return Settings(
        api_token=TOKEN,
        ip_hash_salt="test-salt",
        data_dir=tmp_path / "data",
        trusted_proxy_count=0,
    )


@pytest.fixture
def client(settings):
    app = create_app(settings)
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def auth():
    return {"Authorization": f"Bearer {TOKEN}"}


@pytest.fixture
def api(tmp_path):
    """Client with a public peer address, so server-side observation resolves."""
    settings = Settings(
        api_token=TOKEN,
        ip_hash_salt="test-salt",
        data_dir=tmp_path / "data",
        trusted_proxy_count=0,
    )
    app = create_app(settings)
    with TestClient(app, client=("81.2.69.142", 12345)) as test_client:
        yield test_client