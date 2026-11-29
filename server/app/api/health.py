from fastapi import APIRouter, Request

router = APIRouter()


@router.get("/healthz")
def healthz(request: Request) -> dict:
    settings = request.app.state.settings
    geoip = request.app.state.geoip
    return {
        "status": "ok",
        "version": settings.version,
        "geoip": {"loaded": geoip.loaded, "db_version": geoip.db_version},
    }