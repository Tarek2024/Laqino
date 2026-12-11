import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ١٨ من المتوسط (11 ديسمبر 2026): محل اتوقف بيفضل في السلة ومينفعش يتشال.
مسار الإضافة بيرفض أي محل مش approved بـ404 قبل ما يشوف qty=0، فالعميل عالق: الدفع 409
بيقوله «شيلها» والشيل نفسه 404. التست بيثبت إن الشيل بيعدي والمحل متوقف."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": 3}, t); return t

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; R1 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": R1, "fee": 25}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
cust = user("01090000501"); own = user("01090000502")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم التوقف", "address": "شارع النصر 12", "phone": "01012345678", "region_id": R1}, own)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, own)
iid = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف", "price": 20}, own)[1]["id"]
ok("الإضافة للسلة شغالة والمحل مفتوح", call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 2}, cust)[0] == 200)
ok("السلة فيها السطر", sqlv("SELECT COUNT(*) FROM cart_items WHERE kind='shop' AND source_id=?", sid)[0][0] == 1)
c = sqlite3.connect(DB); c.execute("UPDATE shops SET status='suspended' WHERE id=?", (sid,)); c.commit(); c.close()
ok("المحل بقى suspended في القاعدة", sqlv("SELECT status FROM shops WHERE id=?", sid)[0][0] == "suspended")
st, body = call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 0}, cust)
ok("الشيل من محل متوقف بيعدي (200) مش 404", st == 200 and body.get("ok") is True)
ok("السطر اتشال فعلًا", sqlv("SELECT COUNT(*) FROM cart_items WHERE kind='shop' AND source_id=?", sid)[0][0] == 0)
ok("الإضافة لمحل متوقف لسه مرفوضة (الحجب وقت الإضافة بس)",
   call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 1}, cust)[0] == 404)
print("كل اختبارات الشيل من محل متوقف نجحت")
