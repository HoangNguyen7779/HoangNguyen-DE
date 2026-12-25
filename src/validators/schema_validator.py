"""Schema validation: dataset thiếu cột bắt buộc thì không thể kiểm từng dòng, nên báo lỗi cả dataset."""
from __future__ import annotations

import pandas as pd

REQUIRED = {
    'customers':['customer_id','full_name','email','status'],
    'products':['product_id','category_id','product_name','unit_price','status'],
    'orders':['order_id','customer_id','order_date','status','order_total'],
    'order_items':['order_item_id','order_id','product_id','quantity','unit_price','discount_amount'],
    'payments':['payment_id','order_id','payment_date','payment_status','amount'],
}


def validate_schema(name: str, df: pd.DataFrame) -> bool:
    """Trả True nếu đủ cột; ngược lại raise ValueError nêu rõ dataset và các cột thiếu."""
    if name not in REQUIRED:
        raise ValueError(f"Unknown dataset {name!r}; expected one of {sorted(REQUIRED)}")
    missing = [c for c in REQUIRED[name] if c not in df.columns]
    if missing:
        raise ValueError(f"Dataset '{name}' missing required columns: {missing}")
    return True
