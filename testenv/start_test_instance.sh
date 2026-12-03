#!/bin/sh
# Start a FAKE-DATA test instance: fresh DB on every boot, seeded through the HTTP API. Never for production.
# Env: PORT (Render sets it), LAQINO_ADMIN_PASSWORD (required, choose your own).
set -e
: "${LAQINO_ADMIN_PASSWORD:?set LAQINO_ADMIN_PASSWORD}"
export LAQINO_DB=/tmp/test/laqino.db LAQINO_UPLOADS=/tmp/test/uploads COMMUNITY_PRIVATE_DIR=/tmp/test/community LAQINO_WA_VERIFY=0 LAQINO_ADMIN_PHONE=01000000000 HOST=0.0.0.0 PORT="${PORT:-8000}"
rm -rf /tmp/test; mkdir -p /tmp/test
python server.py &
SRV=$!
for i in $(seq 1 40); do python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:$PORT/api/shop-types')" 2>/dev/null && break; sleep 1; done
python testenv/seed_test_instance.py "http://127.0.0.1:$PORT" testenv/seed_images > /tmp/test/seed.log 2>&1 || cat /tmp/test/seed.log
python testenv/seed_market.py "http://127.0.0.1:$PORT" testenv/seed_images > /tmp/test/seed_market.log 2>&1 || cat /tmp/test/seed_market.log
python testenv/seed_pharmacy.py "http://127.0.0.1:$PORT" testenv/seed_images > /tmp/test/seed_pharmacy.log 2>&1 || cat /tmp/test/seed_pharmacy.log
wait $SRV
