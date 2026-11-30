from sqlalchemy import create_engine, event, text
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import Session, sessionmaker

import app.models  # noqa: F401
from app.core.config import Settings
from app.core.errors import ApiError


def _busy(exc):
    return getattr(exc.orig, "sqlite_errorcode", None) in (5, 6) or any(
        word in str(exc).lower() for word in ("locked", "busy")
    )


class WriteSession(Session):
    def commit(self):
        try:
            super().commit()
        except OperationalError as exc:
            self.rollback()
            if _busy(exc):
                raise ApiError(
                    503, "database_busy", "database busy; retry request"
                ) from exc
            raise


def begin_write(session):
    try:
        session.execute(text("BEGIN IMMEDIATE"))
    except OperationalError as exc:
        session.rollback()
        if _busy(exc):
            raise ApiError(
                503, "database_busy", "database busy; retry request"
            ) from exc
        raise


def build_session_factory(settings: Settings) -> sessionmaker:
    engine = create_engine(
        settings.database_url,
        connect_args={
            "check_same_thread": False,
            "timeout": settings.sqlite_timeout_seconds,
        },
        future=True,
    )

    @event.listens_for(engine, "connect")
    def _enable_foreign_keys(dbapi_connection, _record) -> None:
        cursor = dbapi_connection.cursor()
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.close()

    from sqlalchemy import inspect

    from app.migrate import upgrade

    with engine.connect() as connection:
        tables = inspect(connection).get_table_names()
    if not tables:
        upgrade(engine)
    else:
        with engine.connect() as connection:
            revision = (
                connection.exec_driver_sql(
                    "SELECT version_num FROM alembic_version"
                ).scalar()
                if "alembic_version" in tables
                else None
            )
        if revision != "0002":
            raise RuntimeError(
                "Database migration required: stop writers, back up data, run python -m app.migrate"
            )
    return sessionmaker(
        bind=engine, class_=WriteSession, expire_on_commit=False, future=True
    )
