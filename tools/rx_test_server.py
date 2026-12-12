"""Throwaway server for the Flutter prescription-cycle tests.
Creates a temp DB, enrols 2 pharmacies + 1 customer, turns on auto distribution,
prints one line `SEED {json}` then `READY`, and serves on the PORT env var.
Usage: LAQINO_WA_VERIFY=0 PORT=8099 python3 tools/rx_test_server.py"""
import os, sys, json, time, tempfile, threading, secrets
os.environ["LAQINO_DB"] = tempfile.mktemp(prefix="laqino-rxfx-", suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rxfx-up-")
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import server
from http.server import ThreadingHTTPServer
ADMIN_PASSWORD = os.environ.get("LAQINO_DEMO_ADMIN_PASSWORD") or secrets.token_urlsafe(24)
server.init("01000000000", ADMIN_PASSWORD)
c = server.db(); now = int(time.time())
r = (c.execute("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1").fetchone()
     or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())
region = int(r["id"])
for k, v in (("rx_distribution_mode", "auto"), ("rx_claim_mode", "1"),
             ("rx_claim_timeout_minutes", "10"), ("rx_total_timeout_minutes", "60")):
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))
def user(phone, name, role):
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                     (phone, name, server.hp("password1", "abababababababab"), "abababababababab", role, region, now)).lastrowid
user("01090530000", "Test Customer", "customer")
prov = []
for i, ph in enumerate(("01090530001", "01090530002")):
    nm = "صيدلية " + "ab"[i]
    uid = user(ph, nm, "medical_provider")
    pid = c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,?,'approved',?,1)",
                    (uid, nm, region, "Test address", now)).lastrowid
    prov.append((ph, "password1", pid))
c.commit()
seed = {"region": region, "cust": ["01090530000", "password1"], "a": list(prov[0]), "b": list(prov[1]),
        "admin": ["01000000000", ADMIN_PASSWORD]}
threading.Thread(target=server.rx_claim_worker, daemon=True).start()
srv = ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("PORT", 8099))), server.H)
print("SEED " + json.dumps(seed), flush=True); print("READY", flush=True)
srv.serve_forever()
