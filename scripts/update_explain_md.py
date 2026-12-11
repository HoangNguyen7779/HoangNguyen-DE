"""Bonus 2.2: chép 2 kế hoạch EXPLAIN ANALYZE từ log vào docs/explain_output/02-explain.md.

Mỗi lần chạy EXPLAIN ANALYZE ra số hơi khác, nên sau khi chạy lại phần [2.2], chạy script này
để file .md khớp đúng với log của máy bạn (2 khối plan + dòng Execution Time trong bảng so sánh).

Chạy từ thư mục gốc repo:  python scripts/update_explain_md.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "docs" / "explain_output" / "02-explain-raw.txt"
MD = ROOT / "docs" / "explain_output" / "02-explain.md"

sys.stdout.reconfigure(encoding="utf-8")

# Lấy các khối plan: từ dòng kẻ dưới "QUERY PLAN" đến dòng "Execution Time"
lines = RAW.read_text(encoding="utf-8").splitlines()
plans, current = [], None
for i, line in enumerate(lines):
    if line.strip() == "QUERY PLAN":
        current = []
    elif current is not None and not current and set(line.strip()) == {"-"}:
        continue                      # dòng kẻ ngay dưới header
    elif current is not None:
        current.append(line)
        if line.strip().startswith("Execution Time"):
            plans.append(current)
            current = None
if len(plans) != 2:
    sys.exit(f"LỖI: cần 2 kế hoạch trong {RAW.name}, tìm thấy {len(plans)}. Hãy chạy lại phần [2.2].")

plan_a, plan_b = plans
if not any("Seq Scan on order_items" in l for l in plan_a):
    print("CẢNH BÁO: plan (A) không có 'Seq Scan on order_items' - kiểm tra lại nhận xét.")
if not any("idx_order_items_order_id" in l for l in plan_b):
    print("CẢNH BÁO: plan (B) không dùng idx_order_items_order_id - kiểm tra lại nhận xét.")


def exec_ms(plan):
    return float(re.search(r"Execution Time: ([\d.]+) ms", plan[-1]).group(1))


def vn(x, digits=3):
    return f"{x:.{digits}f}".replace(".", ",")


t_a, t_b = exec_ms(plan_a), exec_ms(plan_b)
md = MD.read_text(encoding="utf-8")

for label, plan in (("A", plan_a), ("B", plan_b)):
    pattern = rf"(## \({label}\)[^\n]*\n\n```\n)(.*?)(```)"
    md, n = re.subn(pattern, lambda m: m.group(1) + "\n".join(plan) + "\n" + m.group(3),
                    md, count=1, flags=re.S)
    if n != 1:
        sys.exit(f"LỖI: không tìm thấy khối code dưới tiêu đề '## ({label})' trong {MD.name}")

row = (f"| **Execution Time** | **{vn(t_a)} ms** | **{vn(t_b)} ms** "
       f"(~{vn(t_a / t_b, 1)} lần nhanh hơn) |")
md, n = re.subn(r"^\| \*\*Execution Time\*\* \|.*$", row, md, count=1, flags=re.M)
if n != 1:
    sys.exit(f"LỖI: không tìm thấy dòng '| **Execution Time** |' trong {MD.name}")

MD.write_text(md, encoding="utf-8", newline="\n")
print(f"Đã cập nhật {MD.relative_to(ROOT)}: (A) {t_a} ms -> (B) {t_b} ms, "
      f"nhanh hơn ~{t_a / t_b:.1f} lần")
