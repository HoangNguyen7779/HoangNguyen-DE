"""Buổi 7: validate một batch file, tách valid/reject, ghi DQ report. Cần Postgres (đọc ID tham chiếu).

Chạy:  python scripts/run_dq_pipeline.py [--input-dir data/dirty/day_2026-07-02] [--check-load]

--check-load: upsert thử các dòng valid vào CORE trong một transaction rồi ROLLBACK, để chứng minh
              chúng qua được mọi constraint của Postgres mà không làm đổi dữ liệu.
"""
from __future__ import annotations

import argparse
import hashlib
import sys
from contextlib import contextmanager
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pandas as pd  # noqa: E402

from src.config import SETTINGS  # noqa: E402
from src.load_postgres import table_counts, upsert_dataframe  # noqa: E402
from src.logger import get_logger  # noqa: E402
from src.pipeline import new_run_id  # noqa: E402
from src.quarantine import DATASETS, run_quarantine  # noqa: E402
from src.transform import normalize  # noqa: E402

log = get_logger()


def checksums(input_dir: Path) -> dict[str, str]:
    return {p.name: hashlib.md5(p.read_bytes()).hexdigest() for p in sorted(input_dir.glob("*")) if p.is_file()}


class SharedConnection:
    """Đóng vai Engine cho upsert_dataframe(): mọi begin() dùng chung một transaction bên ngoài."""

    def __init__(self, conn):
        self.conn = conn

    @contextmanager
    def begin(self):
        with self.conn.begin_nested():
            yield self.conn


def check_load(staging_dir: Path, datasets: list[str]) -> None:
    from src.database import engine

    before = {n: table_counts(n) for n in DATASETS}
    with engine.connect() as conn:
        outer = conn.begin()
        try:
            for name in datasets:
                df = normalize(pd.read_csv(staging_dir / f"{name}_valid.csv", dtype=str))
                upsert_dataframe(name, df, engine=SharedConnection(conn))
        finally:
            outer.rollback()
    if before != {n: table_counts(n) for n in DATASETS}:
        raise RuntimeError("CORE changed after rollback")
    log.info("check-load ok | valid rows pass every CORE constraint | rolled back, CORE row counts unchanged")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input-dir", type=Path, default=SETTINGS.root / "data/dirty/day_2026-07-02")
    parser.add_argument("--check-load", action="store_true")
    args = parser.parse_args()

    run_id = new_run_id()
    before = checksums(args.input_dir)
    log.info("dq start | run_id=%s | input_dir=%s", run_id, args.input_dir.name)
    result = run_quarantine(args.input_dir, run_id)

    raw_ok = before == checksums(args.input_dir)
    log.log(20 if raw_ok else 40, "RAW %s | %d input files, md5 before %s after",
            "unchanged" if raw_ok else "CHANGED", len(before), "==" if raw_ok else "!=")
    if args.check_load:
        check_load(result["staging_dir"], list(result["stats"]))

    print()
    print(pd.read_csv(result["report"]).drop(columns="run_id").to_string(index=False))
    log.info("dq done | run_id=%s | report=%s | failed_datasets=%s", run_id,
             result["report"].relative_to(SETTINGS.root).as_posix(), result["failed"] or "none")
    return 0 if raw_ok and not result["failed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
