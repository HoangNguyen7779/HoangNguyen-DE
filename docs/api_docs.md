# E-commerce Training Mock API – tài liệu kỹ thuật

Nguồn: `mock_api/app.py` (FastAPI 1.0), chạy bằng `docker compose up -d mock-api`.
Mọi con số bên dưới đã gọi thử thật, log ở [`evidence/06-explore-log.txt`](evidence/06-explore-log.txt).

## Base URL & cấu hình

| Mục | Giá trị |
|---|---|
| Base URL | `http://localhost:8000` (env `MOCK_API_URL`) |
| Auth | header `X-API-Key: ******`. Giá trị lấy từ env `MOCK_API_KEY`; giá trị training nằm trong `.env.example` và `docker-compose.yml` (`API_KEY` của container) |
| Định dạng | JSON, UTF-8, chỉ có `GET` |
| Swagger | `http://localhost:8000/docs` (FastAPI tự sinh) |

Secret chỉ đọc từ `.env` qua `SETTINGS.api_key` (`src/config.py`). Không ghi key vào code, log hay tài liệu: `repr(SETTINGS)` và log của client đều hiện `******`.

## Endpoints

| Method | Path | Auth | Bảng core | Khóa chính | Số bản ghi (01/07/2026) |
|---|---|---|---|---|---|
| GET | `/health` | không | – | – | – |
| GET | `/customers` | có | `core.customers` | `customer_id` | 100 |
| GET | `/products` | có | `core.products` | `product_id` | 50 |
| GET | `/orders` | có | `core.orders` | `order_id` | 600 |
| GET | `/order-items` | có | `core.order_items` | `order_item_id` | 1533 |
| GET | `/payments` | có | `core.payments` | `payment_id` | 536 |

Path `/order-items` có dấu gạch ngang, còn tên bảng là `order_items` (gạch dưới). Pipeline ánh xạ qua `API_RESOURCES` trong `src/pipeline.py`.
Thứ tự nạp theo FK: customers → products → orders → order-items → payments.

## Query parameters (5 endpoint dữ liệu)

| Tham số | Kiểu | Mặc định | Ràng buộc | Ý nghĩa |
|---|---|---|---|---|
| `page` | int | 1 | ≥ 1 | Trang (offset = `(page-1)*page_size`) |
| `page_size` | int | 100 | 1–500 | Số dòng mỗi trang |
| `updated_after` | string | – | ISO 8601, có thể kèm offset (`Z`, `+07:00`) | Chỉ trả dòng có `updated_at > updated_after` (nếu thiếu `updated_at` thì so `created_at`). Lọc trước khi phân trang, nên `total` là số dòng sau lọc |

Ví dụ: `GET /orders?page=1&page_size=10&updated_after=2026-07-01T12:00:00Z` trả `total=234`. Cùng thời điểm viết dạng `2026-07-01T19:00:00+07:00` cũng ra 234.

## Cấu trúc response

`GET /health` → `{"status": "ok"}`

Các endpoint dữ liệu:

```json
{
  "page": 1,
  "page_size": 10,
  "total": 600,
  "has_next": true,
  "data": [
    {
      "order_id": "ORD005001", "customer_id": "CUS000834",
      "order_date": "2026-07-01T18:57:00+07:00", "status": "completed",
      "shipping_city": "Bac Ninh", "channel": "mobile_app", "order_total": "19156500.00",
      "source_system": "ecommerce_api",
      "created_at": "2026-07-01T18:57:00+07:00", "updated_at": "2026-07-01T20:41:00+07:00"
    }
  ]
}
```

- `has_next = (page * page_size) < total`. Client dừng khi `has_next` là `false`. Gọi quá trang cuối vẫn trả `200` với `data: []`.
- Tiền tệ (`order_total`, `unit_price`, `cost_price`, `discount_amount`, `amount`) trả dạng **chuỗi** 2 chữ số thập phân. `quantity` là số nguyên. Thời gian là ISO 8601 có offset `+07:00`. Pipeline ép kiểu ở `normalize()` và lưu `TIMESTAMPTZ` (UTC).
- Cột từng resource:

| Resource | Cột |
|---|---|
| customers | customer_id, full_name, email, phone, city, customer_segment, status, source_system, created_at, updated_at |
| products | product_id, category_id, product_name, unit_price, cost_price, status, source_system, created_at, updated_at |
| orders | order_id, customer_id, order_date, status, shipping_city, channel, order_total, source_system, created_at, updated_at |
| order-items | order_item_id, order_id, product_id, quantity, unit_price, discount_amount, source_system, created_at, updated_at |
| payments | payment_id, order_id, payment_date, payment_method, payment_status, amount, source_system, created_at, updated_at |

`order_items.line_amount` không có trong API vì là cột `GENERATED` ở Postgres. Còn `ingested_at` do pipeline gán theo run.

## Mã lỗi

| HTTP | Khi nào | Body | Client xử lý |
|---|---|---|---|
| 200 | Thành công | xem trên | – |
| 400 | `updated_after` không phải ISO 8601 (vd. `01/07/2026`) | `{"detail": "updated_after must be ISO 8601"}` | không retry → `NonRetryableAPIError` |
| 401 | Sai key hoặc thiếu header `X-API-Key` | `{"detail": "Invalid API key"}` | không retry → `NonRetryableAPIError` |
| 422 | `page < 1` hoặc `page_size` ngoài 1–500 (validation của FastAPI) | `{"detail": [{"type": "less_than_equal", "loc": ["query","page_size"], ...}]}` | không retry |
| 5xx / 429 / mất kết nối / timeout / JSON hỏng | Lỗi tạm thời | – | retry tối đa 3 lần, chờ 1s, 2s, 4s, sau đó `RuntimeError` |

## Ví dụ gọi

```bash
curl -s http://localhost:8000/health
curl -s -H "X-API-Key: $MOCK_API_KEY" "http://localhost:8000/orders?page=1&page_size=10"
curl -s -H "X-API-Key: $MOCK_API_KEY" "http://localhost:8000/orders?updated_after=2026-07-01T12:00:00Z"
```

```python
from src.api_client import fetch_all_pages
rows = fetch_all_pages("orders", page_size=100)   # 6 trang, 600 dòng
```

## Lưu ý khi ingest

- Phân trang theo offset: nếu nguồn thay đổi giữa các lần gọi trang thì có thể sót hoặc lặp dòng. Client so `total` với số dòng đã lấy và log cảnh báo nếu lệch. Upsert theo PK nên dòng lặp không tạo bản ghi trùng.
- Watermark: `metadata/pipeline_state.json` lưu `max(updated_at)` từng resource sau run thành công. `--incremental` truyền giá trị đó vào `updated_after`. Phép so sánh là `>` chặt, nên dòng có `updated_at` đúng bằng watermark sẽ không lấy lại.
