import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
_o.environ.setdefault("LAQINO_WA_VERIFY", "0")  # تشغيل الملف لوحده ما يحتاجش تحقق هاتف
# إشعار «طلب متاح» داخل قايمة إشعارات المندوب: كان push بس (server.py push_new_order) ومفيش صف في notifications،
# فالإشعار ما كانش يظهر في القايمة. المطلوب: صف نوع order.available لكل مندوب مؤهّل للطلب، مرة واحدة لكل (مندوب، طلب).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8995; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None, en=False):
    h = {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {}), **({"X-Lang": "en"} if en else {})}
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def notifs(t, en=False):
    r = call("GET", "/notifications", None, t, en)[1]; return r["items"] if isinstance(r, dict) and "items" in r else r
def avail(t, en=False): return [n for n in notifs(t, en) if n.get("kind") == "order.available"]
def wait_avail(t, want=1, timeout=8.0):
    """push_new_order بيبعت الإشعار من خيط مستقل بعد الـcommit — بنستنى لحد ما يظهر بدل sleep ثابت."""
    end = time.time() + timeout
    while time.time() < end:
        got = avail(t)
        if len(got) >= want: return got
        time.sleep(.2)
    return avail(t)

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 8}, at)
cust, cid = user("01080000001"); c1, u1 = user("01080000002"); c2, u2 = user("01080000003")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 100, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
ok("both couriers approved and receiving", call("POST", "/courier/online", {"online": True}, c1)[0] == 200 and call("GET", "/courier/status", None, c1)[1]["receiving"] is True)
ok("courier 2 turns receiving off (his own standing switch)", call("POST", "/courier/online", {"online": False}, c2)[1]["receiving"] is False)

st, o = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "أ أ أ", "dropoff_text": "ب ب ب"}, cust)
OID = o["id"]
ok("order created searching", st == 201 and o["status"] == "searching")

got = wait_avail(c1)
ok("eligible courier gets exactly one «order available» notification", len(got) == 1)
n = got[0] if got else {}
ok("kind/title/body say the order is available", n.get("kind") == "order.available" and "متاح" in (n.get("title") or "") and str(OID) in (n.get("body") or ""))
ok("ref_type=courier_order + ref_id=order (app opens the courier panel)", n.get("ref_type") == "courier_order" and n.get("ref_id") == OID and n.get("link") == "courier")
ok("unread until read, then it counts as read", n.get("read") is False and call("POST", f"/notifications/{n['id']}/read", {}, c1)[0] == 200 and avail(c1)[0]["read"] is True)
ok("courier whose receiving is off gets none", avail(c2) == [])
ok("the customer never gets the courier's notification", avail(cust) == [])
ok("English request gets an English title with the Arabic kept", (lambda a: a and a[0].get("title") == "A delivery order is available in your area" and a[0].get("title_ar") == "طلب توصيل متاح في منطقتك")(avail(c1, en=True)))
ok("retry search does not duplicate the notification", call("POST", f"/delivery/orders/{OID}/retry", {}, cust)[0] == 200 and (time.sleep(1.2) or True) and len(avail(c1)) == 1)
ok("nothing was written for a courier outside the region", sqlv("SELECT COUNT(*) FROM notifications WHERE kind='order.available'")[0][0] == 1)
print("ALL PASSED")

import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
