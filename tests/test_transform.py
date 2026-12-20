import pandas as pd

from src.transform import normalize


def _raw() -> pd.DataFrame:
    return pd.DataFrame({
        " Customer_ID ": ["  C1 ", "C2"],
        "Email": ["  Alice@Example.COM ", None],
        "Status": [" Active", "INACTIVE "],
        "payment_method": ["CARD", " E_Wallet"],
        "channel": [" Mobile_App ", "WEB"],
        "amount": ["100.50", "abc"],
        "quantity": ["2", " 3 "],
        "order_date": ["2026-07-01T08:00:00+07:00", "not-a-date"],
        "created_at": ["2026-07-01 01:00:00", "2026-07-01T10:30:00Z"],
    })


def test_normalize_raw_immutability():
    raw = _raw()
    snapshot = raw.copy(deep=True)

    out = normalize(raw)

    pd.testing.assert_frame_equal(raw, snapshot)
    assert out is not raw
    assert list(raw.columns)[0] == " Customer_ID "


def test_normalize_columns_lowercase_and_trimmed():
    out = normalize(_raw())
    assert list(out.columns) == [
        "customer_id", "email", "status", "payment_method", "channel",
        "amount", "quantity", "order_date", "created_at",
    ]


def test_normalize_strings_and_enums():
    out = normalize(_raw())

    assert out["customer_id"].tolist() == ["C1", "C2"]
    assert out.loc[0, "email"] == "alice@example.com"
    assert pd.isna(out.loc[1, "email"])  # NaN không bị biến thành chuỗi "nan"
    assert out["status"].tolist() == ["active", "inactive"]
    assert out["payment_method"].tolist() == ["card", "e_wallet"]
    assert out["channel"].tolist() == ["mobile_app", "web"]


def test_normalize_numeric_and_datetime():
    out = normalize(_raw())

    assert out.loc[0, "amount"] == 100.5
    assert pd.isna(out.loc[1, "amount"])  # "abc" -> NaN
    assert out["quantity"].tolist() == [2, 3]

    assert str(out["order_date"].dt.tz) == "UTC"
    assert out.loc[0, "order_date"] == pd.Timestamp("2026-07-01T01:00:00Z")  # +07:00 -> UTC
    assert pd.isna(out.loc[1, "order_date"])
    assert out.loc[1, "created_at"] == pd.Timestamp("2026-07-01T10:30:00Z")
