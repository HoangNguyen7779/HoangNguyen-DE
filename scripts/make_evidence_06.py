"""Sinh minh chứng Buổi 6 vào docs/evidence/:

  06-explore-log.txt   Bài 1: health, auth (đúng/sai/thiếu key), pagination, updated_after, 5 endpoints
  06-retry-log.txt     Bài 2: dừng mock-api -> retry 1s/2s/4s -> RuntimeError; bật lại -> thành công
  06-fetch-log.txt     Bài 3: log phân trang + RAW saved (Run 1)
  06-upsert-log.txt    Bài 4: [UPSERT] inserted/updated + COUNT(*) verify (Run 1)
  06-idempotency.txt   Bài 5: Run 1 vs Run 2 cùng dữ liệu, COUNT(*) / COUNT(DISTINCT pk)

Yêu cầu: docker compose up -d postgres mock-api. Chạy MỘT lần trên DB mới nạp seed để Run 1 là cold start.
    python scripts/make_evidence_06.py [--skip-retry]
"""
from __future__ import annotations

import argparse
import logging
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
EVIDENCE = ROOT / "docs" / "evidence"

import requests  # noqa: E402

from src import api_client  # noqa: E402
from src.config import SETTINGS  # noqa: E402
from src.load_postgres import table_counts  # noqa: E402
from src.logger import LOG_FORMAT, get_logger  # noqa: E402
from src.pipeline import API_RESOURCES, ingest_api  # noqa: E402

MASK = "******"
log = get_logger()


class ListHandler(logging.Handler):
    def __init__(self):
        super().__init__(logging.INFO)
        self.lines: list[str] = []
        self.setFormatter(logging.Formatter(LOG_FORMAT))

    def emit(self, record):
        self.lines.append(self.format(record))


def capture() -> ListHandler:
    h = ListHandler()
    log.addHandler(h)
    return h


def write(name: str, lines: list[str]) -> None:
    text = "\n".join(lines) + "\n"
    assert SETTINGS.api_key not in text, f"API key leaked into {name}"
    (EVIDENCE / name).write_text(text, encoding="utf-8")
    print(f"wrote docs/evidence/{name}")


def show_headers(headers: dict) -> str:
    return "{" + ", ".join(f"{k}: {MASK if k.lower() == 'x-api-key' else v}" for k, v in headers.items()) + "}"


# ------------------------------------------------------------------ Bài 1 -------------------------
def explore() -> None:
    base = SETTINGS.api_url.rstrip("/")
    good = {"X-API-Key": SETTINGS.api_key}
    lines = ["# Session 06 - Bài 1: API exploration",
             f"# base_url={base} | api_key from env MOCK_API_KEY = {MASK}", ""]

    def call(label, path, headers=None, params=None):
        r = requests.get(f"{base}{path}", headers=headers or {}, params=params, timeout=10)
        body = r.json()
        q = "&".join(f"{k}={v}" for k, v in (params or {}).items())
        url = path + (f"?{q}" if q else "")
        if isinstance(body, dict) and "data" in body:
            ids = [next(iter(row.values())) for row in body["data"]]
            summary = (f"{len(body['data'])} rows has_next={str(body['has_next']).lower()} total={body['total']} "
                       f"page={body['page']} page_size={body['page_size']}"
                       + (f" first={ids[0]} last={ids[-1]}" if ids else ""))
        else:
            summary = str(body)
        lines.append(f"[{label}] GET {url} headers={show_headers(headers or {})}")
        lines.append(f"    -> {r.status_code} {r.reason} | {summary}")
        return r, body

    lines.append("## 1. Health check")
    call("health", "/health")
    lines += ["", "## 2. Authentication"]
    call("auth ok", "/orders", good, {"page": 1, "page_size": 1})
    call("sai key", "/orders", {"X-API-Key": "wrong-key"}, {"page": 1, "page_size": 1})
    call("thiếu header", "/orders", None, {"page": 1, "page_size": 1})

    lines += ["", "## 3. Pagination (page >= 1, page_size 1..500, mặc định 100)"]
    call("page 1", "/orders", good, {"page": 1, "page_size": 10})
    call("page 60 (cuối)", "/orders", good, {"page": 60, "page_size": 10})
    call("quá trang cuối", "/orders", good, {"page": 61, "page_size": 10})
    _, body = call("mặc định", "/orders", good)
    lines.append(f"    keys={list(body)} | data[0] keys={list(body['data'][0])}")
    r, body = call("page_size=501", "/orders", good, {"page_size": 501})
    r, body = call("page=0", "/orders", good, {"page": 0})

    lines += ["", "## 4. Incremental filter updated_after (ISO 8601, so sánh > cutoff)"]
    call("updated_after hợp lệ", "/orders", good, {"updated_after": "2026-07-01T12:00:00Z", "page_size": 10})
    call("updated_after +07:00", "/orders", good, {"updated_after": "2026-07-01T19:00:00+07:00", "page_size": 10})
    call("updated_after sai định dạng", "/orders", good, {"updated_after": "01/07/2026"})

    lines += ["", "## 5. Năm endpoint nghiệp vụ (page_size=500 để đếm nhanh)"]
    for res in API_RESOURCES:
        call(res, f"/{res}", good, {"page": 1, "page_size": 500})
    write("06-explore-log.txt", lines)


