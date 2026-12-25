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

## Session 03 – SQL nâng cao: Customer Analytics & Cohort

Toàn bộ query nằm trong [`sql/student/03_cte_window_cohort.sql`](sql/student/03_cte_window_cohort.sql), chia phần `-- [1.1]` … `-- [2.2]`.

| Task (đề MD01-B3) | Comment trong file SQL | Minh chứng |
|---|---|---|
| 1.1 CTE | `-- CTE1` … `-- CTE5` (CTE3 = nested CTEs) | `docs/evidence/03-cte-results.txt`, ảnh DBeaver `03-cte1.png` … `03-cte5.png` |
| 1.2 Window | `-- W1` … `-- W5` (W2a/W2b: RANK vs DENSE_RANK) | `docs/evidence/03-window-results.txt`, ảnh DBeaver `03-w1.png`, `03-w2a.png`, `03-w2b.png`, `03-w3.png` … `03-w5.png` |
| 1.3 RFM | `-- RFM` | [`docs/customer_rfm.csv`](docs/customer_rfm.csv) (973 khách), ảnh DBeaver `03-rfm.png` |
| 1.4 Cohort | `-- Cohort` | [`docs/cohort_retention.csv`](docs/cohort_retention.csv), `docs/evidence/03-cohort-results.txt`, ảnh DBeaver `03-cohort-dbeaver.png`, heatmap Excel `docs/evidence/03-cohort.png` (file gốc [`docs/cohort_retention_heatmap.xlsx`](docs/cohort_retention_heatmap.xlsx), conditional formatting color scale), [`docs/reflection_03.md`](docs/reflection_03.md) |
| Bonus 2.1 | `-- Bonus RFM` (NTILE 1-5, `rfm_segment`, LTV) | `docs/evidence/03-rfm-segments.csv`, ảnh DBeaver `03-bonus-rfm.png` |
| Bonus 2.2 | `-- Bonus timeseries` (MoM, MA 7/30 ngày) | `docs/evidence/03-timeseries.txt` (kèm nhận xét), ảnh DBeaver `03-bonus-ts-monthly.png`, `03-bonus-ts-daily.png` |

Ảnh DBeaver chụp ngày 14/12/2026, nên `recency_days` trong ảnh và trong 2 file CSV RFM tính đến ngày đó
(Recency dùng `CURRENT_DATE`, chạy lại ngày khác sẽ tăng tương ứng).

Quy ước: tiền và "khách mua" chỉ tính đơn `completed`; giờ Việt Nam. Ngưỡng Low/Medium/High (500/2000) của
CTE2 hiểu theo USD, quy đổi 1 USD ≈ 25.000 VND (12,5tr / 50tr), vì dữ liệu tính bằng VND.

Chạy lại minh chứng (Git Bash, thư mục gốc repo):

```bash
S=sql/student/03_cte_window_cohort.sql; E=docs/evidence
scripts/run_sql.sh -s 1.1 -n 10 $S $E/03-cte-results.txt
scripts/run_sql.sh -s 1.2 -n 5  $S $E/03-window-results.txt
scripts/run_sql.sh -s 1.4       $S $E/03-cohort-results.txt
scripts/run_sql.sh -s 1.3       $S docs/customer_rfm.csv --csv -q
scripts/run_sql.sh -s 1.4       $S /tmp/c.csv --csv -q && cut -d, -f1,3- /tmp/c.csv > docs/cohort_retention.csv
scripts/run_sql.sh -s 2.1       $S /tmp/s.csv --csv -q && head -21 /tmp/s.csv > $E/03-rfm-segments.csv
scripts/run_sql.sh -s 2.2 -n 35 $S $E/03-timeseries.txt   # rồi thêm lại phần NHẬN XÉT cuối file
python scripts/cohort_heatmap.py   # bản vẽ bằng matplotlib (dự phòng) -> docs/evidence/03-cohort-python.png
```

## Session 04 – Thiết kế & xây dựng Sales Data Mart

Star schema trong schema `mart`: 1 fact (`fact_sales`, **GRAIN: one row per order_item**) + 5 dim
(`dim_date`, `dim_customer`, `dim_product`, `dim_payment_method`, `dim_order_status`), load từ OLTP `core`.
Sơ đồ dạng code: [`database/sales_mart.dbml`](database/sales_mart.dbml).

