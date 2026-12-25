"""Buổi 7: batch file -> normalize -> validate -> valid (staging) / reject (quarantine) + DQ report.

Chưa upsert vào CORE: việc nối validate với load là của pipeline.run() ở Buổi 8.
"""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

import pandas as pd
from sqlalchemy import text
from sqlalchemy.engine import Engine

from src.config import SETTINGS
from src.extract_files import read_dataset
from src.logger import get_logger
from src.quality_report import build_report
from src.transform import normalize
from src.validators.business_validator import PRIMARY_KEY, find_business_errors
from src.validators.errors import RowErrors
from src.validators.integrity_validator import find_integrity_errors
from src.validators.schema_validator import validate_schema

log = get_logger()

# Bảng cha trước bảng con: ID hợp lệ của cha phải có trước khi kiểm con.
DATASETS = ["customers", "products", "orders", "order_items", "payments"]


@dataclass
class References:
    """Những gì đang tồn tại trong CORE, cộng dần các dòng hợp lệ của batch."""
    ids: dict[str, set[str]]
    order_dates: dict[str, object] = field(default_factory=dict)
    email_owner: dict[str, str] = field(default_factory=dict)

    @classmethod
    def from_core(cls, engine: Engine | None = None) -> "References":
        if engine is None:
            from src.database import engine  # import muộn: test truyền References thẳng, không cần DB
        with engine.connect() as conn:
            def pairs(sql: str) -> dict:
                return {k: v for k, v in conn.execute(text(sql))}

            orders = pairs("SELECT order_id, order_date FROM core.orders")
            emails = pairs("SELECT lower(email), customer_id FROM core.customers")
            return cls(
                ids={"categories": set(conn.execute(text("SELECT category_id FROM core.categories")).scalars()),
                     "customers": set(emails.values()),
                     "products": set(conn.execute(text("SELECT product_id FROM core.products")).scalars()),
                     "orders": set(orders)},
                order_dates=orders, email_owner=emails)

    def accept(self, name: str, valid: pd.DataFrame) -> None:
        if name in self.ids:
            self.ids[name] |= set(valid[PRIMARY_KEY[name]])
        if name == "orders":  # bản mới của đơn thắng bản cũ trong CORE
            self.order_dates.update(zip(valid["order_id"], valid["order_date"]))


def locate(input_dir: Path, dataset: str) -> Path:
    candidates = [Path(input_dir) / f"{dataset}_daily{ext}" for ext in (".csv", ".json")]
    return next((p for p in candidates if p.exists()), candidates[0])


def find_errors(name: str, df: pd.DataFrame, refs: References) -> RowErrors:
    """Gộp business + integrity để một dòng báo đủ mọi lỗi trong một lần chạy."""
    errors = find_business_errors(name, df)
    errors.merge(find_integrity_errors(name, df, refs.ids, refs.order_dates))
    if name == "customers":
        # core.customers.email UNIQUE: email đang thuộc khách khác thì upsert sẽ hỏng cả batch.
        owner = df["email"].map(refs.email_owner)
        errors.add(owner.notna() & (owner != df["customer_id"]), "DUPLICATE_EMAIL")
    return errors


def validate_dataset(name: str, raw: pd.DataFrame, refs: References) -> tuple[pd.DataFrame, pd.DataFrame]:
    """(valid đã normalize, reject giữ giá trị gốc + error_code)."""
    df = normalize(raw)
    try:
        validate_schema(name, df)
    except ValueError as exc:
        log.error("schema invalid, quarantine whole dataset | %s", exc)
        errors = RowErrors(df)
        errors.add(pd.Series(True, index=df.index), "MISSING_REQUIRED_COLUMN")
    else:
        errors = find_errors(name, df, refs)

    valid, reject = errors.split()
    # normalize() biến "bad-date" thành NaT; người xử lý reject cần thấy giá trị nguồn thật.
    source = raw[pd.Series(errors.rejected(), index=raw.index, dtype=bool)].copy()
    source["error_code"] = reject["error_code"].to_numpy()
    if len(valid):
        refs.accept(name, valid)
    return valid, source


def run_quarantine(input_dir: Path, run_id: str, refs: References | None = None,
                   reject_dir: Path | None = None, staging_dir: Path | None = None,
                   report_dir: Path | None = None) -> dict:
    """Chạy cả batch. Dòng lỗi vào data/reject/<run_id>/, dòng hợp lệ vào data/staging/<run_id>/."""
    refs = refs or References.from_core()
    reject_dir = Path(reject_dir or SETTINGS.reject_dir) / run_id
    staging_dir = Path(staging_dir or SETTINGS.staging_dir) / run_id
    reject_dir.mkdir(parents=True, exist_ok=True)
    staging_dir.mkdir(parents=True, exist_ok=True)

    stats: dict[str, dict] = {}
    failed: list[str] = []
    for name in DATASETS:
        try:
            raw = read_dataset(locate(input_dir, name))
        except (FileNotFoundError, ValueError):  # read_dataset đã log lý do
            failed.append(name)
            continue
        valid, reject = validate_dataset(name, raw, refs)
        valid.to_csv(staging_dir / f"{name}_valid.csv", index=False, encoding="utf-8")
        reject.to_csv(reject_dir / f"{name}_reject.csv", index=False, encoding="utf-8")
        counts = Counter(code for codes in reject["error_code"] for code in codes.split("|"))
        stats[name] = {"input": len(raw), "valid": len(valid), "rejected": len(reject), "errors": dict(counts)}
        log.info("validated | dataset=%s | input=%d | valid=%d | rejected=%d | errors=%s",
                 name, len(raw), len(valid), len(reject), dict(counts))

    report = build_report(stats, run_id=run_id, out_dir=report_dir or SETTINGS.report_dir)
    return {"run_id": run_id, "stats": stats, "failed": failed, "report": report,
            "reject_dir": reject_dir, "staging_dir": staging_dir}
