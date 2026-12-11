import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# مفيش تحويل صامت لمنطقة تانية (قرار المالك 8 ديسمبر، إصلاح 11 ديسمبر 2026):
# طلب المندوب من محل أو صيدلية في منطقة مقفولة بيترفض برسالة واضحة، ومش بيتحوّل لمنطقة تانية.
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 9015; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def q(sql, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r

zones = q("SELECT id FROM regions ORDER BY id LIMIT 2"); z_open, z_closed = zones[0]["id"], zones[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/shops-settings", {"enabled": True, "regions": [z_open, z_closed]}, at)
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 5}, at)
call("POST", "/admin/provider-delivery", {"enabled": True, "commission": 5}, at)
now = int(time.time())
if not q("SELECT id FROM shop_types"):
    c = sqlite3.connect(DB); c.execute("INSERT INTO shop_types(name_ar,slug) VALUES('مطعم','rest')"); c.commit(); c.close()
type_id = q("SELECT id FROM shop_types LIMIT 1")[0]["id"]

def reg(phone):
    call("POST", "/register", {"phone": phone, "name": "م" + phone[-2:], "password": "password1"})
    t = call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

def shop(phone, zone):
    t, uid = reg(phone)
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,delivery_enabled,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,1,?,?)",
              (uid, type_id, "محل" + phone[-2:], "محل" + phone[-2:], "شارع", phone, zone, now, now))
    c.commit(); sid = c.execute("SELECT max(id) FROM shops").fetchone()[0]; c.close()
    return t, sid

t_open, sid_open = shop("01088880001", z_open)
t_closed, sid_closed = shop("01088880002", z_closed)

# المحل في منطقة مفتوحة: الطلب بيمشي زي الأول
s, b = call("POST", "/owner/shops/%d/delivery-request" % sid_open, {"dropoff_text": "بيت 5"}, t_open)
ok("منطقة مفتوحة: طلب المندوب اتعمل (%s %s)" % (s, b), s in (200, 201))
before = q("SELECT COUNT(*) c FROM delivery_orders")[0]["c"]
ok("وفيه طلب واحد في القاعدة", before == 1)
ok("والطلب في نفس منطقة المحل", q("SELECT region_id FROM delivery_orders")[0]["region_id"] == z_open)

# نقفل المنطقة التانية
c = sqlite3.connect(DB); c.execute("UPDATE regions SET is_active=0 WHERE id=?", (z_closed,)); c.commit(); c.close()
s, b = call("POST", "/owner/shops/%d/delivery-request" % sid_closed, {"dropoff_text": "بيت 7"}, t_closed)
ok("منطقة مقفولة: الطلب مرفوض 409 (%s %s)" % (s, b), s == 409)
ok("والرسالة بتقول إن الخدمة مش متاحة في المنطقة", "منطقة" in str(b.get("error", "")))
ok("ومفيش طلب اتعمل مكانه (صفر تحويل صامت)", q("SELECT COUNT(*) c FROM delivery_orders")[0]["c"] == before)
ok("ومفيش أي طلب في المنطقة المقفولة", q("SELECT COUNT(*) c FROM delivery_orders WHERE region_id=?", z_closed)[0]["c"] == 0)

# نفس الحكاية للصيدلية
def pharmacy(phone, zone):
    t, uid = reg(phone)
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,delivery_enabled,created_at) VALUES(?,?,?,?,?,'approved',1,?)", (uid, "صيدلية" + phone[-2:], "pharmacy", zone, "شارع", now))
    c.commit(); c.close()
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return t
p_open = pharmacy("01088880011", z_open)
p_closed = pharmacy("01088880012", z_closed)
s, b = call("POST", "/provider/delivery-request", {"dropoff_text": "بيت 9"}, p_open)
ok("صيدلية في منطقة مفتوحة: الطلب اتعمل (%s %s)" % (s, b), s in (200, 201))
n_after_open = q("SELECT COUNT(*) c FROM delivery_orders")[0]["c"]
s, b = call("POST", "/provider/delivery-request", {"dropoff_text": "بيت 11"}, p_closed)
ok("صيدلية في منطقة مقفولة: مرفوض 409 (%s %s)" % (s, b), s == 409)
ok("ومفيش طلب اتعمل مكانه", q("SELECT COUNT(*) c FROM delivery_orders")[0]["c"] == n_after_open)
print("كل اختبارات منطقة طلب المندوب نجحت", flush=True)
