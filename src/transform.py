"""Chuẩn hóa kỹ thuật trước khi đưa vào STAGING (không mutate dữ liệu RAW)."""
from __future__ import annotations

import pandas as pd
from pandas.api.types import is_object_dtype, is_string_dtype

LOWERCASE_COLUMNS = ["email", "status", "payment_status", "payment_method", "channel"]
NUMERIC_COLUMNS = ["unit_price", "cost_price", "order_total", "discount_amount", "amount", "quantity"]
DATETIME_SUFFIXES = ("_at", "_date")


def _map_str(series: pd.Series, func) -> pd.Series:
    # Chỉ đụng vào giá trị là str; NaN/số/dict giữ nguyên (không biến NaN thành "nan").
    return series.map(lambda v: func(v) if isinstance(v, str) else v)


def _is_text(series: pd.Series) -> bool:
    return is_object_dtype(series) or is_string_dtype(series)


def normalize(df: pd.DataFrame) -> pd.DataFrame:
    out = df.copy()

    out.columns = [str(c).strip().lower() for c in out.columns]

    for col in out.columns:
        if _is_text(out[col]):
            out[col] = _map_str(out[col], str.strip)

    for col in LOWERCASE_COLUMNS:
        if col in out.columns:
            out[col] = _map_str(out[col], str.lower)

    for col in NUMERIC_COLUMNS:
        if col in out.columns:
            out[col] = pd.to_numeric(out[col], errors="coerce")

    for col in out.columns:
        if col.endswith(DATETIME_SUFFIXES):
            # format="mixed": parse từng giá trị, tránh việc pandas suy format từ
            # dòng đầu rồi âm thầm coerce các dòng khác định dạng thành NaT.
            out[col] = pd.to_datetime(out[col], errors="coerce", utc=True, format="mixed")

    return out
