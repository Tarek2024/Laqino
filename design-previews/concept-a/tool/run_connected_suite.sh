#!/usr/bin/env bash
# أمر واحد يشغّل سويت فلاتر كاملة على سيرفر محلي:
#   1) التستات المتصلة (اللي بتتخطى لو مفيش API_URL) على سيرفر تجريبي حقيقي،
#      كل ملف بالبيئة اللي محتاجها.
#   2) باقي السويت بدون API_URL (الملفات المتصلة بتتخطى لوحدها).
#
# الاستخدام:  tool/run_connected_suite.sh            (كله)
#             tool/run_connected_suite.sh connected  (المتصل بس)
#             tool/run_connected_suite.sh plain      (الباقي بس)
set -uo pipefail
cd "$(dirname "$0")/.."                      # design-previews/concept-a
APP_DIR="$(pwd)"
REPO="$(cd ../.. && pwd)"                    # جذر الريبو (فيه server.py)
FLUTTER="${FLUTTER:-flutter}"
PORT="${PORT:-8099}"
ADMIN_PHONE="${ADMIN_PHONE:-01000000001}"
ADMIN_PASS="${ADMIN_PASS:-adminpass1}"
API="http://127.0.0.1:$PORT"
MODE="${1:-all}"
FAILED=()

say(){ printf '\n=== %s\n' "$*"; }
ok(){ printf 'PASS  %s\n' "$*"; }
bad(){ printf 'FAIL  %s\n' "$*"; FAILED+=("$1"); }

SRV=""
start_server(){ # $1 = LAQINO_WA_VERIFY  $2 = كلمة سر الأدمن (افتراضي ADMIN_PASS)
  local wa="$1" ap="${2:-$ADMIN_PASS}"
  stop_server
  # قاعدة بيانات جديدة لكل مجموعة: مفيش حالة بتتسرّب من ملف لملف
  rm -f "$DB" "$DB"-wal "$DB"-shm
  ( cd "$REPO" && LAQINO_DB="$DB" LAQINO_UPLOADS="$UPLOADS" \
      PORT="$PORT" HOST=127.0.0.1 \
      LAQINO_ADMIN_PHONE="$ADMIN_PHONE" LAQINO_ADMIN_PASSWORD="$ap" \
      LAQINO_WA_VERIFY="$wa" exec python3 server.py ) >/tmp/laqino-test-server.log 2>&1 &
  SRV=$!
  for _ in $(seq 1 40); do
    if python3 - "$PORT" <<'PY' 2>/dev/null
import socket,sys
s=socket.socket(); s.settimeout(.3)
sys.exit(0 if s.connect_ex(("127.0.0.1", int(sys.argv[1]))) == 0 else 1)
PY
    then return 0; fi
    sleep 0.5
  done
  echo "السيرفر ماشتغلش على المنفذ $PORT — شوف /tmp/laqino-test-server.log" >&2
  tail -20 /tmp/laqino-test-server.log >&2
  return 1
}
stop_server(){ if [ -n "$SRV" ]; then kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""; fi; }

DB="$(mktemp -t laqino-test-XXXXXX.db)"; rm -f "$DB"
UPLOADS="$(mktemp -d)"
SEED="$(mktemp -t laqino-cartseed-XXXXXX.json)"
cleanup(){ stop_server; rm -rf "$UPLOADS" "$DB" "$SEED"; }
trap cleanup EXIT

# ---------------------------------------------------------------- المتصل
connected(){
  say "delivery_cycle (سيرفر WA_VERIFY=0)"
  if start_server 0 && API_URL="$API" "$FLUTTER" test test/delivery_cycle_ui_test.dart; then ok delivery_cycle; else bad delivery_cycle; fi

  say "cart_cycle (سيرفر + تهيئة سلة)"
  if start_server 0 \
     && API_URL="$API" CART_SEED="$SEED" "$FLUTTER" test test/seed_cart_env_test.dart \
     && API_URL="$API" CART_SEED="$SEED" "$FLUTTER" test test/cart_cycle_ui_test.dart; then ok cart_cycle; else bad cart_cycle; fi

  say "circle (نفس قاعدة بيانات السيرفر، كلمة سر الأدمن اللي بيستخدمها circle_seed.py)"
  if start_server 0 AdminPass123 && API_URL="$API" CIRCLE_DB="$DB" "$FLUTTER" test test/circle_ui_test.dart; then ok circle; else bad circle; fi

  say "auth_verify (سيرفر WA_VERIFY=1)"
  if start_server 1 && API_URL="$API" ADMIN_PHONE="$ADMIN_PHONE" ADMIN_PASS="$ADMIN_PASS" \
       "$FLUTTER" test test/auth_verify_ui_test.dart; then ok auth_verify; else bad auth_verify; fi
  stop_server
}

# ---------------------------------------------------------------- الباقي
plain(){
  say "باقي السويت (بدون API_URL — الملفات المتصلة بتتخطى لوحدها)"
  if env -u API_URL -u CART_SEED -u CIRCLE_DB -u ADMIN_PHONE -u ADMIN_PASS \
       "$FLUTTER" test test/ ; then ok plain-suite; else bad plain-suite; fi
}

case "$MODE" in
  connected) connected ;;
  plain)     plain ;;
  all)       connected; plain ;;
  *) echo "استخدام: $0 [all|connected|plain]" >&2; exit 2 ;;
esac

say "النتيجة"
if [ ${#FAILED[@]} -eq 0 ]; then echo "كل المجموعات عدّت"; exit 0; fi
printf 'فشل: %s\n' "${FAILED[*]}"; exit 1