| Task (đề MD01-B4) | SQL | Minh chứng |
|---|---|---|
| 1.1 Design (grain + DDL + comment) | [`04_data_mart.sql`](sql/student/04_data_mart.sql) đầu file `-- GRAIN:` + phần `-- [DDL]` | `docs/evidence/04-star-schema.png` |
| 1.2 Implementation | phần `-- [DDL]` | `docs/evidence/04-ddl-log.txt` (6 `CREATE TABLE`, 0 `ERROR`), `04-describe.png` (`\d dim_date`, `\d fact_sales`) |
| 1.3 Loading | phần `-- [LOAD]` (LOAD 1…5) + `-- [VERIFY]` | `docs/evidence/04-rowcounts.txt`: fact_sales = 12.717 = order_items, revenue OLTP = Mart = 61.706.432.000, diff = 0 |
| 1.4 KPI từ mart | [`04_kpi_from_mart.sql`](sql/student/04_kpi_from_mart.sql) `-- [KPI1]` … `-- [KPI5]` | [`docs/answers_04.md`](docs/answers_04.md), `docs/evidence/04-kpi-results.txt` |
| Bonus 2.1 SCD Type 2 `dim_product` | [`04_bonus_scd.sql`](sql/student/04_bonus_scd.sql) | `docs/evidence/04-scd.txt` (PRD000297 đổi giá → 2 phiên bản) |
| Bonus 2.2 Performance | [`04_perf.sql`](sql/student/04_perf.sql), [`scripts/perf_04.sh`](scripts/perf_04.sh) | [`docs/mart_performance/04-perf.md`](docs/mart_performance/04-perf.md) (mart nhanh hơn 1,5–2 lần), `04-explain-raw.txt` |

Chạy lại (Git Bash, thư mục gốc repo, theo thứ tự):

```bash
S=sql/student/04_data_mart.sql; E=docs/evidence
scripts/run_sql.sh -s DDL    $S $E/04-ddl-log.txt --echo-errors   # rồi thêm lại phần đầu/cuối của log
scripts/run_sql.sh -s LOAD   $S /tmp/04-load.txt --echo-errors    # full refresh: TRUNCATE + nạp lại
scripts/run_sql.sh -s VERIFY $S /tmp/04-verify.txt                # bảng row counts + đối soát
scripts/run_sql.sh sql/student/04_kpi_from_mart.sql $E/04-kpi-results.txt
scripts/run_sql.sh sql/student/04_bonus_scd.sql     $E/04-scd.txt  # chạy SAU LOAD (LOAD xoá lịch sử SCD)
scripts/perf_04.sh 7                                               # in bảng ms, ghi docs/mart_performance/04-explain-raw.txt
```

Ảnh `04-describe.png` chụp từ DBeaver (Properties › Columns / Constraints / Foreign Keys của `dim_date` và
`fact_sales`, tương đương `\d`). Ảnh `04-star-schema.png` được render từ HTML bằng Edge headless; bản dạng code
ở `database/sales_mart.dbml`.

## Session 05 – Python cơ bản cho Data Pipeline (RAW → STAGING)

Dữ liệu batch `data/incremental/day_2026-07-01/` và `requirements.txt` lấy từ `lab_05.zip`; các stub Buổi 6–8 (`api_client`, `database`, `load_postgres`, `pipeline`, `quality_report`, `refresh_mart`, `validators/`) được chép từ `starter/src/` vào `src/` và để nguyên cho các buổi sau.

Kết quả trên batch: customers 100, products 50, orders 600, order_items 1533, payments 536 dòng; 0 missing, 0 duplicate; staging giữ nguyên số dòng, toàn bộ enum sau chuẩn hóa nằm trong tập CHECK của Postgres; md5 5 file RAW không đổi.

| Task (đề MD01-B5) | Code | Minh chứng (`docs/evidence/`) |
|---|---|---|
| 1.1 Env & Config | [`src/config.py`](src/config.py), [`.env.example`](.env.example), [`requirements.txt`](requirements.txt) | `05-env-setup.txt`, `05-config.txt` |
| 1.2 Extract CSV/JSON | `read_dataset()` trong [`src/extract_files.py`](src/extract_files.py) | `05-extract.txt` |
| 1.3 Profiling | `profile()` trong `src/extract_files.py` | `05-profiling.txt` |
| 1.4 Normalize | `normalize()` trong [`src/transform.py`](src/transform.py) | `05-normalize.txt` |
| 1.5 Logging | `get_logger()` trong [`src/logger.py`](src/logger.py) | `05-logging.txt` (bản chép `logs/pipeline.log`; thư mục `logs/` bị gitignore) |
| Bonus 2.1 Runner | [`scripts/run_file_pipeline.py`](scripts/run_file_pipeline.py) | `05-staging-runner.txt` |
| Bonus 2.2 Pytest | [`tests/test_extract.py`](tests/test_extract.py), [`tests/test_transform.py`](tests/test_transform.py) (14 test) | `05-pytest.txt` |

