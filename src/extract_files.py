"""Tầng trích xuất file (CSV/JSON) và profiling kỹ thuật."""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd

from src.logger import get_logger

SUPPORTED_EXTENSIONS = {".csv", ".json"}
UTF8_BOM = b"\xef\xbb\xbf"

logger = get_logger()


def _read_csv(path: Path) -> pd.DataFrame:
    # File có BOM mà đọc bằng utf-8 thì cột đầu thành "\ufeffcustomer_id",
    # nên kiểm tra 3 byte đầu để chọn utf-8-sig.
    with path.open("rb") as fh:
        encoding = "utf-8-sig" if fh.read(3) == UTF8_BOM else "utf-8"
    try:
        # dtype=str: giữ nguyên giá trị gốc ở RAW (vd. phone "0955..." không mất số 0);
        # ép kiểu là việc của normalize().
        return pd.read_csv(path, encoding=encoding, dtype=str)
    except pd.errors.EmptyDataError as exc:  # file 0 byte, không có cả header
        raise ValueError(f"Empty dataset: {path}") from exc


def _read_json(path: Path) -> pd.DataFrame:
    payload = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(payload, dict) and isinstance(payload.get("data"), list):
        records = payload["data"]
    elif isinstance(payload, list):
        records = payload
    else:
        raise ValueError(f"Unsupported JSON structure (expect list or {{'data': [...]}}): {path}")
    return pd.DataFrame(records)


def read_dataset(path: Path) -> pd.DataFrame:
    path = Path(path)
    try:
        if not path.exists():
            raise FileNotFoundError(f"Missing file: {path}")

        suffix = path.suffix.lower()
        if suffix not in SUPPORTED_EXTENSIONS:
            raise ValueError(f"Unsupported file: {path}")

        df = _read_csv(path) if suffix == ".csv" else _read_json(path)

        if len(df) == 0:
            raise ValueError(f"Empty dataset: {path}")
    except (FileNotFoundError, ValueError) as exc:
        logger.error("read_dataset failed | dataset=%s | path=%s | %s: %s",
                     path.stem, path, type(exc).__name__, exc)
        raise

    logger.info("read_dataset ok | dataset=%s | path=%s | rows=%d | cols=%d",
                path.stem, path, len(df), df.shape[1])
    return df


def profile(df: pd.DataFrame) -> dict:
    try:
        duplicates = int(df.duplicated().sum())
    except TypeError:
        # Cột chứa dict/list (JSON lồng) không hash được -> so trùng trên bản chuỗi.
        duplicates = int(df.astype(str).duplicated().sum())

    return {
        "rows": len(df),
        "columns": list(df.columns),
        "missing": {col: int(n) for col, n in df.isna().sum().to_dict().items()},
        "duplicates": duplicates,
    }
