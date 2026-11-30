from __future__ import annotations

from sqlalchemy import (
    CheckConstraint,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base


class LocationSample(Base):
    __tablename__ = "location_samples"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    experiment_id: Mapped[str] = mapped_column(
        String(26),
        ForeignKey("experiments.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
    )
    lat: Mapped[float] = mapped_column(Float, nullable=False)
    lon: Mapped[float] = mapped_column(Float, nullable=False)
    accuracy_m: Mapped[float] = mapped_column(Float, nullable=False)
    source: Mapped[str] = mapped_column(String(16), nullable=False)
    permission_state: Mapped[str] = mapped_column(String(16), nullable=False)
    captured_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        CheckConstraint("lat BETWEEN -90 AND 90", name="ck_location_lat"),
        CheckConstraint("lon BETWEEN -180 AND 180", name="ck_location_lon"),
        CheckConstraint("accuracy_m >= 0", name="ck_location_accuracy"),
        CheckConstraint("source IN ('device', 'synthetic')", name="ck_location_source"),
        CheckConstraint(
            "permission_state IN ('granted', 'denied', 'unavailable')",
            name="ck_location_permission",
        ),
    )


class NetworkSample(Base):
    __tablename__ = "network_samples"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    experiment_id: Mapped[str] = mapped_column(
        String(26),
        ForeignKey("experiments.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
    )
    source: Mapped[str] = mapped_column(String(20), nullable=False)
    masked_ip: Mapped[str] = mapped_column(String(64), nullable=False)
    ip_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    fixture_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    country: Mapped[str | None] = mapped_column(String(8), nullable=True)
    city: Mapped[str | None] = mapped_column(String(128), nullable=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    radius_km: Mapped[float | None] = mapped_column(Float, nullable=True)
    db_version: Mapped[str | None] = mapped_column(String(64), nullable=True)
    captured_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        CheckConstraint(
            "source IN ('server_observed', 'fixture')", name="ck_network_source"
        ),
        CheckConstraint(
            "(source = 'fixture' AND fixture_id IS NOT NULL)"
            " OR (source = 'server_observed' AND fixture_id IS NULL)",
            name="ck_network_fixture_pairing",
        ),
        CheckConstraint("lat IS NULL OR lat BETWEEN -90 AND 90", name="ck_network_lat"),
        CheckConstraint(
            "lon IS NULL OR lon BETWEEN -180 AND 180", name="ck_network_lon"
        ),
        CheckConstraint(
            "radius_km IS NULL OR radius_km >= 0", name="ck_network_radius"
        ),
    )


class Evaluation(Base):
    __tablename__ = "evaluations"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    experiment_id: Mapped[str] = mapped_column(
        String(26),
        ForeignKey("experiments.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    result: Mapped[str] = mapped_column(String(16), nullable=False)
    distance_km: Mapped[float | None] = mapped_column(Float, nullable=True)
    rule_version: Mapped[str] = mapped_column(String(32), nullable=False)
    reasons: Mapped[str] = mapped_column(Text, nullable=False)
    evaluated_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        CheckConstraint(
            "result IN ('compatible', 'different', 'unknown')",
            name="ck_evaluation_result",
        ),
        CheckConstraint(
            "result = 'unknown' OR distance_km IS NOT NULL",
            name="ck_evaluation_distance_required",
        ),
    )


class IdempotencyRecord(Base):
    __tablename__ = "idempotency_records"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    owner_id: Mapped[str] = mapped_column(String(64), nullable=False)
    key: Mapped[str] = mapped_column(String(128), nullable=False)
    scope: Mapped[str] = mapped_column(String(32), nullable=False)
    resource_id: Mapped[str] = mapped_column(String(26), nullable=False)
    response_json: Mapped[str | None] = mapped_column(Text, nullable=True)
    deleted_at: Mapped[str | None] = mapped_column(String(32), nullable=True)
    status_code: Mapped[int] = mapped_column(Integer, nullable=False)
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    created_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        UniqueConstraint("owner_id", "key", "scope", name="uq_idempotency_scope"),
    )


class Photo(Base):
    __tablename__ = "photos"

    id: Mapped[str] = mapped_column(String(26), primary_key=True)
    experiment_id: Mapped[str] = mapped_column(
        String(26),
        ForeignKey("experiments.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
    )
    storage_key: Mapped[str] = mapped_column(String(255), nullable=False)
    sha256: Mapped[str] = mapped_column(String(64), nullable=False)
    size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[str] = mapped_column(String(20), nullable=False)

    __table_args__ = (
        CheckConstraint("size_bytes > 0", name="ck_photo_size"),
        CheckConstraint("length(sha256) = 64", name="ck_photo_sha256"),
    )


class FileCleanup(Base):
    __tablename__ = "file_cleanup"
    storage_key: Mapped[str] = mapped_column(String(255), primary_key=True)
    created_at: Mapped[str] = mapped_column(String(32), nullable=False)
