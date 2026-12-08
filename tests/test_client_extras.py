import os as _o0; _o0.environ["LAQINO_WA_VERIFY"] = "0"  # the test server must not require WhatsApp verification
import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8791; BASE = f"http://127.0.0.1:{PORT}"
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

db = sqlite3.connect(os.environ["LAQINO_DB"], isolation_level=None); db.row_factory = sqlite3.Row
def uid(ph): return db.execute("SELECT id FROM users WHERE phone=?", (ph,)).fetchone()[0]
cust = user("01100000001", "عميل"); cour = user("01100000002", "مندوب"); phm = user("01100000003", "صيدلي"); other = user("01100000004", "غريب")
rid = db.execute("SELECT id FROM regions LIMIT 1").fetchone()
if not rid:
    db.execute("INSERT INTO regions(name_ar,is_active) VALUES('اختبار',1)"); rid = db.execute("SELECT id FROM regions LIMIT 1").fetchone()
rid = rid[0]; now = int(time.time())
db.execute("INSERT INTO couriers(user_id,status,region_id,created_at) VALUES(?,?,?,?)", (uid("01100000002"), "approved", rid, now))
db.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at) VALUES(?,?,?,?,?,?,?)", (uid("01100000003"), "صيدلية الاختبار", "pharmacy", rid, "شارع 1", "approved", now))

# --- stock read
ok("stock: not a provider -> 403", call("GET", "/provider/stock", None, cust)[0] == 403)
ok("stock: anonymous -> 401", call("GET", "/provider/stock")[0] == 401)
ok("stock: empty list", call("GET", "/provider/stock", None, phm) == (200, []))
ok("stock set (existing endpoint)", call("POST", "/provider/stock", {"medicine_name": "بنادول", "available": True, "price": 25}, phm)[0] == 200)
st, rows = call("GET", "/provider/stock", None, phm)
ok("stock: read returns own row", st == 200 and len(rows) == 1 and rows[0]["medicine_name"] == "بنادول" and rows[0]["price"] == 25 and rows[0]["available"] == 1)

# --- courier location + customer view
cid, uc = uid("01100000002"), uid("01100000001")
db.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,courier_id,status,commission,created_at,updated_at,dropoff_lat,dropoff_lng) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)", (uc, rid, "أ", "ب", 20, cid, "heading_customer", 0, now, now, 30.05, 31.32))
oid = db.execute("SELECT max(id) FROM delivery_orders").fetchone()[0]
ok("location: non-courier cannot post", call("POST", "/courier/location", {"lat": 30, "lng": 31}, cust)[0] == 403)
ok("location: bad coords 400", call("POST", "/courier/location", {"lat": 999, "lng": 31}, cour)[0] == 400)
ok("view before any location: nulls", call("GET", f"/delivery/orders/{oid}/courier-location", None, cust)[1]["lat"] is None)
ok("courier posts location", call("POST", "/courier/location", {"lat": 30.06, "lng": 31.33}, cour)[0] == 200)
st, v = call("GET", f"/delivery/orders/{oid}/courier-location", None, cust)
ok("customer sees courier location + dropoff", st == 200 and abs(v["lat"] - 30.06) < 1e-9 and v["dropoff_lat"] == 30.05)
ok("stranger gets 404", call("GET", f"/delivery/orders/{oid}/courier-location", None, other)[0] == 404)
db.execute("UPDATE courier_locations SET updated_at=? WHERE courier_id=?", (now - 5000, cid))
ok("stale location hidden", call("GET", f"/delivery/orders/{oid}/courier-location", None, cust)[1]["lat"] is None)
call("POST", "/courier/location", {"lat": 30.07, "lng": 31.34}, cour)
db.execute("UPDATE delivery_orders SET status='completed' WHERE id=?", (oid,))
ok("finished order hides location", call("GET", f"/delivery/orders/{oid}/courier-location", None, cust)[1]["lat"] is None)

# --- prescription reserve
db.execute("INSERT INTO prescriptions(customer_id,region_id,note,status,created_at,kind) VALUES(?,?,?,?,?,?)", (uc, rid, "x", "forwarded", now, "rx"))
rx = db.execute("SELECT max(id) FROM prescriptions").fetchone()[0]
ok("reserve without response -> 409", call("POST", f"/provider/prescriptions/{rx}/reserve", {}, phm)[0] == 409)
db.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,?,?)", (rx, uid("01100000003"), "available", 30, "", now))
ok("reserve: customer not provider -> 403", call("POST", f"/provider/prescriptions/{rx}/reserve", {}, cust)[0] == 403)
ok("reserve: bad hours -> 400", call("POST", f"/provider/prescriptions/{rx}/reserve", {"hours": 500}, phm)[0] == 400)
st, r = call("POST", f"/provider/prescriptions/{rx}/reserve", {"hours": 6}, phm)
ok("reserve ok", st == 200 and r["status"] == "active" and r["expires_at"] > now)
st, r = call("GET", f"/medical/prescriptions/{rx}/reservations", None, cust)
ok("customer sees reservation", st == 200 and len(r["items"]) == 1 and r["items"][0]["pharmacy"] == "صيدلية الاختبار")
ok("stranger cannot see", call("GET", f"/medical/prescriptions/{rx}/reservations", None, other)[0] == 404)
ok("release", call("POST", f"/provider/prescriptions/{rx}/release", {}, phm)[1]["status"] == "released")
ok("released hidden from customer", call("GET", f"/medical/prescriptions/{rx}/reservations", None, cust)[1]["items"] == [])
ok("existing prescription response untouched", db.execute("SELECT status,price FROM prescription_responses WHERE prescription_id=?", (rx,)).fetchone()[0] == "available")
print("ALL OK")

# FCM env bootstrap (no real key: structure only)
import os as _os, json as _json, importlib as _il
_os.environ.pop("LAQINO_FCM_SERVICE_ACCOUNT", None)
_os.environ["LAQINO_FCM_SERVICE_ACCOUNT_JSON"] = _json.dumps({"client_email": "a@b", "private_key": "k", "project_id": "p"})
import client_extras as _ce; _il.reload(_ce)
_p = _os.environ.get("LAQINO_FCM_SERVICE_ACCOUNT")
assert _p and _json.load(open(_p))["project_id"] == "p" and oct(_os.stat(_p).st_mode & 0o777) == "0o600"
print("FCM ENV OK")

# C3: GET /api/community/members: closed when community_enabled=0, 401 anonymous
_s, _b = call("GET", "/community/members")
assert _s == 401, _s
_adm = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1].get("token")
_s, _b = call("GET", "/community/members", None, _adm)
assert _s == 404, (_s, _b)  # الدايرة مقفولة افتراضيًا
print("MEMBERS CLOSED OK")
