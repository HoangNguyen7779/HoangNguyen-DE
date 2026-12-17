#!/usr/bin/env bash
# Lab 04 - Bonus 2.2: đo Execution Time của các query trong sql/student/04_perf.sql.
# Mỗi phần [P*]: 1 lần làm nóng cache (bỏ kết quả) + RUNS lần EXPLAIN ANALYZE, in min / trung vị / max (ms).
# Plan đầy đủ của 1 lần chạy (sau làm nóng) lưu ở docs/mart_performance/04-explain-raw.txt.
#
#   scripts/perf_04.sh [RUNS]     (mặc định 7)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[ -f .env ] || cp .env.example .env
source .env
RUNS="${1:-7}"
SQL=sql/student/04_perf.sql
RAW=docs/mart_performance/04-explain-raw.txt
mkdir -p "$(dirname "$RAW")"

psql_run() { docker exec -i ecommerce-postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 "$@"; }

# Lấy câu SQL của 1 phần: từ dòng "-- [SEC]" tới trước marker kế tiếp.
section() {
    awk -v sec="-- [$1]" '/^-- \[/ { inside = (index($0, sec) == 1) } inside' "$SQL"
}

: > "$RAW"
printf '%-10s %10s %10s %10s   (ms, %s lần)\n' section min median max "$RUNS"
for sec in P1.OLTP P1.MART P2.OLTP P2.MART; do
    q="SET TIME ZONE 'Asia/Ho_Chi_Minh';
$(section "$sec")"
    psql_run -q <<< "$q" > /dev/null                                   # làm nóng
    { echo "=================== [$sec] ==================="; psql_run -a <<< "$q"; echo; } >> "$RAW"
    times=()
    for _ in $(seq "$RUNS"); do
        t=$(psql_run -q <<< "$q" | sed -n 's/.*Execution Time: \([0-9.]*\) ms.*/\1/p')
        times+=("$t")
    done
    sorted=$(printf '%s\n' "${times[@]}" | sort -g)
    min=$(head -1 <<< "$sorted"); max=$(tail -1 <<< "$sorted")
    med=$(sed -n "$(( (RUNS + 1) / 2 ))p" <<< "$sorted")
    printf '%-10s %10s %10s %10s   all: %s\n' "$sec" "$min" "$med" "$max" "$(tr '\n' ' ' <<< "$sorted")"
done

echo
echo "[CHECK] kết quả 2 phía giống nhau:"
psql_run -q <<< "$(section CHECK)"
