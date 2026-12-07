# E-commerce Data Platform – Data Engineering Module 1

Repo bài lab dùng xuyên suốt 8 buổi của Module 1.

## Session 01 – Thiết kế Database & khởi động hệ thống

| Hạng mục | Vị trí |
|---|---|
| ERD (dbdiagram.io) | https://dbdiagram.io/d/ecommerce_oltp-6b158dd75338c0c4f39bd690 |
| ERD dạng code | [`database/ecommerce_oltp.dbml`](database/ecommerce_oltp.dbml) |
| DDL tạo schema `core` (7 bảng) | [`sql/student/01_create_oltp.sql`](sql/student/01_create_oltp.sql) |
| Hướng dẫn chạy SQL | [`sql/README.md`](sql/README.md) |
| Reflection | [`docs/reflection_01.md`](docs/reflection_01.md) |

### Minh chứng (`docs/evidence/`)

| File | Nội dung |
|---|---|
| `01-docker-ps.png` | Container `ecommerce-postgres` ở trạng thái Up (healthy) |
| `01-dbeaver.png` | DBeaver kết nối thành công database `ecommerce` |
| `01-verify-db.png` | Kết quả `SELECT version(), current_database();` |
| `01-erd.png` | Ảnh ERD export từ dbdiagram.io |
| `01-ddl-log.txt` | Log chạy DDL trên DB trống: 7 bảng, 6 FK, bản ghi sai bị chặn |
| `01-git-log.png` | `git log --oneline` thấy commit `session-01: initial schema design` |
| `01-bonus-test-log.txt` | Bonus: 4 lệnh insert sai bị CHECK/FK chặn (`violates ... constraint`) |

### Bonus (Phần 2)

- CHECK + DEFAULT bổ sung: mục `-- Session 01 Bonus` cuối file [`01_create_oltp.sql`](sql/student/01_create_oltp.sql).
- Script test dữ liệu vi phạm: [`sql/student/01_bonus_test.sql`](sql/student/01_bonus_test.sql).
- Comment quan hệ cha–con giữa các bảng: ngay trong `01_create_oltp.sql`.

## Khởi động nhanh

```powershell
Copy-Item .env.example .env
docker compose up -d postgres
```

Chi tiết xem [`sql/README.md`](sql/README.md).
