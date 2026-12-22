"""Unit test phần không cần DB của src/load_postgres.py và RAW helpers trong src/pipeline.py."""
import json
from types import SimpleNamespace

import numpy as np
import pandas as pd
import pytest

from src import load_postgres, pipeline


def test_pk_mapping_matches_core_schema():
    assert load_postgres.PK == {
        "customers": "customer_id", "products": "product_id", "orders": "order_id",
        "order_items": "order_item_id", "payments": "payment_id",
    }


def test_build_upsert_sql_updates_all_but_pk_and_error_code():
    sql = load_postgres.build_upsert_sql("orders", ["order_id", "status", "order_total", "error_code"])
    assert sql.startswith("INSERT INTO core.orders (order_id, status, order_total, error_code) "
                          "VALUES (:order_id, :status, :order_total, :error_code)")
    assert "ON CONFLICT (order_id) DO UPDATE SET status = EXCLUDED.status, order_total = EXCLUDED.order_total" in sql
    assert "order_id = EXCLUDED" not in sql and "error_code = EXCLUDED" not in sql


def test_build_upsert_sql_requires_pk():
    with pytest.raises(ValueError):
        load_postgres.build_upsert_sql("orders", ["status"])


def test_to_records_converts_missing_and_numpy_values():
    df = pd.DataFrame({
        "order_id": ["A", "B"],
        "order_total": [1.5, np.nan],
        "quantity": pd.array([2, pd.NA], dtype="Int64"),
        "updated_at": pd.to_datetime(["2026-07-01T10:00:00+07:00", None], utc=True),
    })
    recs = load_postgres.to_records(df, list(df.columns))
    assert recs[1] == {"order_id": "B", "order_total": None, "quantity": None, "updated_at": None}
    assert type(recs[0]["quantity"]) is int and type(recs[0]["order_total"]) is float
    assert recs[0]["updated_at"].isoformat() == "2026-07-01T03:00:00+00:00"


def test_upsert_rejects_unknown_table():
    with pytest.raises(ValueError):
        load_postgres.upsert_dataframe("users", pd.DataFrame({"id": [1]}))


def test_save_raw_is_immutable_and_roundtrips(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "SETTINGS", SimpleNamespace(raw_dir=tmp_path))
    pages = [{"page": 1, "has_next": True, "data": [{"order_id": "A", "order_total": "1.00"}]},
             {"page": 2, "has_next": False, "data": [{"order_id": "B", "order_total": "2.00"}]}]
    path = pipeline.save_raw("run1", "orders", pages, {"params": {"page_size": 1}})

    assert path == tmp_path / "run1" / "orders.json"
    doc = json.loads(path.read_text(encoding="utf-8"))
    assert doc["pages"] == pages and doc["row_count"] == 2
    df = pipeline.read_raw(path)
    assert list(df["order_id"]) == ["A", "B"] and df.loc[0, "order_total"] == "1.00"
    with pytest.raises(FileExistsError):
        pipeline.save_raw("run1", "orders", pages, {})
