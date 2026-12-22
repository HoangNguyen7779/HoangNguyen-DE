"""Nạp DataFrame vào schema core bằng UPSERT (INSERT ... ON CONFLICT DO UPDATE)."""
from __future__ import annotations

import datetime as dt
import decimal
from typing import Any

import numpy as np
import pandas as pd
from sqlalchemy import text
from sqlalchemy.engine import Connection, Engine

from src.logger import get_logger

log = get_logger()

PK = {
    'customers': 'customer_id', 'products': 'product_id', 'orders': 'order_id',
    'order_items': 'order_item_id', 'payments': 'payment_id',
}
SCHEMA = "core"
# Cột kỹ thuật của tầng validate (Buổi 7) không được ghi đè lên CORE.
NON_UPDATABLE = {"error_code"}


def _table_columns(conn: Connection, name: str) -> list[str]:
    # Bỏ cột GENERATED (vd. order_items.line_amount): Postgres không cho INSERT/UPDATE giá trị vào đó.
    rows = conn.execute(text("""
        SELECT column_name FROM information_schema.columns
        WHERE table_schema = :schema AND table_name = :table AND is_generated = 'NEVER'
        ORDER BY ordinal_position"""), {"schema": SCHEMA, "table": name}).scalars().all()
    if not rows:
        raise ValueError(f"Table {SCHEMA}.{name} not found")
    return list(rows)


def build_upsert_sql(name: str, cols: list[str]) -> str:
    pk = PK[name]
    if pk not in cols:
        raise ValueError(f"Primary key {pk} missing from columns for {name}")
    updates = [f"{c} = EXCLUDED.{c}" for c in cols if c != pk and c not in NON_UPDATABLE]
    col_list = ", ".join(cols)
    placeholders = ", ".join(f":{c}" for c in cols)
    action = f"DO UPDATE SET {', '.join(updates)}" if updates else "DO NOTHING"
    return (f"INSERT INTO {SCHEMA}.{name} ({col_list}) VALUES ({placeholders}) "
            f"ON CONFLICT ({pk}) {action}")


def _to_db_value(value: Any) -> Any:
    # NaN / NaT / pd.NA / None -> None (NULL). pd.isna chỉ gọi trên scalar.
    if value is None or (not isinstance(value, (list, dict, tuple)) and pd.isna(value)):
        return None
    if isinstance(value, pd.Timestamp):
        return value.to_pydatetime()
    if isinstance(value, np.generic):  # numpy int64/float64/bool_ -> kiểu Python cho psycopg
        return value.item()
    if isinstance(value, (str, int, float, bool, dt.datetime, dt.date, decimal.Decimal)):
        return value
    return str(value)


def to_records(df: pd.DataFrame, cols: list[str]) -> list[dict[str, Any]]:
    return [{c: _to_db_value(v) for c, v in zip(cols, row)}
            for row in df[cols].itertuples(index=False, name=None)]


def upsert_dataframe(name: str, df: pd.DataFrame, engine: Engine | None = None) -> dict:
    """Upsert df vào core.<name> trong 1 transaction; trả {'inserted', 'updated', 'inserted_or_updated'}."""
    if name not in PK:
        raise ValueError(f"Unknown table {name!r}; expected one of {sorted(PK)}")
    pk = PK[name]
    if pk not in df.columns:
        raise ValueError(f"DataFrame for {name} has no primary key column {pk}")
    if engine is None:
        from src.database import engine  # import muộn: module vẫn import được khi chưa có DB

    if df[pk].isna().any():
        raise ValueError(f"{name}: {int(df[pk].isna().sum())} rows with NULL {pk}")
    dup = int(df[pk].duplicated().sum())
    if dup:
        # Trùng PK trong cùng batch: giữ bản cuối (mới nhất theo thứ tự API), tránh ghi 2 lần.
        log.warning("[UPSERT] table=%s.%s duplicate_pk_in_batch=%d -> keep last", SCHEMA, name, dup)
        df = df.drop_duplicates(subset=[pk], keep="last")

    # engine.begin(): 1 connection lấy từ pool cho cả batch; commit khi xong, rollback nếu có lỗi.
    with engine.begin() as conn:
        table_cols = _table_columns(conn, name)
        cols = [c for c in df.columns if c in table_cols]
        ignored = [c for c in df.columns if c not in table_cols]
        if ignored:
            log.info("[UPSERT] table=%s.%s ignore_columns=%s (not in table or generated)", SCHEMA, name, ignored)

        records = to_records(df, cols)
        incoming_ids = {r[pk] for r in records}
        existing_ids = set(conn.execute(
            text(f"SELECT {pk} FROM {SCHEMA}.{name} WHERE {pk} = ANY(:ids)"),
            {"ids": list(incoming_ids)}).scalars().all())

        if records:
            conn.execute(text(build_upsert_sql(name, cols)), records)  # executemany

    stats = {
        "inserted": len(incoming_ids - existing_ids),
        "updated": len(incoming_ids & existing_ids),
        "inserted_or_updated": len(records),
    }
    log.info("[UPSERT] table=%s.%s incoming=%d inserted=%d updated=%d",
             SCHEMA, name, len(records), stats["inserted"], stats["updated"])
    return stats


def table_counts(name: str, engine: Engine | None = None) -> dict[str, int]:
    """COUNT(*) và COUNT(DISTINCT pk) để kiểm idempotency."""
    if engine is None:
        from src.database import engine
    pk = PK[name]
    with engine.connect() as conn:
        total, distinct = conn.execute(
            text(f"SELECT COUNT(*), COUNT(DISTINCT {pk}) FROM {SCHEMA}.{name}")).one()
    return {"count": int(total), "distinct_pk": int(distinct)}
