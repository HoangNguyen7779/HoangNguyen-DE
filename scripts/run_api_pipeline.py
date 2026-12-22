"""Runner Buổi 6: Mock API -> RAW (data/raw/<run_id>/) -> normalize -> UPSERT core.* -> watermark.

Chạy:  python scripts/run_api_pipeline.py [--resources orders customers ...] [--incremental] [--no-load]
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.pipeline import API_RESOURCES, ingest_api  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description="REST API ingestion -> core")
    parser.add_argument("--resources", nargs="+", choices=list(API_RESOURCES), default=None,
                        help="mặc định: cả 5 resource theo thứ tự FK")
    parser.add_argument("--incremental", action="store_true",
                        help="dùng watermark updated_at trong metadata/pipeline_state.json")
    parser.add_argument("--page-size", type=int, default=100)
    parser.add_argument("--run-id", default=None)
    parser.add_argument("--no-load", action="store_true", help="chỉ fetch + lưu RAW, không ghi DB")
    args = parser.parse_args()

    try:
        summary = ingest_api(args.resources, run_id=args.run_id, incremental=args.incremental,
                             page_size=args.page_size, load=not args.no_load)
    except Exception as exc:  # noqa: BLE001 - runner: in lỗi rõ ràng, exit code != 0
        print(f"FAILED: {type(exc).__name__}: {exc}", file=sys.stderr)
        if exc.__cause__ is not None:
            print(f"  caused by: {type(exc.__cause__).__name__}: {exc.__cause__}", file=sys.stderr)
        return 1
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
