"""Unit test cho src/api_client.py: requests.get và time.sleep được giả lập, không cần mock API thật."""
import pytest
import requests

from src import api_client


class FakeResponse:
    def __init__(self, status=200, payload=None, bad_json=False):
        self.status_code = status
        self._payload = payload
        self._bad_json = bad_json
        self.text = "" if payload is None else str(payload)

    def json(self):
        if self._bad_json:
            raise ValueError("Expecting value: line 1 column 1")
        return self._payload

    def raise_for_status(self):
        if self.status_code >= 400:
            raise requests.HTTPError(f"{self.status_code} error", response=self)


def page_payload(page, page_size, total):
    start = (page - 1) * page_size
    data = [{"order_id": f"ORD{i:06d}"} for i in range(start + 1, min(start + page_size, total) + 1)]
    return {"page": page, "page_size": page_size, "total": total, "has_next": start + page_size < total, "data": data}


@pytest.fixture
def sleeps(monkeypatch):
    calls = []
    monkeypatch.setattr(api_client.time, "sleep", lambda s: calls.append(s))
    return calls


@pytest.fixture(autouse=True)
def api_settings(monkeypatch):
    monkeypatch.setattr(api_client, "SETTINGS", type("S", (), {"api_url": "http://api.test", "api_key": "secret-key"})())


def test_pagination_collects_all_pages_and_stops_on_has_next_false(monkeypatch, sleeps):
    seen = []

    def fake_get(url, params, headers, timeout):
        seen.append((url, dict(params), headers["X-API-Key"], timeout))
        return FakeResponse(payload=page_payload(params["page"], params["page_size"], 600))

    monkeypatch.setattr(api_client.requests, "get", fake_get)
    raw = []
    rows = api_client.fetch_all_pages("orders", raw_pages=raw)

    assert len(rows) == 600 and len({r["order_id"] for r in rows}) == 600
    assert [p["page"] for _, p, _, _ in seen] == [1, 2, 3, 4, 5, 6]
    assert len(raw) == 6 and raw[-1]["has_next"] is False
    assert all(url == "http://api.test/orders" and key == "secret-key" and t == 10 for url, _, key, t in seen)
    assert sleeps == []


def test_updated_after_is_passed_as_query_param(monkeypatch):
    captured = {}

    def fake_get(url, params, headers, timeout):
        captured.update(params)
        return FakeResponse(payload={"page": 1, "page_size": 100, "total": 0, "has_next": False, "data": []})

    monkeypatch.setattr(api_client.requests, "get", fake_get)
    assert api_client.fetch_all_pages("orders", updated_after="2026-07-01T12:00:00Z") == []
    assert captured["updated_after"] == "2026-07-01T12:00:00Z"


def test_retry_then_success(monkeypatch, sleeps):
    responses = [requests.ConnectionError("refused"), FakeResponse(status=503, payload={"detail": "down"}),
                 FakeResponse(payload=page_payload(1, 100, 5))]

    def fake_get(*args, **kwargs):
        r = responses.pop(0)
        if isinstance(r, Exception):
            raise r
        return r

    monkeypatch.setattr(api_client.requests, "get", fake_get)
    assert len(api_client.fetch_all_pages("orders")) == 5
    assert sleeps == [1, 2]


def test_exhausted_retries_raise_runtime_error_with_cause(monkeypatch, sleeps):
    calls = []

    def fake_get(*args, **kwargs):
        calls.append(1)
        raise requests.ConnectionError("connection refused")

    monkeypatch.setattr(api_client.requests, "get", fake_get)
    with pytest.raises(RuntimeError, match=r"API failed after 3 attempts: orders page 1") as ei:
        api_client.fetch_all_pages("orders")
    assert isinstance(ei.value.__cause__, requests.ConnectionError)
    assert sleeps == [1, 2, 4]          # backoff 1s, 2s, 4s
    assert len(calls) == 4              # 1 lần đầu + 3 retry


def test_bad_json_is_retried(monkeypatch, sleeps):
    responses = [FakeResponse(bad_json=True), FakeResponse(payload=page_payload(1, 100, 3))]
    monkeypatch.setattr(api_client.requests, "get", lambda *a, **k: responses.pop(0))
    assert len(api_client.fetch_all_pages("orders")) == 3
    assert sleeps == [1]


@pytest.mark.parametrize("status,detail", [(401, "Invalid API key"), (400, "updated_after must be ISO 8601")])
def test_client_errors_are_not_retried(monkeypatch, sleeps, status, detail):
    calls = []

    def fake_get(*args, **kwargs):
        calls.append(1)
        return FakeResponse(status=status, payload={"detail": detail})

    monkeypatch.setattr(api_client.requests, "get", fake_get)
    with pytest.raises(api_client.NonRetryableAPIError, match=detail) as ei:
        api_client.fetch_all_pages("orders")
    assert isinstance(ei.value.__cause__, requests.HTTPError)
    assert len(calls) == 1 and sleeps == []


def test_api_key_never_logged(monkeypatch, sleeps, caplog):
    monkeypatch.setattr(api_client.requests, "get",
                        lambda *a, **k: FakeResponse(status=401, payload={"detail": "Invalid API key"}))
    api_client.log.propagate = True  # cho caplog bắt được log
    try:
        with caplog.at_level("INFO", logger="pipeline"), pytest.raises(RuntimeError):
            api_client.fetch_all_pages("orders")
    finally:
        api_client.log.propagate = False
    assert "secret-key" not in caplog.text
    assert "******" in caplog.text
