from __future__ import annotations

from fastapi import FastAPI, Request

from app.api import experiments, fixtures, health, network, photos
from app.core.config import Settings
from app.core.errors import register_exception_handlers
from app.db import build_session_factory
from app.services.fixtures import load_fixtures
from app.services.geoip import GeoIpService


def create_app(settings: Settings | None = None, geoip=None) -> FastAPI:
    settings = settings or Settings()
    settings.data_dir.mkdir(parents=True, exist_ok=True)
    settings.photo_dir.mkdir(parents=True, exist_ok=True)

    app = FastAPI(title="GeoCheck Lab", version=settings.version)
    app.state.settings = settings
    app.state.session_factory = build_session_factory(settings)
    app.state.geoip = geoip if geoip is not None else GeoIpService(settings.geoip_path)
    app.state.fixtures = load_fixtures()

    register_exception_handlers(app)

    @app.middleware("http")
    async def _no_store(request: Request, call_next):
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        return response

    app.include_router(health.router)
    app.include_router(network.router)
    app.include_router(fixtures.router)
    app.include_router(experiments.router)
    app.include_router(photos.router)
    return app