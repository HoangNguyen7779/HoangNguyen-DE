"""Vẽ heatmap cohort retention từ docs/cohort_retention.csv -> docs/evidence/03-cohort-python.png.

    python scripts/cohort_heatmap.py [csv] [png]

Cần matplotlib. Ô trống trong CSV = chưa đủ thời gian quan sát -> tô xám.
M0 luôn 100% nên tô xám nhạt riêng để không kéo lệch thang màu của M1..M5.
"""
import csv
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

src = sys.argv[1] if len(sys.argv) > 1 else "docs/cohort_retention.csv"
dst = sys.argv[2] if len(sys.argv) > 2 else "docs/evidence/03-cohort-python.png"
# Số khách mỗi cohort (cột cohort_size của query -- Cohort, xem 03-cohort-results.txt)
sizes = {"2026-01": 479, "2026-02": 219, "2026-03": 158, "2026-04": 60, "2026-05": 42, "2026-06": 15}

with open(src, encoding="utf-8") as f:
    rows = list(csv.DictReader(f))
cols = [c for c in rows[0] if c != "cohort_month"]
labels = [f"{r['cohort_month']}  (n={sizes.get(r['cohort_month'], '?')})" for r in rows]
vals = np.array([[float(r[c]) if r[c] else np.nan for c in cols] for r in rows])

heat = vals.copy()
heat[:, 0] = np.nan  # M0 không tô theo thang màu
fig, ax = plt.subplots(figsize=(9, 4.2), dpi=150)
ax.set_facecolor("#eeeeee")
im = ax.imshow(np.ma.masked_invalid(heat), cmap="RdYlGn", vmin=35, vmax=55, aspect="auto")

for i in range(vals.shape[0]):
    for j in range(vals.shape[1]):
        v = vals[i, j]
        if np.isnan(v):
            continue
        if j == 0:
            ax.add_patch(plt.Rectangle((j - 0.5, i - 0.5), 1, 1, color="#d9d9d9"))
        ax.text(j, i, f"{v:.1f}%", ha="center", va="center", fontsize=10,
                fontweight="bold" if j > 0 else "normal")

ax.set_xticks(range(len(cols)), [c.upper() for c in cols])
ax.set_yticks(range(len(labels)), labels)
ax.xaxis.tick_top()
ax.set_xticks(np.arange(-0.5, len(cols)), minor=True)
ax.set_yticks(np.arange(-0.5, len(labels)), minor=True)
ax.grid(which="minor", color="white", linewidth=2)
ax.tick_params(which="minor", length=0)
for s in ax.spines.values():
    s.set_visible(False)
ax.set_title("Cohort retention theo tháng (% khách của cohort còn mua ở tháng thứ N, đơn completed)",
             fontsize=11, pad=28)
fig.colorbar(im, ax=ax, label="% retention (M1-M5)", fraction=0.04)
fig.text(0.01, 0.01, "Ô xám = chưa đủ thời gian quan sát (dữ liệu tới 06/2026). Nguồn: docs/cohort_retention.csv",
         fontsize=8, style="italic")
fig.tight_layout()
fig.savefig(dst, bbox_inches="tight")
print("saved", dst)