# ------------------------------------------------------------------ Bài 2 -------------------------
def compose(*args: str) -> str:
    out = subprocess.run(["docker", "compose", *args], cwd=ROOT, capture_output=True, text=True)
    return (out.stdout + out.stderr).strip()


def wait_health(timeout: float = 30) -> bool:
    end = time.time() + timeout
    while time.time() < end:
        try:
            if requests.get(f"{SETTINGS.api_url}/health", timeout=2).status_code == 200:
                return True
        except requests.RequestException:
            pass
        time.sleep(0.5)
    return False


def retry_demo() -> None:
    lines = ["# Session 06 - Bài 2: bounded retry + exponential backoff",
             "# client: timeout=10, max_retries=3, backoff_seconds=1 -> chờ 1s, 2s, 4s", ""]
    lines += ["$ docker compose stop mock-api", compose("stop", "mock-api"), ""]

    h = capture()
    t0 = time.perf_counter()
    try:
        api_client.fetch_all_pages("orders", page_size=100)
        lines.append("[UNEXPECTED] call succeeded while API stopped")
    except RuntimeError as exc:
        elapsed = time.perf_counter() - t0
        log.removeHandler(h)
        lines += h.lines
        lines += ["", f"=> raised {type(exc).__name__}: {exc}",
                  f"   __cause__ = {type(exc.__cause__).__name__}: {str(exc.__cause__)[:160]}",
                  f"   elapsed = {elapsed:.1f}s (backoff 1 + 2 + 4 = 7s; phần còn lại là ~2-3s mỗi lần Windows từ chối kết nối localhost: thử ::1 rồi 127.0.0.1)"]
    finally:
        log.removeHandler(h)

    lines += ["", "$ docker compose start mock-api", compose("start", "mock-api"),
              f"health ready = {wait_health()}", ""]
    h = capture()
    try:
        page = api_client.fetch_page("orders", 1, page_size=10)
        lines += h.lines
        lines.append(f"=> OK: {len(page['data'])} rows, total={page['total']}, has_next={page['has_next']}")
    finally:
        log.removeHandler(h)

    lines += ["", "# Lỗi 4xx không retry (gọi lại cũng sai): sai key -> 401 ngay lần đầu"]
    h = capture()
    try:
        api_client.fetch_page("orders", 1, api_key="wrong-key")
    except RuntimeError as exc:
        lines += h.lines
        lines.append(f"=> raised {type(exc).__name__}: {exc}")
    finally:
        log.removeHandler(h)
    write("06-retry-log.txt", lines)


# ------------------------------------------------------------------ Bài 3-5 -----------------------
def counts() -> dict[str, dict[str, int]]:
    return {t: table_counts(t) for t in API_RESOURCES.values()}


def rollback_demo() -> list[str]:
    """1 batch gồm 1 dòng hợp lệ + 1 dòng vi phạm CHECK channel -> cả batch rollback."""
    import pandas as pd
    from sqlalchemy import text

    from src.database import engine
    from src.load_postgres import upsert_dataframe

    lines = ["# Transaction rollback: batch 2 dòng, dòng 2 có channel='fax' (vi phạm CHECK)"]
    with engine.connect() as conn:
        cust = conn.execute(text("SELECT customer_id FROM core.customers ORDER BY customer_id LIMIT 1")).scalar_one()
    row = {"customer_id": cust, "order_date": pd.Timestamp("2026-07-01T10:00:00Z"), "status": "pending",
           "shipping_city": "Ha Noi", "order_total": 0, "source_system": "rollback_demo"}
    df = pd.DataFrame([{**row, "order_id": "ORD999901", "channel": "web"},
                       {**row, "order_id": "ORD999902", "channel": "fax"}])
    before = table_counts("orders")
    try:
        upsert_dataframe("orders", df)
        lines.append("[UNEXPECTED] batch committed")
    except Exception as exc:  # noqa: BLE001
        msg = str(getattr(exc, "orig", exc)).splitlines()[0]
        lines.append(f"=> {type(exc).__name__}: {msg}")
    after = table_counts("orders")
    with engine.connect() as conn:
        n = conn.execute(text("SELECT COUNT(*) FROM core.orders WHERE order_id IN ('ORD999901','ORD999902')")).scalar_one()
    lines += [f"SELECT COUNT(*) FROM core.orders: trước={before['count']} sau={after['count']}",
              f"SELECT COUNT(*) FROM core.orders WHERE order_id IN ('ORD999901','ORD999902') = {n}"
              f" -> dòng hợp lệ ORD999901 cũng không được ghi (rollback cả batch)"]
    return lines


