from datetime import datetime, timezone


def utcnow_iso() -> str:
    """Second-resolution ISO-8601 UTC, e.g. 2026-11-29T10:00:00Z."""
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")