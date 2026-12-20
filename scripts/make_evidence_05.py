"""Sinh minh chứng Buổi 5 (05-extract / 05-profiling / 05-normalize / 05-staging-runner / 05-logging).

Chạy sau khi đã có batch data/incremental/day_2026-07-01/:
    python scripts/make_evidence_05.py [--input-dir ...]
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
EVIDENCE = ROOT / "docs" / "evidence"
LOG_FILE = ROOT / "logs" / "pipeline.log"

# Xóa log cũ TRƯỚC khi import src.* (import extract_files sẽ mở file log).
LOG_FILE.unlink(missing_ok=True)

import pandas as pd  # noqa: E402

from src.config import SETTINGS  # noqa: E402
from src.extract_files import profile, read_dataset  # noqa: E402
from src.transform import normalize  # noqa: E402

DATASETS = ["customers", "products", "orders", "order_items", "payments"]
pd.set_option("display.width", 250)
pd.set_option("display.max_columns", 50)
pd.set_option("display.max_colwidth", 32)


def locate(input_dir: Path, dataset: str) -> Path:
    for ext in (".csv", ".json"):
        if (input_dir / f"{dataset}_daily{ext}").exists():
            return input_dir / f"{dataset}_daily{ext}"
    return input_dir / f"{dataset}_daily.csv"


def write(name: str, lines: list[str]) -> None:
    (EVIDENCE / name).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote docs/evidence/{name}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-dir", type=Path, default=SETTINGS.incremental_dir / "day_2026-07-01")
    args = parser.parse_args()
    input_dir = args.input_dir if args.input_dir.is_absolute() else ROOT / args.input_dir
    rel = input_dir.relative_to(ROOT) if input_dir.is_relative_to(ROOT) else input_dir

    # ---- 1.2 extract --------------------------------------------------------------
    frames: dict[str, pd.DataFrame] = {}
    lines = [f"# Session 05 - 1.2 read_dataset() | input_dir={rel}", ""]
    for ds in DATASETS:
        path = locate(input_dir, ds)
        try:
            frames[ds] = read_dataset(path)
            lines.append(f"[SUCCESS] {path.name}: {len(frames[ds])} rows x {frames[ds].shape[1]} cols")
        except (FileNotFoundError, ValueError) as exc:
            lines.append(f"[ERROR] {path.name} -> {type(exc).__name__}: {exc}")

    lines += ["", "# Demo bắt lỗi"]
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        (tmp / "customers.xlsx").write_text("x", encoding="utf-8")
        (tmp / "empty.csv").write_text("customer_id,email\n", encoding="utf-8")
        for bad in [input_dir / "missing.csv", tmp / "customers.xlsx", tmp / "empty.csv"]:
            try:
                read_dataset(bad)
                lines.append(f"[UNEXPECTED] {bad.name} read OK")
            except (FileNotFoundError, ValueError) as exc:
                lines.append(f"[ERROR] {bad.name} -> {type(exc).__name__}: {exc}")
    write("05-extract.txt", lines)

    # ---- 1.3 profiling ------------------------------------------------------------
    lines = [f"# Session 05 - 1.3 profile() | input_dir={rel}", ""]
    for ds, df in frames.items():
        p = profile(df)
        lines.append(f"dataset={ds}_daily rows={p['rows']} cols={len(p['columns'])} "
                     f"missing={p['missing']} duplicates={p['duplicates']}")
        lines.append(f"  columns={p['columns']}")
        lines.append("")
    write("05-profiling.txt", lines)

    # ---- 1.4 normalize: before vs after -------------------------------------------
    lines = [f"# Session 05 - 1.4 normalize() Before vs After (5 dòng mẫu / dataset) | input_dir={rel}", ""]
    for ds, raw in frames.items():
        snapshot = raw.copy(deep=True)
        clean = normalize(raw)
        immut = "OK (input không đổi)" if raw.equals(snapshot) else "VIOLATED"

        # Ưu tiên các dòng có giá trị text thay đổi sau trim/lowercase, bù bằng dòng đầu.
        text_changed = pd.Series(False, index=raw.index)
        for before_col, after_col in zip(raw.columns, clean.columns):
            b, a = raw[before_col], clean[after_col]
            if pd.api.types.is_datetime64_any_dtype(a) or pd.api.types.is_numeric_dtype(a):
                continue
            text_changed |= (b.astype(str) != a.astype(str)) & b.notna()
        sample_idx = list(raw.index[text_changed][:5])
        sample_idx += [i for i in raw.index if i not in sample_idx][: 5 - len(sample_idx)]

        lines.append("=" * 100)
        lines.append(f"dataset={ds} | rows={len(raw)} | RAW immutability: {immut} | "
                     f"dòng có text đổi do trim/lowercase: {int(text_changed.sum())}")
        lines.append("-- column names: " + ", ".join(
            f"{b!r}->{a!r}" if b != a else repr(a) for b, a in zip(raw.columns, clean.columns)))
        lines.append("-- dtypes (before -> after):")
        for b, a in zip(raw.columns, clean.columns):
            if str(raw[b].dtype) != str(clean[a].dtype):
                lines.append(f"     {a}: {raw[b].dtype} -> {clean[a].dtype}")
        coerced = {c: int(clean[c].isna().sum() - raw[b].isna().sum())
                   for b, c in zip(raw.columns, clean.columns)
                   if clean[c].isna().sum() > raw[b].isna().sum()}
        lines.append(f"-- giá trị parse lỗi -> NaN/NaT (coerce): {coerced or 'none'}")
        lines.append(f"-- BEFORE (rows {sample_idx}):")
        lines.append(raw.loc[sample_idx].to_string())
        lines.append("-- AFTER:")
        lines.append(clean.loc[sample_idx].to_string())
        lines.append("")
    write("05-normalize.txt", lines)

    # ---- 2.1 staging runner -------------------------------------------------------
    cmd = [sys.executable, "scripts/run_file_pipeline.py", "--input-dir", str(rel)]
    run = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8")
    staging = SETTINGS.staging_dir
    tree = [f"{staging.relative_to(ROOT).as_posix()}/"]
    files = sorted(staging.glob("*"))
    for i, f in enumerate(files):
        n_rows = len(pd.read_csv(f)) if f.suffix == ".csv" else "-"
        branch = "└──" if i == len(files) - 1 else "├──"
        tree.append(f"{branch} {f.name:<24} {f.stat().st_size:>9,} bytes  {n_rows} rows")
    write("05-staging-runner.txt", [
        f"$ python scripts/run_file_pipeline.py --input-dir {rel.as_posix()}",
        run.stdout.rstrip(), run.stderr.rstrip(), f"(exit code {run.returncode})", "",
        "$ tree data/staging/", *tree,
    ])

    # ---- 1.5 logging --------------------------------------------------------------
    write("05-logging.txt", [
        "# Session 05 - 1.5 trích logs/pipeline.log (2 handler: console + file, INFO + ERROR)",
        "# Nội dung dưới đây là file log thật sau khi chạy make_evidence_05.py (extract + runner).",
        "",
        LOG_FILE.read_text(encoding="utf-8").rstrip(),
    ])


if __name__ == "__main__":
    main()
