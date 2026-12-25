"""Row-level business rules (docs/business_requirements.md, docs/data_contract.md) và duplicate PK."""
from __future__ import annotations

import pandas as pd

from src.validators.errors import RowErrors

PRIMARY_KEY = {
    "customers": "customer_id", "products": "product_id", "orders": "order_id",
    "order_items": "order_item_id", "payments": "payment_id",
}
# Bắt buộc có giá trị. Cột ngày, số và enum có rule riêng bên dưới (null cũng bị bắt ở đó).
REQUIRED_TEXT = {
    "customers": ["full_name"],
    "products": ["category_id", "product_name"],
    "orders": ["customer_id"],
    "order_items": ["order_id", "product_id"],
    "payments": ["order_id"],
}
ENUMS = {
    "customers": {"status": {"active", "inactive"}},
    "products": {"status": {"active", "inactive", "discontinued"}},
    "orders": {"status": {"pending", "confirmed", "shipped", "completed", "cancelled"},
               "channel": {"web", "mobile_app", "social"}},
    "payments": {"payment_status": {"pending", "success", "failed", "refunded"},
                 "payment_method": {"cash", "bank_transfer", "card", "e_wallet"}},
}
# cột -> (mã khi không phải số/thiếu, mã khi âm)
MONEY = {
    "products": {"unit_price": ("INVALID_PRICE", "NEGATIVE_PRICE"),
                 "cost_price": ("INVALID_COST", "NEGATIVE_COST")},
    "orders": {"order_total": ("INVALID_ORDER_TOTAL", "NEGATIVE_ORDER_TOTAL")},
    "order_items": {"unit_price": ("INVALID_PRICE", "NEGATIVE_PRICE"),
                    "discount_amount": ("INVALID_DISCOUNT", "NEGATIVE_DISCOUNT")},
    "payments": {"amount": ("INVALID_AMOUNT", "NEGATIVE_AMOUNT")},
}
REQUIRED_DATES = {"orders": "order_date", "payments": "payment_date"}
EMAIL_PATTERN = r"[^@\s]+@[^@\s.]+(?:\.[^@\s.]+)+"


def is_blank(series: pd.Series) -> pd.Series:
    return series.isna() | (series.astype(str).str.strip() == "")


def to_number(series: pd.Series) -> pd.Series:
    # inf không phải số tiền/số lượng hợp lệ -> coi như không parse được.
    return pd.to_numeric(series, errors="coerce").replace([float("inf"), float("-inf")], float("nan"))


def to_utc(series: pd.Series) -> pd.Series:
    return pd.to_datetime(series, errors="coerce", utc=True, format="mixed")


def find_business_errors(name: str, df: pd.DataFrame) -> RowErrors:
    if name not in PRIMARY_KEY:
        raise ValueError(f"Unknown dataset {name!r}; expected one of {sorted(PRIMARY_KEY)}")
    errors = RowErrors(df)

    pk = PRIMARY_KEY[name]
    if pk in df.columns:
        blank = is_blank(df[pk])
        errors.add(blank, f"MISSING_{pk.upper()}")
        # keep=False: không đoán bản nào đúng, quarantine tất cả các dòng cùng PK.
        errors.add(df[pk].duplicated(keep=False) & ~blank, "DUPLICATE_PK")

    for col in REQUIRED_TEXT[name]:
        if col in df.columns:
            errors.add(is_blank(df[col]), f"MISSING_{col.upper()}")

    if name == "customers" and "email" in df.columns:
        email = df["email"].astype("string").str.strip().str.lower()
        errors.add(~email.str.fullmatch(EMAIL_PATTERN).fillna(False).astype(bool), "INVALID_EMAIL")
        if pk in df.columns:
            # Cùng email nhưng khác customer_id. Cùng customer_id thì đã là DUPLICATE_PK.
            owners = df[pk].groupby(email).transform("nunique")
            errors.add(owners > 1, "DUPLICATE_EMAIL")

    for col, allowed in ENUMS.get(name, {}).items():
        if col in df.columns:
            errors.add(~df[col].isin(allowed), f"INVALID_{col.upper()}")

    for col, (invalid_code, negative_code) in MONEY.get(name, {}).items():
        if col in df.columns:
            value = to_number(df[col])
            errors.add(value.isna(), invalid_code)
            errors.add(value < 0, negative_code)

    if name == "order_items" and "quantity" in df.columns:
        quantity = to_number(df["quantity"])
        errors.add(~((quantity > 0) & (quantity % 1 == 0)), "INVALID_QUANTITY")
        if {"unit_price", "discount_amount"} <= set(df.columns):
            gross = quantity * to_number(df["unit_price"])
            # Chỉ so khi gross có nghĩa; quantity/price sai đã có mã riêng.
            errors.add((gross > 0) & (to_number(df["discount_amount"]) > gross), "DISCOUNT_EXCEEDS_GROSS")

    date_col = REQUIRED_DATES.get(name)
    if date_col in df.columns:
        parsed = to_utc(df[date_col])
        errors.add(parsed.isna(), f"INVALID_{date_col.upper()}")
        # CORE có CHECK (date <= NOW()): lọt một dòng tương lai là hỏng cả batch upsert.
        errors.add(parsed > pd.Timestamp.now(tz="UTC"), f"FUTURE_{date_col.upper()}")

    return errors


def split_valid_invalid(name: str, df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Trả (valid_df, reject_df); reject_df có cột error_code, nhiều lỗi nối bằng '|'."""
    return find_business_errors(name, df).split()
