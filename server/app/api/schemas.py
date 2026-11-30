from __future__ import annotations

from datetime import datetime, timezone
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

Mode = Literal["observed", "synthetic"]
Source = Literal["device", "synthetic"]
PermissionState = Literal["granted", "denied", "unavailable"]


class LocationInput(BaseModel):
    model_config = ConfigDict(allow_inf_nan=False)

    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    accuracy_m: float = Field(ge=0)
    source: Source
    permission_state: PermissionState
    captured_at: str = Field(min_length=1, max_length=40)

    @field_validator("captured_at")
    @classmethod
    def validate_time(cls, value):
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            raise ValueError("timezone required")
        return parsed.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")


class CreateExperimentRequest(BaseModel):
    mode: Mode
    fixture_id: str | None = None
    location: LocationInput | None = None
    permission_state: PermissionState | None = None
