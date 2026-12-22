"""Pipeline ingestion.

Buổi 6 (đã làm): ingest_api() = API -> RAW (data/raw/<run_id>/) -> normalize -> upsert CORE -> watermark.

Buổi 8 - mục tiêu cuối (run() bên dưới vẫn là skeleton):
Source(file/API) -> RAW -> normalize -> validate -> reject/valid -> upsert CORE
-> DQ report -> checkpoint/watermark -> optional refresh MART.
"""
from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd

from src.api_client import fetch_all_pages
from src.config import SETTINGS
from src.logger import get_logger
from src.transform import normalize

log = get_logger()

# Thứ tự theo FK: bảng cha trước bảng con. Key = resource trên API, value = bảng core.
API_RESOURCES = {
    "customers": "customers",
    "products": "products",
    "orders": "orders",
    "order-items": "order_items",
    "payments": "payments",
}
STATE_FILE = SETTINGS.metadata_dir / "pipeline_state.json"


def new_run_id() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")


# ---------------------------------------------------------------- RAW -----------------------------
def save_raw(run_id: str, resource: str, pages: list[dict], request: dict) -> Path:
    """Ghi payload nguyên bản từng trang vào data/raw/<run_id>/<resource>.json (không ghi đè)."""
    run_dir = SETTINGS.raw_dir / run_id
    run_dir.mkdir(parents=True, exist_ok=True)
    path = run_dir / f"{resource}.json"
    doc = {
        "run_id": run_id,
        "resource": resource,
        "fetched_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "request": request,  # base_url/params; KHÔNG chứa API key
        "page_count": len(pages),
        "row_count": sum(len(p.get("data", [])) for p in pages),
        "pages": pages,       # response body từng trang, giữ nguyên
    }
    # mode "x": file RAW đã tồn tại thì báo lỗi thay vì ghi đè -> RAW bất biến theo run_id.
    with path.open("x", encoding="utf-8") as fh:
        json.dump(doc, fh, ensure_ascii=False, indent=2)
    return path


def read_raw(path: Path) -> pd.DataFrame:
    doc = json.loads(Path(path).read_text(encoding="utf-8"))
    rows = [row for page in doc["pages"] for row in page.get("data", [])]
    # dtype=object giữ giá trị như API trả về (chuỗi số "19156500.00"), ép kiểu để normalize() lo.
    return pd.DataFrame(rows, dtype=object)


# ---------------------------------------------------------------- watermark -----------------------
def read_state(path: Path = STATE_FILE) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"watermarks": {}, "last_successful_run": None}


def write_state(state: dict, path: Path = STATE_FILE) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(path)  # ghi file tạm rồi đổi tên: không để lại state ghi dở


def _max_updated_at(df: pd.DataFrame) -> str | None:
    if "updated_at" not in df.columns or df["updated_at"].isna().all():
        return None
    return df["updated_at"].max().isoformat()


# ---------------------------------------------------------------- ingest --------------------------
def ingest_api(resources: list[str] | None = None, run_id: str | None = None, incremental: bool = False,
               page_size: int = 100, load: bool = True) -> dict:
    """API -> RAW -> normalize -> upsert core.*; watermark chỉ ghi khi mọi resource thành công."""
    from src.load_postgres import upsert_dataframe  # import muộn: chế độ --no-load không cần DB

    resources = resources or list(API_RESOURCES)
    unknown = [r for r in resources if r not in API_RESOURCES]
    if unknown:
        raise ValueError(f"Unknown resources {unknown}; expected {list(API_RESOURCES)}")
    resources = [r for r in API_RESOURCES if r in resources]  # ép đúng thứ tự FK

    run_id = run_id or new_run_id()
    ingested_at = datetime.now(timezone.utc)
    state = read_state()
    summary: dict = {"run_id": run_id, "resources": {}}
    new_watermarks: dict[str, str] = {}
    log.info("api ingest start | run_id=%s | resources=%s | incremental=%s", run_id, resources, incremental)

    for resource in resources:
        table = API_RESOURCES[resource]
        updated_after = state["watermarks"].get(resource) if incremental else None
        pages: list[dict] = []
        rows = fetch_all_pages(resource, updated_after=updated_after, page_size=page_size, raw_pages=pages)

        request = {"base_url": SETTINGS.api_url, "resource": resource,
                   "params": {"page_size": page_size, "updated_after": updated_after}}
        raw_path = save_raw(run_id, resource, pages, request)
        log.info("RAW saved | resource=%s | rows=%d | path=%s", resource, len(rows),
                 raw_path.relative_to(SETTINGS.root).as_posix())

        info = {"fetched": len(rows), "pages": len(pages), "raw": raw_path.relative_to(SETTINGS.root).as_posix()}
        if rows:
            df = normalize(read_raw(raw_path))  # normalize từ file RAW, không từ bộ nhớ
            df["ingested_at"] = ingested_at
            if load:
                info.update(upsert_dataframe(table, df))
            wm = _max_updated_at(df)
            if wm:
                new_watermarks[resource] = wm
        summary["resources"][resource] = info

    if load:
        state["watermarks"].update(new_watermarks)
        state["last_successful_run"] = {"run_id": run_id, "finished_at":
                                        datetime.now(timezone.utc).isoformat(timespec="seconds")}
        write_state(state)
        log.info("watermark saved | path=%s | %s", STATE_FILE.relative_to(SETTINGS.root).as_posix(),
                 state["watermarks"])
    log.info("api ingest done | run_id=%s", run_id)
    return summary


def run(input_dir=Path('data/incremental/day_2026-07-01'), source='file', refresh=False):
    # TODO 1: tạo run_id và đọc checkpoint.
    # TODO 2: đọc file/API; API phải lưu RAW trước transform.  (API: xem ingest_api())
    # TODO 3: xử lý theo dependency order customers -> products -> orders -> order_items -> payments.
    # TODO 4: schema/business/cross-table validation + duplicate PK.
    # TODO 5: tách reject; upsert valid.
    # TODO 6: DQ report, watermark/checkpoint chỉ ghi sau successful run.
    # TODO 7: nếu refresh=True thì refresh Data Mart.
    raise NotImplementedError('Implement end-to-end pipeline')