Một số lựa chọn khác/chi tiết hơn so với đề:

- CSV đọc với `dtype=str` để RAW giữ nguyên giá trị gốc (vd. `phone` không mất số 0 đầu); ép kiểu để `normalize()` lo.
- `to_datetime(..., format="mixed")` để mỗi giá trị được parse riêng, không bị coerce âm thầm thành NaT khi các dòng khác định dạng với dòng đầu.
- Log ghi vào `<repo>/logs/pipeline.log` (neo theo `SETTINGS.root`) thay vì `Path("logs")` tương đối với thư mục đang đứng.
- Runner lưu thêm profile JSON vào `metadata/` và so md5 file input trước/sau để chứng minh RAW không đổi.

Chạy lại (Git Bash, thư mục gốc repo):

```bash
py -3.11 -m venv .venv && source .venv/Scripts/activate
pip install -r requirements.txt
python scripts/run_file_pipeline.py                 # mặc định --input-dir data/incremental/day_2026-07-01
pytest tests/test_extract.py tests/test_transform.py -v
python scripts/make_evidence_05.py                  # sinh 05-extract/profiling/normalize/staging-runner/logging
```

## Session 06 – Data Ingestion từ REST API (pagination, retry, RAW, upsert)

Mock API (`mock_api/`), `labs/session_06.md` và `HUONG_DAN_GIAO_LAB.md` lấy từ `lab_06.zip`. Đề chi tiết: MD01-B6.

Luồng: `fetch_all_pages()` → `data/raw/<run_id>/<resource>.json` → `normalize()` (đọc lại từ file RAW) → `upsert_dataframe()` vào `core.*` → ghi watermark `metadata/pipeline_state.json`.

| Bài (đề MD01-B6) | Code / tài liệu | Minh chứng (`docs/evidence/`) |
|---|---|---|
| 1. API exploration | [`docs/api_docs.md`](docs/api_docs.md) | `06-explore-log.txt` |
| 2. HTTP client: timeout, retry, backoff | `fetch_page()` trong [`src/api_client.py`](src/api_client.py) | `06-retry-log.txt` |
| 3. Pagination + RAW | `fetch_all_pages()`, `save_raw()` / `ingest_api()` trong [`src/pipeline.py`](src/pipeline.py) | `06-fetch-log.txt`, [`data/raw/20261222T153929080612Z/orders.json`](data/raw/20261222T153929080612Z/orders.json) |
| 4. UPSERT | `upsert_dataframe()` trong [`src/load_postgres.py`](src/load_postgres.py) | `06-upsert-log.txt` (kèm demo rollback) |
| 5. Idempotency | [`docs/idempotency_test.md`](docs/idempotency_test.md) | `06-idempotency.txt` |
| Lab bước 7: watermark | `read_state()` / `write_state()` trong `src/pipeline.py`, [`metadata/pipeline_state.json`](metadata/pipeline_state.json) | `--incremental` trả 0 dòng sau khi đã nạp |
| Unit test | [`tests/test_api_client.py`](tests/test_api_client.py), [`tests/test_load_postgres.py`](tests/test_load_postgres.py) (14 test, không cần API/DB) | `06-pytest.txt` |

Kết quả Run 1 trên DB đã có seed:

| Bảng | Đọc từ API | Thêm mới | Cập nhật | Số dòng trong `core` |
|---|---:|---:|---:|---:|
| customers | 100 | 50 | 50 | 1050 |
| products | 50 | 20 | 30 | 520 |
| orders | 600 (6 trang) | 600 | 0 | 5600 |
| order_items | 1533 (16 trang) | 1533 | 0 | 14250 |
| payments | 536 (6 trang) | 536 | 0 | 5053 |

Run 2 với cùng payload: thêm mới 0, cập nhật toàn bộ, số dòng giữ nguyên.

Một số lựa chọn khác hoặc chi tiết hơn so với đề:

