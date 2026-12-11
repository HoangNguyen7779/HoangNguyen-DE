# SQL scripts – hướng dẫn chạy

Chạy theo thứ tự: **khởi động DB → chạy `01_create_oltp.sql` → kiểm chứng**.
Các lệnh chạy từ thư mục gốc repo, trong PowerShell.

## 1. Khởi động PostgreSQL

```powershell
Copy-Item .env.example .env          # lần đầu
docker compose up -d postgres
docker compose ps                    # chờ STATUS = Up (healthy)
```

Database `ecommerce` được tạo tự động (user `de_user` / `de_password`, port `5432`).

## 2. Chạy script tạo schema

```powershell
docker cp sql\student\01_create_oltp.sql ecommerce-postgres:/tmp/01_create_oltp.sql
docker exec ecommerce-postgres psql -U de_user -d ecommerce -f /tmp/01_create_oltp.sql
```

Hoặc mở file trong DBeaver và bấm **Alt+X** (Execute script).

Script tạo schema `core` với 7 bảng, theo thứ tự cha trước con sau:
`categories → customers → order_status → products → orders → order_items → payments`.
Script dùng `IF NOT EXISTS` / `ON CONFLICT DO NOTHING` nên chạy lại nhiều lần không lỗi.

## 3. Kiểm chứng

Cuối script có sẵn các câu kiểm chứng. Kết quả đúng:

| Kiểm tra | Kỳ vọng |
|---|---|
| `table_count` | `7` |
| Danh sách FK | 7 dòng (bảng con → bảng cha, gồm `categories → categories`) |
| Insert product trỏ tới category không tồn tại | `NOTICE: OK - bi chan: ... violates foreign key constraint` |

Log lần chạy trên DB trống: [`docs/evidence/01-ddl-log.txt`](../docs/evidence/01-ddl-log.txt).

## 4. (Bonus) Test dữ liệu vi phạm

```powershell
docker cp sql\student\01_bonus_test.sql ecommerce-postgres:/tmp/01_bonus_test.sql
docker exec ecommerce-postgres psql -U de_user -d ecommerce -f /tmp/01_bonus_test.sql
```

Kỳ vọng 4 dòng `ERROR: ... violates ... constraint` (amount âm, order_date tương lai,
category là cha của chính nó, status không tồn tại). Script tự xóa dữ liệu thử ở cuối.
Từ Session 02 nên chạy bằng `scripts/run_sql.sh ... -a -v ON_ERROR_STOP=0` (xem `docs/lab02_guide.md`).
Log: [`docs/evidence/01-bonus-test-log.txt`](../docs/evidence/01-bonus-test-log.txt).

## Chạy lại từ đầu (xóa sạch schema)

```powershell
docker exec ecommerce-postgres psql -U de_user -d ecommerce -c "DROP SCHEMA IF EXISTS core CASCADE;"
```

⚠️ Lệnh này xóa toàn bộ bảng và dữ liệu trong schema `core`.
