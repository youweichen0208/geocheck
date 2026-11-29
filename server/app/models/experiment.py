from __future__ import annotations

from sqlalchemy import CheckConstraint, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base


class Experiment(Base):
    __tablename__ = "experiments"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    owner_id: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    mode: Mapped[str] = mapped_column(String(16), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False)
    fixture_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    idempotency_key: Mapped[str | None] = mapped_column(String(128), nullable=True)
    created_at: Mapped[str] = mapped_column(String(20), nullable=False)
    updated_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        CheckConstraint("mode IN ('observed', 'synthetic')", name="ck_experiments_mode"),
        CheckConstraint(
            "status IN ('created', 'evaluated', 'completed')",
            name="ck_experiments_status",
        ),
        CheckConstraint(
            "(mode = 'synthetic' AND fixture_id IS NOT NULL)"
            " OR (mode = 'observed' AND fixture_id IS NULL)",
            name="ck_experiments_fixture_pairing",
        ),
        UniqueConstraint("owner_id", "idempotency_key", name="uq_experiments_idempotency"),
    )