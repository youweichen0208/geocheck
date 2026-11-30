"""Daily copy/truncate rotation: nginx retains its open file descriptor."""

import shutil
from datetime import datetime, timedelta, timezone


def rotate_logs(directory, now=None):
    now = now or datetime.now(timezone.utc)
    directory.mkdir(parents=True, exist_ok=True)
    marker = directory / ".rotation-day"
    today = now.date().isoformat()
    previous = marker.read_text().strip() if marker.exists() else today
    active = directory / "error.log"
    if previous != today and active.exists():
        target = directory / f"error-{previous}.log"
        with active.open("r+b") as source, target.open("ab") as destination:
            shutil.copyfileobj(source, destination)
            source.truncate(0)
    marker.write_text(today)
    cutoff = now.date() - timedelta(days=7)
    for path in directory.glob("error-????-??-??.log"):
        if path.name[6:16] <= cutoff.isoformat():
            path.unlink(missing_ok=True)
