"""Cấu hình tập trung cho pipeline, đọc từ biến môi trường (.env)."""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]

# .env nằm ở gốc repo; không ghi đè biến đã có sẵn trong môi trường.
load_dotenv(ROOT / ".env")


@dataclass(frozen=True)
class Settings:
    root: Path = ROOT
    database_url: str = field(default_factory=lambda: os.getenv("DATABASE_URL", ""))
    # Tên trường giữ như starter (api_url/api_key) để các module Buổi 6+ dùng được ngay.
    api_url: str = field(default_factory=lambda: os.getenv("MOCK_API_URL", ""))
    api_key: str = field(default_factory=lambda: os.getenv("MOCK_API_KEY", ""))

    raw_dir: Path = ROOT / "data" / "raw"
    staging_dir: Path = ROOT / "data" / "staging"
    reject_dir: Path = ROOT / "data" / "reject"
    metadata_dir: Path = ROOT / "metadata"
    report_dir: Path = ROOT / "reports"
    incremental_dir: Path = ROOT / "data" / "incremental"
    log_dir: Path = ROOT / "logs"

    def __repr__(self) -> str:
        # Che mật khẩu trong DATABASE_URL và API key khi in ra log/evidence.
        def mask_url(url: str) -> str:
            if "@" in url and "://" in url:
                scheme, rest = url.split("://", 1)
                creds, host = rest.rsplit("@", 1)
                user = creds.split(":", 1)[0]
                return f"{scheme}://{user}:***@{host}"
            return url

        return (
            "SETTINGS("
            f"root={self.root}, "
            f"database_url={mask_url(self.database_url)}, "
            f"api_url={self.api_url}, "
            f"api_key={'***' if self.api_key else ''}, "
            f"raw_dir={self.raw_dir}, "
            f"staging_dir={self.staging_dir}, "
            f"reject_dir={self.reject_dir}, "
            f"metadata_dir={self.metadata_dir}, "
            f"report_dir={self.report_dir})"
        )


SETTINGS = Settings()
