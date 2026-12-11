#!/usr/bin/env bash
# Chạy 1 file SQL trong container ecommerce-postgres và lưu toàn bộ output làm bằng chứng.
#
#   scripts/run_sql.sh [-s SECTION] [-n MAXROWS] <file.sql> <log.txt> [psql flags]
#
#   -s SECTION  chỉ chạy phần bắt đầu bằng dòng "-- [SECTION..." (vd: -s 1.1, -s 1.3.Q15),
#               cộng với phần đầu file trước marker đầu tiên (SET TIME ZONE ...).
#   -n MAXROWS  mỗi bảng kết quả chỉ giữ MAXROWS dòng đầu, vẫn giữ dòng "(N rows)".
#   psql flags  mặc định -a: in lại cả comment + câu SQL trước kết quả.
#
# Ghi file bằng redirect của bash nên giữ nguyên UTF-8 (tránh lỗi font tiếng Việt
# khi redirect bằng PowerShell 5.1).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[ -f .env ] || cp .env.example .env
source .env

SECTION=""; MAXROWS=""
while getopts "s:n:" opt; do
    case "$opt" in
        s) SECTION="$OPTARG" ;;
        n) MAXROWS="$OPTARG" ;;
        *) echo "usage: $0 [-s SECTION] [-n MAXROWS] file.sql log.txt [psql flags]"; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
SQL="$1"; OUT="$2"; shift 2
FLAGS=("${@:--a}")

# Lấy phần SQL cần chạy
if [ -n "$SECTION" ]; then
    # Marker con "-- [1.3.Q15]" vẫn thuộc phần "1.3" (so khớp theo tiền tố).
    INPUT="$(awk -v sec="-- [$SECTION" '
        /^-- \[/ { seen = 1; inside = (index($0, sec) == 1); if (inside) print; next }
        !seen || inside { print }' "$SQL")"
    if ! grep -qF -- "-- [$SECTION" <<< "$INPUT"; then
        echo "LỖI   không tìm thấy phần '-- [$SECTION]' trong $SQL"; exit 1
    fi
else
    INPUT="$(cat "$SQL")"
fi

# Rút gọn bảng kết quả: giữ header + MAXROWS dòng + dòng "(N rows)"
shorten() {
    if [ -z "$MAXROWS" ]; then cat; return; fi
    awk -v max="$MAXROWS" '
        /^\([0-9]+ rows?\)$/ {
            if (in_t && n > max) print "   ... (rút gọn, bỏ " n - max " dòng)"
            print; in_t = 0; next }
        in_t { n++; if (n <= max) print; next }
        /^---+(\+-+)*$/ { print; in_t = 1; n = 0; next }   # đường kẻ dưới header
        { print }'
}

mkdir -p "$(dirname "$OUT")"
set +e
docker exec -i ecommerce-postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
    -v ON_ERROR_STOP=1 "${FLAGS[@]}" <<< "$INPUT" 2>&1 | shorten > "$OUT"
status=${PIPESTATUS[0]}
set -e

if [ "$status" -eq 0 ]; then
    echo "OK    $SQL${SECTION:+ [$SECTION]} -> $OUT"
else
    echo "LỖI   $SQL${SECTION:+ [$SECTION]} (xem $OUT)"; tail -5 "$OUT"; exit 1
fi