def load_runs() -> None:
    before = counts()
    runs = []
    for i in (1, 2):
        h = capture()
        try:
            summary = ingest_api()
        finally:
            log.removeHandler(h)
        runs.append({"summary": summary, "log": h.lines, "after": counts()})

    run1 = runs[0]
    fetch_lines = ["# Session 06 - Bài 3: pagination + RAW capture (Run 1)",
                   f"# run_id={run1['summary']['run_id']} | page_size=100", ""]
    fetch_lines += [ln for ln in run1["log"] if "fetch " in ln or "RAW saved" in ln or "api ingest" in ln]
    fetch_lines += ["", "# Tổng kết"]
    for res, info in run1["summary"]["resources"].items():
        fetch_lines.append(f"resource={res:<11} pages={info['pages']} rows={info['fetched']:<5} RAW={info['raw']}")
    write("06-fetch-log.txt", fetch_lines)

    up_lines = ["# Session 06 - Bài 4: UPSERT core.* (Run 1, transaction/batch per table)",
                f"# run_id={run1['summary']['run_id']}", ""]
    up_lines += [ln for ln in run1["log"] if "[UPSERT]" in ln or "watermark" in ln]
    up_lines += ["", "# Verification"]
    for res, info in run1["summary"]["resources"].items():
        t = API_RESOURCES[res]
        up_lines.append(
            f"[UPSERT] table=core.{t} incoming={info['inserted_or_updated']} inserted={info['inserted']} "
            f"updated={info['updated']} | Verification: SELECT COUNT(*) FROM core.{t} = {run1['after'][t]['count']} "
            f"(trước run: {before[t]['count']}, +{run1['after'][t]['count'] - before[t]['count']})")
    up_lines += ["", *rollback_demo()]
    write("06-upsert-log.txt", up_lines)

    idem = ["# Session 06 - Bài 5: idempotency (cùng payload API nạp 2 lần liên tiếp)", ""]
    hdr = f"{'table':<12} {'before':>7} | {'R1 ins':>6} {'R1 upd':>6} {'R1 cnt':>7} {'R1 dist':>7} | " \
          f"{'R2 ins':>6} {'R2 upd':>6} {'R2 cnt':>7} {'R2 dist':>7} | result"
    idem += [hdr, "-" * len(hdr)]
    for res, t in API_RESOURCES.items():
        r1, r2 = runs[0]["summary"]["resources"][res], runs[1]["summary"]["resources"][res]
        a1, a2 = runs[0]["after"][t], runs[1]["after"][t]
        ok = (r2["inserted"] == 0 and r2["updated"] == r2["inserted_or_updated"]
              and a1 == a2 and a1["count"] == a1["distinct_pk"])
        idem.append(f"{t:<12} {before[t]['count']:>7} | {r1['inserted']:>6} {r1['updated']:>6} {a1['count']:>7} "
                    f"{a1['distinct_pk']:>7} | {r2['inserted']:>6} {r2['updated']:>6} {a2['count']:>7} "
                    f"{a2['distinct_pk']:>7} | {'PASS' if ok else 'FAIL'}")
    idem += ["", f"Run 1 run_id={runs[0]['summary']['run_id']}", f"Run 2 run_id={runs[1]['summary']['run_id']}",
             "", "# Run 2 log", *[ln for ln in runs[1]["log"] if "[UPSERT]" in ln]]
    write("06-idempotency.txt", idem)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-retry", action="store_true")
    parser.add_argument("--skip-load", action="store_true")
    parser.add_argument("--rollback-only", action="store_true",
                        help="chỉ chạy demo rollback và nối vào 06-upsert-log.txt")
    args = parser.parse_args()
    if args.rollback_only:
        path = EVIDENCE / "06-upsert-log.txt"
        path.write_text(path.read_text(encoding="utf-8") + "\n" + "\n".join(rollback_demo()) + "\n", encoding="utf-8")
        print("appended rollback demo to docs/evidence/06-upsert-log.txt")
        return
    if not wait_health(5):
        sys.exit("mock API không phản hồi: docker compose up -d mock-api")
    explore()
    if not args.skip_retry:
        retry_demo()
    if not args.skip_load:
        load_runs()


if __name__ == "__main__":
    main()
