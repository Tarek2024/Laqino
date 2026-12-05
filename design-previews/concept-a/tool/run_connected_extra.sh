#!/usr/bin/env bash
# الملفات المتصلة اللي مش في run_connected_suite.sh: كل ملف على سيرفر جديد
# (قاعدة بيانات جديدة) بـAPI_URL + بيانات الأدمن. بيطبع PASS/FAIL لكل ملف.
#   tool/run_connected_extra.sh [ملف ...]   (من غير وسائط: القايمة الكاملة)
set -uo pipefail
cd "$(dirname "$0")/.."
REPO="$(cd ../.. && pwd)"
FLUTTER="${FLUTTER:-flutter}"
PORT="${PORT:-8099}"
ADMIN_PHONE="${ADMIN_PHONE:-01000000001}"
ADMIN_PASS="${ADMIN_PASS:-adminpass1}"
API="http://127.0.0.1:$PORT"
FILES=("$@")
if [ ${#FILES[@]} -eq 0 ]; then
  FILES=(strip_images_ui shop_profile_ui shop_item_cycle_ui search_inquiry_ui rx_upload_card_ui restaurants_bar_ui quick_access_ui product_cycle_ui pharmacy_products_ui pharmacy_partitions_ui pharmacy_live_ui pharmacy_delivery_search order_router notif_count my_listings_ui medical_products_ui market_only_ui market_batch_ui home_campaigns_ui directory_detail_ui dir_strips_ui delivery_dashboard_ui courier_extras_ui)
fi
DB="$(mktemp -t laqino-extra-XXXXXX.db)"; UPLOADS="$(mktemp -d)"; SRV=""
stop(){ [ -n "$SRV" ] && { kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""; }; }
trap 'stop; rm -rf "$DB" "$UPLOADS"' EXIT
start(){
  stop; rm -f "$DB" "$DB"-wal "$DB"-shm
  ( cd "$REPO" && LAQINO_DB="$DB" LAQINO_UPLOADS="$UPLOADS" PORT="$PORT" HOST=127.0.0.1 \
      LAQINO_ADMIN_PHONE="$ADMIN_PHONE" LAQINO_ADMIN_PASSWORD="$ADMIN_PASS" LAQINO_WA_VERIFY=0 \
      exec python3 server.py ) >/tmp/laqino-extra-server.log 2>&1 &
  SRV=$!
  for _ in $(seq 1 40); do
    python3 - "$PORT" <<'PY' 2>/dev/null && return 0
import socket,sys
s=socket.socket(); s.settimeout(.3)
sys.exit(0 if s.connect_ex(("127.0.0.1", int(sys.argv[1]))) == 0 else 1)
PY
    sleep 0.5
  done
  return 1
}
BAD=()
for f in "${FILES[@]}"; do
  f="${f%.dart}"; f="${f%_test}"; t="test/${f}_test.dart"
  if ! start; then echo "NOSERVER $f"; BAD+=("$f"); continue; fi
  if ! python3 tool/seed_connected_extra.py "$API" "$DB" >/tmp/laqino-extra-seed.log 2>&1; then echo "NOSEED $f | $(tail -1 /tmp/laqino-extra-seed.log)"; BAD+=("$f"); continue; fi
  out=$(API_URL="$API" ADMIN_PHONE="$ADMIN_PHONE" ADMIN_PASS="$ADMIN_PASS" timeout 600 "$FLUTTER" test "$t" 2>&1 | tr '\r' '\n')
  last=$(printf '%s\n' "$out" | grep -E "^[0-9:]+ \+[0-9]+" | tail -1 | sed 's/^[0-9:]* //')
  if printf '%s\n' "$out" | grep -q "All tests passed"; then echo "PASS $f | $last"; else echo "FAIL $f | $last"; printf '%s\n' "$out" | grep -E "Bad state|ApiError|Expected:|Actual:|_test.dart:[0-9]+:[0-9]+\)|Error:" | head -4 | cut -c1-220 | sed 's/^/    /'; BAD+=("$f"); fi
done
echo "DONE fail=${#BAD[@]} ${BAD[*]}"
