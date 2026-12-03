Test instance (fake data only, NEVER production data)
1. Empty DB + env:  LAQINO_DB=/tmp/ti/t.db LAQINO_UPLOADS=/tmp/ti/up LAQINO_WA_VERIFY=0 LAQINO_ADMIN_PHONE=01000000000 LAQINO_ADMIN_PASSWORD=<pw> PORT=8700 HOST=127.0.0.1 python3 server.py
2. Seed:  python3 testenv/seed_test_instance.py http://127.0.0.1:8700 <images dir>  (then seed_market.py and seed_pharmacy.py with the same args; start_test_instance.sh runs all three)
3. Expose over HTTPS for a phone test: cloudflared tunnel --url http://127.0.0.1:8700 (random trycloudflare.com URL).
The APK blocks plain HTTP (usesCleartextTraffic=false): always build it with the https URL, e.g. --dart-define=API_BASE=https://<tunnel-or-render-host> — same on Render (its URL is https anyway).
Accounts (seed): customer 01090001001 / test1234; couriers 01090002001-2 / test1234; shop owners 01090000001-4 / test1234; admin 01000000000.
LAQINO_WA_VERIFY=0 is for this test instance only.
