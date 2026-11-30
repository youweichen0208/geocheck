"""Retention worker.

Runs as its own container (``python -m app.retention``), never inside the API
process: single-process uvicorn has no scheduler.
"""

from __future__ import annotations

import sys
import time

from app.core.config import Settings
from app.db import build_session_factory
from app.services.retention import purge_expired

INTERVAL_SECONDS = 60


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    settings = Settings()
    settings.data_dir.mkdir(parents=True, exist_ok=True)
    settings.photo_dir.mkdir(parents=True, exist_ok=True)
    factory = build_session_factory(settings)

    while True:
        with factory() as session:
            deleted = purge_expired(
                session,
                settings.photo_dir,
                settings.retention_days,
                tombstone_days=settings.tombstone_days,
            )
        if settings.nginx_log_dir is not None:
            from app.services.log_retention import rotate_logs

            rotate_logs(settings.nginx_log_dir)
        print(f"retention: removed {len(deleted)} experiment(s)", flush=True)
        if "--once" in args:
            return 0
        time.sleep(INTERVAL_SECONDS)


if __name__ == "__main__":
    raise SystemExit(main())
