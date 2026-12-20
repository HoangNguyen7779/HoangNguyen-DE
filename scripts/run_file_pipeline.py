"""Batch runner RAW -> STAGING: read_dataset -> profile -> normalize -> <dataset>_clean.csv.

Chạy:  python scripts/run_file_pipeline.py [--input-dir data/incremental/day_2026-07-01]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.config import SETTINGS  # noqa: E402
from src.extract_files import profile, read_dataset  # noqa: E402
from src.logger import get_logger  # noqa: E402
from src.transform import normalize  # noqa: E402

DATASETS = ["customers", "products", "orders", "order_items", "payments"]
DEFAULT_INPUT = SETTINGS.incremental_dir / "day_2026-07-01"


def md5(path: Path) -> str:
    return hashlib.md5(path.read_bytes()).hexdigest()


def locate(input_dir: Path, dataset: str) -> Path:
    # payments đến dạng .json, các bảng còn lại .csv; ưu tiên file đang có.
    for ext in (".csv", ".json"):
        candidate = input_dir / f"{dataset}_daily{ext}"
        if candidate.exists():
            return candidate
    return input_dir / f"{dataset}_daily.csv"  # để read_dataset báo FileNotFoundError


def main() -> int:
    parser = argparse.ArgumentParser(description="RAW -> STAGING file pipeline")
    parser.add_argument("--input-dir", type=Path, default=DEFAULT_INPUT)
    parser.add_argument("--output-dir", type=Path, default=SETTINGS.staging_dir)
    args = parser.parse_args()

    log = get_logger()
    input_dir = args.input_dir if args.input_dir.is_absolute() else SETTINGS.root / args.input_dir
    output_dir = args.output_dir if args.output_dir.is_absolute() else SETTINGS.root / args.output_dir
    output_dir.mkdir(parents=True, exist_ok=True)
    SETTINGS.metadata_dir.mkdir(parents=True, exist_ok=True)

    log.info("pipeline start | input_dir=%s | output_dir=%s", input_dir, output_dir)
    raw_files = sorted(p for p in input_dir.glob("*") if p.is_file()) if input_dir.is_dir() else []
    checksums_before = {p.name: md5(p) for p in raw_files}

    failed: list[str] = []
    for dataset in DATASETS:
        path = locate(input_dir, dataset)
        try:
            raw_df = read_dataset(path)
        except (FileNotFoundError, ValueError) as exc:
            # read_dataset đã ghi ERROR kèm path; ở đây ghi thêm ngữ cảnh batch rồi đi tiếp.
            log.error("skip dataset | dataset=%s | path=%s | reason=%s", dataset, path, exc)
            failed.append(dataset)
            continue

        stats = profile(raw_df)
        missing_total = sum(stats["missing"].values())
        log.info("profile | dataset=%s | rows=%d | cols=%d | missing_total=%d | duplicates=%d",
                 dataset, stats["rows"], len(stats["columns"]), missing_total, stats["duplicates"])
        (SETTINGS.metadata_dir / f"{dataset}_profile.json").write_text(
            json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf-8")

        clean_df = normalize(raw_df)
        out_path = output_dir / f"{dataset}_clean.csv"
        clean_df.to_csv(out_path, index=False, encoding="utf-8")
        log.info("staging written | dataset=%s | input_rows=%d | output_rows=%d | path=%s",
                 dataset, len(raw_df), len(clean_df), out_path)

    checksums_after = {p.name: md5(p) for p in raw_files}
    changed = [name for name in checksums_before if checksums_before[name] != checksums_after.get(name)]
    if changed:
        log.error("RAW immutability violated | changed=%s", changed)
    else:
        log.info("RAW immutability ok | %d input files unchanged (md5 before == after)", len(raw_files))
        for name, digest in checksums_before.items():
            log.info("  md5 %s %s", digest, name)

    ok = not failed and not changed
    log.info("pipeline %s | succeeded=%d | failed=%s",
             "done" if ok else "finished with errors", len(DATASETS) - len(failed), failed or "none")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
