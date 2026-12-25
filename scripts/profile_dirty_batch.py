"""Buổi 7 - Bước 1: blind profiling một batch, chỉ dùng thống kê chung, chưa áp business rule nào.

Với mỗi dataset in ra: số dòng, missing, PK trùng, giá trị không parse được (số/ngày),
min/max, phân bố các cột ít giá trị, và ID/email lệch mẫu phổ biến.

Chạy:  python scripts/profile_dirty_batch.py [--input-dir data/dirty/day_2026-07-02]
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pandas as pd  # noqa: E402

from src.config import SETTINGS  # noqa: E402
from src.extract_files import profile, read_dataset  # noqa: E402
from src.load_postgres import PK  # noqa: E402
from src.quarantine import locate  # noqa: E402
from src.transform import DATETIME_SUFFIXES, NUMERIC_COLUMNS, normalize  # noqa: E402

MAX_CATEGORIES = 12


def shape(value: str) -> str:
    """'CUS000001' -> 'A9': gộp cụm chữ/số để thấy giá trị lệch mẫu."""
    return re.sub(r"[0-9]+", "9", re.sub(r"[^\W\d_]+", "A", value))


def profile_dataset(name: str, raw: pd.DataFrame) -> list[str]:
    pk = PK[name]
    clean = normalize(raw)
    stats = profile(raw)
    lines = [f"## {name}: {stats['rows']} rows, {len(stats['columns'])} cols, "
             f"{stats['duplicates']} fully duplicated rows"]

    missing = {c: n for c, n in stats["missing"].items() if n}
    lines.append(f"missing        : {missing or 'none'}")

    dup = raw[raw[pk].duplicated(keep=False) & raw[pk].notna()]
    lines.append(f"duplicate {pk}: {dup[pk].nunique()} key(s), {len(dup)} rows")
    for key, group in dup.groupby(pk):
        differs = [c for c in raw.columns if group[c].nunique(dropna=False) > 1]
        lines.append(f"    {key} x{len(group)} differs in {differs or 'nothing (identical)'}")

    for col in raw.columns:
        is_number = col in NUMERIC_COLUMNS
        is_date = col.endswith(DATETIME_SUFFIXES)
        if is_number or is_date:
            bad = raw[clean[col].isna() & raw[col].notna()]
            lines.append(f"{col:<15}: min={clean[col].min()} max={clean[col].max()} unparseable={len(bad)}"
                         + (f" {bad[[pk, col]].values.tolist()}" if len(bad) else ""))
        elif raw[col].nunique() <= MAX_CATEGORIES:
            lines.append(f"{col:<15}: {raw[col].value_counts(dropna=False).to_dict()}")
        elif col.endswith("_id") or col == "email":
            shapes = raw[col].dropna().map(shape)
            common = shapes.mode().iloc[0]
            odd = raw.loc[shapes.index[shapes != common], col].tolist()
            lines.append(f"{col:<15}: pattern={common} off_pattern={odd or 'none'} max={raw[col].dropna().max()}")
    return lines + [""]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input-dir", type=Path, default=SETTINGS.root / "data/dirty/day_2026-07-02")
    args = parser.parse_args()
    lines = [f"# Blind profiling: {args.input_dir.name} (chưa áp business rule)", ""]
    for name in PK:
        lines += profile_dataset(name, read_dataset(locate(args.input_dir, name)))
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
