"""DQ report theo dataset và kiểm tra invariant Input = Valid + Rejected."""
from __future__ import annotations

from collections.abc import Mapping
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd

COLUMNS = ["run_id", "dataset", "input", "valid", "rejected", "reject_rate_pct", "error_codes", "invariant_ok"]


def build_report(stats: Mapping[str, Mapping], run_id: str | None = None, out_dir: str | Path = 'reports') -> Path:
    """Ghi <out_dir>/dq_report_<run_id>.csv và trả về đường dẫn.

    stats: {dataset: {"input": n, "valid": n, "rejected": n, "errors": {error_code: n}}} ("errors" tùy chọn).
    Một dòng có thể mang nhiều error_code nên tổng "errors" có thể lớn hơn "rejected".
    Invariant sai thì vẫn ghi report (để điều tra) rồi raise ValueError.
    """
    run_id = run_id or datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    rows = []
    for dataset, s in stats.items():
        total, valid, rejected = int(s["input"]), int(s["valid"]), int(s["rejected"])
        errors = s.get("errors") or {}
        rows.append({
            "run_id": run_id, "dataset": dataset, "input": total, "valid": valid, "rejected": rejected,
            "reject_rate_pct": round(100 * rejected / total, 2) if total else 0.0,
            "error_codes": "; ".join(f"{code}={n}" for code, n in sorted(errors.items())),
            "invariant_ok": total == valid + rejected,
        })

    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    path = out_dir / f"dq_report_{run_id}.csv"
    pd.DataFrame(rows, columns=COLUMNS).to_csv(path, index=False, encoding="utf-8")

    broken = [f"{r['dataset']}: {r['input']} != {r['valid']} + {r['rejected']}" for r in rows if not r["invariant_ok"]]
    if broken:
        raise ValueError(f"Input = Valid + Rejected violated ({'; '.join(broken)}); see {path}")
    return path
