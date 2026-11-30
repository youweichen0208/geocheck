from datetime import datetime, timezone

from app.services.log_retention import rotate_logs


def test_daily_rotation_and_age_cleanup(tmp_path):
    (tmp_path / ".rotation-day").write_text("2026-11-29")
    (tmp_path / "error.log").write_text("private error")
    (tmp_path / "error-2026-11-20.log").write_text("expired")
    rotate_logs(tmp_path, datetime(2026, 11, 30, tzinfo=timezone.utc))
    assert (tmp_path / "error.log").read_text() == ""
    assert (tmp_path / "error-2026-11-29.log").read_text() == "private error"
    assert not (tmp_path / "error-2026-11-20.log").exists()
    (tmp_path / "error.log").write_text("today")
    rotate_logs(tmp_path, datetime(2026, 11, 30, tzinfo=timezone.utc))
    assert (tmp_path / "error.log").read_text() == "today"
