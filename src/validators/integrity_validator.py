"""Cross-table integrity: khóa ngoại và payment_date >= order_date."""
from __future__ import annotations

from collections.abc import Iterable, Mapping

import pandas as pd

from src.validators.business_validator import is_blank, to_utc
from src.validators.errors import RowErrors

# dataset -> [(cột FK, bảng cha, error_code)]
FOREIGN_KEYS = {
    "products": [("category_id", "categories", "ORPHAN_CATEGORY")],
    "orders": [("customer_id", "customers", "ORPHAN_CUSTOMER")],
    "order_items": [("order_id", "orders", "ORPHAN_ORDER"),
                    ("product_id", "products", "ORPHAN_PRODUCT")],
    "payments": [("order_id", "orders", "ORPHAN_ORDER")],
}


def find_integrity_errors(name: str, df: pd.DataFrame,
                          reference_ids: Mapping[str, Iterable[str]] | None = None,
                          order_dates: Mapping[str, object] | None = None) -> RowErrors:
    errors = RowErrors(df)
    reference_ids = reference_ids or {}

    for col, parent, code in FOREIGN_KEYS.get(name, []):
        # Nhận cả key theo tên bảng ("customers") lẫn theo tên cột ("customer_id").
        ids = reference_ids.get(parent, reference_ids.get(col))
        if ids is None:
            # Thiếu dữ liệu tham chiếu mà bỏ qua thì dòng mồ côi lọt qua âm thầm.
            raise ValueError(f"{name}: no reference ids given for {parent!r} (needed by {col})")
        # FK trống đã có mã MISSING_* ở business rule.
        errors.add(~df[col].isin(set(ids)) & ~is_blank(df[col]), code)

    if name == "payments" and order_dates is not None:
        dates = pd.Series(dict(order_dates), dtype=object)
        ordered_at = to_utc(df["order_id"].map(dates))
        # So với NaT luôn False: đơn không tồn tại / ngày hỏng đã có mã riêng.
        errors.add(to_utc(df["payment_date"]) < ordered_at, "PAYMENT_BEFORE_ORDER")
    return errors


def split_cross_table_invalid(name: str, df: pd.DataFrame,
                              reference_ids: Mapping[str, Iterable[str]] | None = None,
                              order_dates: Mapping[str, object] | None = None,
                              ) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Trả (valid_df, reject_df có error_code).

    reference_ids: {"categories": {...}, "customers": {...}, ...} - các ID cha được coi là tồn tại.
    order_dates:   {order_id: order_date} để kiểm payment_date >= order_date.
    """
    return find_integrity_errors(name, df, reference_ids, order_dates).split()
