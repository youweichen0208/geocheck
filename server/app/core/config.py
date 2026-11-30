from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime configuration. Secrets have no defaults on purpose."""

    model_config = SettingsConfigDict(extra="ignore", env_file=None)

    api_token: str
    ip_hash_salt: str
    trusted_proxy_count: int = 0
    retention_days: int = 7
    tombstone_days: int = 7
    sqlite_timeout_seconds: float = 5
    max_image_pixels: int = 25_000_000
    max_upload_bytes: int = 10 * 1024 * 1024
    data_dir: Path = Path("data")
    nginx_log_dir: Path | None = None
    version: str = "0.1.0"

    @property
    def db_path(self) -> Path:
        return self.data_dir / "geocheck.sqlite3"

    @property
    def database_url(self) -> str:
        return f"sqlite+pysqlite:///{self.db_path}"

    @property
    def photo_dir(self) -> Path:
        return self.data_dir / "photos"

    @property
    def geoip_path(self) -> Path:
        return self.data_dir / "geoip" / "GeoLite2-City.mmdb"
