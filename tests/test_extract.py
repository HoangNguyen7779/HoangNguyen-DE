import json

import pandas as pd
import pytest

from src.extract_files import profile, read_dataset


def test_read_csv_success(tmp_path):
    path = tmp_path / "customers_daily.csv"
    path.write_text("customer_id,email,phone\nC1,a@x.com,0901\nC2,b@x.com,0902\n", encoding="utf-8")

    df = read_dataset(path)

    assert isinstance(df, pd.DataFrame)
    assert list(df.columns) == ["customer_id", "email", "phone"]
    assert len(df) == 2
    assert df.loc[0, "phone"] == "0901"  # RAW giữ nguyên số 0 đầu


def test_read_csv_with_bom(tmp_path):
    path = tmp_path / "orders_daily.csv"
    path.write_text("order_id,amount\nO1,10\n", encoding="utf-8-sig")

    df = read_dataset(path)

    assert list(df.columns)[0] == "order_id"  # không còn "\ufefforder_id"


@pytest.mark.parametrize("payload", [
    [{"payment_id": "P1", "amount": 10}, {"payment_id": "P2", "amount": 20}],
    {"data": [{"payment_id": "P1", "amount": 10}, {"payment_id": "P2", "amount": 20}]},
], ids=["list", "wrapped_data"])
def test_read_json_nested_data(tmp_path, payload):
    path = tmp_path / "payments_daily.json"
    path.write_text(json.dumps(payload), encoding="utf-8")

    df = read_dataset(path)

    assert len(df) == 2
    assert list(df.columns) == ["payment_id", "amount"]


def test_read_file_not_found(tmp_path):
    missing = tmp_path / "missing.csv"
    with pytest.raises(FileNotFoundError, match="Missing file"):
        read_dataset(missing)


def test_unsupported_file_extension(tmp_path):
    path = tmp_path / "customers.xlsx"
    path.write_text("dummy", encoding="utf-8")
    with pytest.raises(ValueError, match="Unsupported file"):
        read_dataset(path)


@pytest.mark.parametrize("content", ["", "customer_id,email\n"], ids=["zero_bytes", "header_only"])
def test_read_empty_dataset(tmp_path, content):
    path = tmp_path / "empty.csv"
    path.write_text(content, encoding="utf-8")
    with pytest.raises(ValueError, match="Empty dataset"):
        read_dataset(path)


def test_profile_metrics():
    df = pd.DataFrame({
        "id": [1, 2, 2, None],
        "name": ["a", "b", "b", None],
    })

    stats = profile(df)

    assert stats == {
        "rows": 4,
        "columns": ["id", "name"],
        "missing": {"id": 1, "name": 1},
        "duplicates": 1,
    }


def test_profile_mixed_types_does_not_crash():
    df = pd.DataFrame({"meta": [{"a": 1}, {"a": 1}, [1, 2]], "x": [1, "1", None]})

    stats = profile(df)

    assert stats["rows"] == 3
    assert stats["duplicates"] == 1
    assert stats["missing"] == {"meta": 0, "x": 1}
