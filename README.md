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

## Session 02 – SQL Fundamentals & Business Analytics

Hướng dẫn từng bước: [`docs/lab02_guide.md`](docs/lab02_guide.md).

| Task (đề MD01-B2) | SQL | Minh chứng |
|---|---|---|
| Nạp seed + đếm dòng | `scripts/bootstrap.sh`, [`02a_load_check.sql`](sql/student/02a_load_check.sql) | `docs/evidence/02-1-bootstrap-log.txt`, `02-1-load-check.txt` |
| 1.1 Basic Q1–Q5 | [`02_exercises_basic.sql`](sql/student/02_exercises_basic.sql) `[1.1]` | `docs/evidence/02-basic-results.txt`, ảnh DBeaver `02-q1.png` … `02-q5.png` |
| 1.2 Aggregate Q6–Q10 | `[1.2]` + [`02_export_query_results.sql`](sql/student/02_export_query_results.sql) | [`docs/query_results.csv`](docs/query_results.csv), `docs/evidence/02-agg-results.txt`, ảnh DBeaver `02-q6.png` … `02-q10.png` |
| 1.3 JOIN Q11–Q15 | `[1.3]` | `docs/evidence/02-join-q5.txt` (DIFF vì discount / MATCH sau khi trừ discount), `02-join-results.txt`, ảnh DBeaver `02-q11.png` … `02-q15.png` (+ `02-q15-summary.png`) |
| 1.4 Business | [`02_business_answers.sql`](sql/student/02_business_answers.sql) | [`docs/answers_02.md`](docs/answers_02.md), `docs/evidence/02-business-results.txt`, ảnh DBeaver `02-business-b1.png` … `02-business-b5.png` (+ `b1-check`, `b2-check`) |
| 10 TODO (template lab) | `[TODO]` | `docs/evidence/02-todo-results.txt` |
| Đối soát | [`02d_reconciliation.sql`](sql/student/02d_reconciliation.sql), [`02e_kpi_export.sql`](sql/student/02e_kpi_export.sql), [`kpi_from_csv.py`](scripts/kpi_from_csv.py) | `docs/evidence/02-5-reconciliation.txt`, `02-5-kpi-compare.txt` |
| Bonus 2.1 / 2.2 | [`03_exercises_advanced.sql`](sql/student/03_exercises_advanced.sql) | `docs/evidence/02-bonus.txt`, [`docs/explain_output/02-explain.md`](docs/explain_output/02-explain.md), ảnh DBeaver `02-bonus-2-1-1.png` … `02-bonus-2-1-3-summary.png`, `02-bonus-2-2-before.png` / `02-bonus-2-2-after.png` |

Schema `core` được căn lại theo tên cột của seed data (chi tiết ở mục 1a của hướng dẫn).

## Khởi động nhanh

```powershell
Copy-Item .env.example .env
docker compose up -d postgres
```

Chi tiết xem [`sql/README.md`](sql/README.md).