- **4xx không retry.** 400/401/422 gọi lại vẫn sai, nên ném `NonRetryableAPIError` (lớp con của `RuntimeError`) ngay. Chỉ retry khi mất kết nối, timeout, 5xx, 429 hoặc JSON hỏng.
- **Đếm `max_retries`.** `max_retries=3` là 3 lần *thử lại* sau lần gọi đầu, tức tối đa 4 request, chờ 1s, 2s, 4s. Như vậy log khớp mẫu của đề, và thông báo `API failed after 3 attempts` đếm theo số lần retry.
- **Nội dung file RAW.** File lưu body nguyên bản của *từng trang* (`pages: [...]`) kèm `run_id`, `fetched_at` và `request` (không có key). Ghi bằng mode `"x"`, nên một run_id không thể ghi đè RAW cũ.
- **Cột của upsert.** Upsert chỉ ghi các cột có thật trong bảng và bỏ cột `GENERATED` (`order_items.line_amount`). PK trùng trong cùng batch giữ bản cuối. `ingested_at` lấy theo thời điểm run.
- **Kiểm tra số dòng.** Client so `total` của API với số dòng đã lấy và cảnh báo nếu lệch. Đây là rủi ro của offset pagination khi nguồn đổi giữa các trang.

Chạy lại (Git Bash, thư mục gốc repo):

```bash
docker compose up -d --build postgres mock-api
python scripts/run_api_pipeline.py                    # 5 resource, full load
python scripts/run_api_pipeline.py --incremental      # theo watermark updated_at
python scripts/run_api_pipeline.py --resources orders --no-load   # chỉ fetch + RAW
pytest tests/test_api_client.py tests/test_load_postgres.py -v
python scripts/make_evidence_06.py    # sinh 06-*.txt; dừng/bật mock-api để demo retry; nạp DB 2 lần
```

`data/raw/` vẫn bị gitignore, trừ thư mục RAW của Run 1 (`data/raw/20261222T153929080612Z/`) được commit làm minh chứng.

## Session 07 – Data Cleaning & Data Quality (validate, quarantine, DQ report)

Đề và dữ liệu lỗi (`data/dirty/day_2026-07-02/`) lấy từ `lab_07.zip`: [`labs/session_07.md`](labs/session_07.md). Kết quả và các quyết định: [`docs/dq_findings.md`](docs/dq_findings.md).

Luồng: file → `normalize()` → schema → business rules + integrity → `data/staging/<run_id>/` (valid) và `data/reject/<run_id>/` (kèm `error_code`) → `reports/dq_report_<run_id>.csv`.

Kết quả: 480 dòng vào = 458 valid + 22 rejected.

| Bước (đề Lab 7) | Code | Minh chứng |
|---|---|---|
| 1. Blind profiling | [`scripts/profile_dirty_batch.py`](scripts/profile_dirty_batch.py) | `docs/evidence/07-profiling.txt` |
| 2. Schema validation | [`schema_validator.py`](src/validators/schema_validator.py) | `docs/evidence/07-pytest.txt` |
| 3, 5. Business rules, duplicate PK | [`business_validator.py`](src/validators/business_validator.py) | `docs/evidence/07-dq-run.txt` |
| 4. Cross-table integrity | [`integrity_validator.py`](src/validators/integrity_validator.py) | `docs/evidence/07-dq-run.txt` |
| 6. Valid/reject split | [`src/quarantine.py`](src/quarantine.py), [`scripts/run_dq_pipeline.py`](scripts/run_dq_pipeline.py) | [`data/reject/20261225T151359621187Z/`](data/reject/20261225T151359621187Z/) |
| 7. DQ report | [`src/quality_report.py`](src/quality_report.py) | [`reports/dq_report_20261225T151359621187Z.csv`](reports/dq_report_20261225T151359621187Z.csv) |
| 8. Pytest | [`tests/test_validators_public.py`](tests/test_validators_public.py) (đề), [`tests/test_quarantine.py`](tests/test_quarantine.py) | `docs/evidence/07-pytest.txt` |

Chạy lại (Git Bash, thư mục gốc repo; DB phải có seed và clean batch `day_2026-07-01`):

```bash
docker compose up -d postgres
python scripts/profile_dirty_batch.py
python scripts/run_dq_pipeline.py --check-load   # --check-load: nạp thử valid vào CORE rồi rollback
pytest -q tests/test_validators_public.py tests/test_quarantine.py
```

## Khởi động nhanh

```powershell
Copy-Item .env.example .env
docker compose up -d postgres
```

Chi tiết xem [`sql/README.md`](sql/README.md).
