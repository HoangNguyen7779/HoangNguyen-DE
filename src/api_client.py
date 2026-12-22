"""HTTP client cho Mock API: API key qua header, timeout, bounded retry + exponential backoff, pagination."""
from __future__ import annotations

import time
from typing import Any

import requests

from src.config import SETTINGS
from src.logger import get_logger

log = get_logger()

DEFAULT_TIMEOUT = 10
DEFAULT_MAX_RETRIES = 3
DEFAULT_BACKOFF_SECONDS = 1.0
RESOURCES = ["customers", "products", "orders", "order-items", "payments"]


class NonRetryableAPIError(RuntimeError):
    """Lỗi 4xx (sai key, sai tham số): gọi lại cũng ra đúng lỗi đó nên không retry."""


def mask_secret(value: str | None) -> str:
    return "******" if value else "<empty>"


def _is_retryable(exc: Exception) -> bool:
    # Mất kết nối, timeout, 5xx, 429 và JSON hỏng thì có thể tự hết; 4xx còn lại thì không.
    if isinstance(exc, requests.HTTPError) and exc.response is not None:
        status = exc.response.status_code
        return status >= 500 or status == 429
    return True


def _error_detail(exc: Exception) -> str:
    if isinstance(exc, requests.HTTPError) and exc.response is not None:
        try:
            detail = exc.response.json().get("detail")
        except ValueError:
            detail = exc.response.text[:200]
        return f"HTTP {exc.response.status_code} {detail}"
    return f"{type(exc).__name__}: {exc}"


def fetch_page(
    resource: str,
    page: int,
    page_size: int = 100,
    updated_after: str | None = None,
    timeout: float = DEFAULT_TIMEOUT,
    max_retries: int = DEFAULT_MAX_RETRIES,
    backoff_seconds: float = DEFAULT_BACKOFF_SECONDS,
    base_url: str | None = None,
    api_key: str | None = None,
) -> dict[str, Any]:
    """Gọi 1 trang. Lần đầu + tối đa `max_retries` lần thử lại, chờ backoff * 2**(attempt-1) trước mỗi lần."""
    base_url = (base_url or SETTINGS.api_url).rstrip("/")
    api_key = SETTINGS.api_key if api_key is None else api_key
    if not base_url:
        raise RuntimeError("MOCK_API_URL chưa được cấu hình (.env)")

    url = f"{base_url}/{resource}"
    params: dict[str, Any] = {"page": page, "page_size": page_size}
    if updated_after:
        params["updated_after"] = updated_after
    # Key chỉ nằm trong header, không nằm trong URL/params nên log URL không lộ secret.
    headers = {"X-API-Key": api_key, "Accept": "application/json"}

    # attempt=0 là lần gọi đầu; attempt=1..max_retries là các lần retry (chờ 1s, 2s, 4s trước mỗi lần).
    attempt = 0
    while True:
        try:
            response = requests.get(url, params=params, headers=headers, timeout=timeout)
            response.raise_for_status()
            payload = response.json()
            if not isinstance(payload, dict) or not isinstance(payload.get("data"), list):
                raise ValueError(f"unexpected payload shape: keys={list(payload)[:5] if isinstance(payload, dict) else type(payload).__name__}")
            return payload
        except (requests.RequestException, ValueError) as exc:
            if not _is_retryable(exc):
                log.error("api non-retryable | resource=%s | page=%d | %s | api_key=%s",
                          resource, page, _error_detail(exc), mask_secret(api_key))
                raise NonRetryableAPIError(
                    f"API rejected request ({_error_detail(exc)}): {resource} page {page}") from exc
            if attempt >= max_retries:
                log.error("api giving up | resource=%s | page=%d | retries=%d/%d | cause=%s",
                          resource, page, attempt, max_retries, _error_detail(exc))
                # "attempts" = số lần retry đã dùng (tổng số request = max_retries + 1).
                raise RuntimeError(
                    f"API failed after {max_retries} attempts: {resource} page {page}") from exc
            attempt += 1
            wait = backoff_seconds * (2 ** (attempt - 1))
            log.warning("api retry %d/%d in %.0fs | resource=%s | page=%d | cause=%s",
                        attempt, max_retries, wait, resource, page, _error_detail(exc))
            time.sleep(wait)


def fetch_all_pages(
    resource: str,
    updated_after: str | None = None,
    page_size: int = 100,
    timeout: float = DEFAULT_TIMEOUT,
    max_retries: int = DEFAULT_MAX_RETRIES,
    backoff_seconds: float = DEFAULT_BACKOFF_SECONDS,
    raw_pages: list[dict] | None = None,
) -> list[dict]:
    """Lấy mọi trang từ page=1 tới khi has_next=false.

    Truyền `raw_pages=[]` để nhận lại payload nguyên bản từng trang (phục vụ RAW capture).
    """
    rows: list[dict] = []
    page = 1
    while True:
        payload = fetch_page(resource, page, page_size, updated_after, timeout, max_retries, backoff_seconds)
        if raw_pages is not None:
            raw_pages.append(payload)
        page_rows = payload.get("data", [])
        rows.extend(page_rows)
        log.info("fetch page | resource=%s | page=%d | rows=%d | total_so_far=%d | has_next=%s",
                 resource, page, len(page_rows), len(rows), payload.get("has_next"))
        if not payload.get("has_next"):
            break
        page += 1

    expected = payload.get("total")
    if expected is not None and expected != len(rows):
        # Dữ liệu nguồn đổi giữa các trang (offset pagination) -> báo để không âm thầm thiếu/thừa.
        log.warning("fetch count mismatch | resource=%s | api_total=%s | fetched=%d", resource, expected, len(rows))
    log.info("fetch done | resource=%s | pages=%d | rows=%d | api_total=%s", resource, page, len(rows), expected)
    return rows
