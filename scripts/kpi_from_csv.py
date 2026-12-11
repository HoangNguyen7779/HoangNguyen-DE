"""Lab 02 - Bước 5: tính lại KPI trực tiếp từ data/seed/*.csv (không qua DB).

Dùng để đối soát: mọi con số DB đưa ra phải bằng con số tính thẳng từ seed.

Chạy từ thư mục gốc repo:
    python scripts/kpi_from_csv.py                       # in KPI từ CSV dạng key,value
    python scripts/kpi_from_csv.py --compare A --compare B --out REPORT.txt
        # A, B: file kết quả từ DB, dạng key,value (02e_kpi_export.sql)
        #       hoặc docs/query_results.csv; ghi báo cáo OK/SAI từng con số
"""
import argparse
import csv
import sys
from collections import Counter, defaultdict
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

SEED = Path(__file__).resolve().parent.parent / "data" / "seed"
CENT = Decimal("0.01")


def load(name):
    with open(SEED / f"{name}.csv", encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def money(x):
    return str(Decimal(x).quantize(CENT, rounding=ROUND_HALF_UP))


tables = {n: load(n) for n in
          ["categories", "customers", "products", "orders", "order_items", "payments"]}
orders, items, payments = tables["orders"], tables["order_items"], tables["payments"]

kpi = {}
for name, rows in tables.items():
    kpi[f"rows.{name}"] = str(len(rows))

kpi["customers.active"] = str(sum(c["status"] == "active" for c in tables["customers"]))

# Revenue = SUM(order_total) của đơn completed.
# order_date trong CSV đã ở +07:00 nên 7 ký tự đầu là tháng theo giờ Việt Nam.
completed = [o for o in orders if o["status"] == "completed"]
revenue = sum(Decimal(o["order_total"]) for o in completed)
kpi["orders.completed"] = str(len(completed))
kpi["revenue.total"] = money(revenue)
kpi["revenue.aov"] = money(revenue / len(completed))

by_month, by_channel = defaultdict(Decimal), defaultdict(Decimal)
for o in completed:
    by_month[o["order_date"][:7]] += Decimal(o["order_total"])
    by_channel[o["channel"]] += Decimal(o["order_total"])
for k, v in by_month.items():
    kpi[f"revenue.month.{k}"] = money(v)
for k, v in by_channel.items():
    kpi[f"revenue.channel.{k}"] = money(v)

status = Counter(p["payment_status"] for p in payments)
kpi["payments.success_rate_pct"] = money(Decimal(100) * status["success"] / len(payments))

cat_name = {c["category_id"]: c["category_name"] for c in tables["categories"]}
prod_cat = {p["product_id"]: cat_name[p["category_id"]] for p in tables["products"]}
completed_ids = {o["order_id"] for o in completed}
month_orders = Counter(o["order_date"][:7] for o in completed)
cat_rev, cat_orders = defaultdict(Decimal), defaultdict(set)
for i in items:
    if i["order_id"] in completed_ids:
        cat = prod_cat[i["product_id"]]
        cat_rev[cat] += (Decimal(i["quantity"]) * Decimal(i["unit_price"])
                         - Decimal(i["discount_amount"]))
        cat_orders[cat].add(i["order_id"])
for k, v in month_orders.items():
    kpi[f"orders.completed.month.{k}"] = str(v)
for k, v in cat_rev.items():
    kpi[f"revenue.category.{k}"] = money(v)
    kpi[f"orders.completed.category.{k}"] = str(len(cat_orders[k]))

item_net = sum(Decimal(i["quantity"]) * Decimal(i["unit_price"]) - Decimal(i["discount_amount"])
               for i in items)
kpi["reconcile.sum_order_total"] = money(sum(Decimal(o["order_total"]) for o in orders))
kpi["reconcile.sum_item_net"] = money(item_net)

sys.stdout.reconfigure(encoding="utf-8", newline="\n")  # Windows mặc định CRLF/cp1252

ap = argparse.ArgumentParser()
ap.add_argument("--compare", action="append", default=[],
                help="file kết quả từ DB: key,value (02e_kpi_export.sql) hoặc "
                     "docs/query_results.csv; dùng được nhiều lần")
ap.add_argument("--out", help="ghi báo cáo so sánh ra file")
args = ap.parse_args()

if not args.compare:
    for key in sorted(kpi):
        print(f"{key},{kpi[key]}")
    sys.exit(0)


def load_db(path):
    """Đọc file kết quả từ DB thành dict key -> value (cùng key với `kpi`)."""
    with open(path, encoding="utf-8", newline="") as f:
        rows = list(csv.reader(f))
    if rows and rows[0][:2] == ["table_name", "dimension"]:   # docs/query_results.csv
        prefix = {"monthly_revenue": "month", "category_revenue": "category"}
        out = {}
        for table, dim, n_orders, rev in rows[1:]:
            out[f"revenue.{prefix[table]}.{dim}"] = rev
            out[f"orders.completed.{prefix[table]}.{dim}"] = n_orders
        return out
    return {r[0]: r[1] for r in rows if len(r) == 2}         # key,value


lines = [f"{'source':<20} {'kpi':<38} {'csv':>16} {'db':>16}  result"]
bad = total = 0
for path in args.compare:
    db = load_db(path)
    for key in sorted(db):   # đối chiếu MỌI con số mà file DB đưa ra
        ok = kpi.get(key) == db[key]
        bad += not ok
        total += 1
        lines.append(f"{Path(path).name:<20} {key:<38} {kpi.get(key, '-'):>16} "
                     f"{db[key]:>16}  {'OK' if ok else 'SAI'}")
lines.append(f"\nTổng: {total} con số, lệch: {bad}")
report = "\n".join(lines) + "\n"
print(report, end="")
if args.out:
    Path(args.out).write_text(report, encoding="utf-8", newline="\n")
sys.exit(1 if bad else 0)
