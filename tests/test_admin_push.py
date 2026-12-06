import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# إشعارات لوحة الإدارة (أبلكيشن الإدارة المستقل com.tarekmarket.app.admin):
#   طلب دليفري جديد -> admin_delivery، وروشتة جديدة -> admin_rx، لحسابات الإدارة بس.
# الاختبار لا يلمس الشبكة: fcm.send مُستبدَل، وfcm.enabled مُفعَّل يدويًا. لا يقرأ/يكتب قاعدة البيانات مباشرة.
import os, json, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, fcm
from imgutil import png
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8995; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())

def ok(n, c): print(("PASS " if c else "FAIL ") + n); c or exit(1)

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

calls = []
fcm.enabled = lambda: True

def fake_send(c, uids, ttl=300, **kw):
    calls.append({"uids": list(uids), "kind": kw.get("kind"), "oid": kw.get("oid"), "oid_kind": kw.get("oid_kind")})
    return len(list(uids))

fcm.send = fake_send

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
admin_id = call("GET", "/me", None, at)[1]["id"]
cust, cid = user("01097000001")

# 1) نصوص الإشعارين موجودة وليست النص العام
ok("admin texts are specific, not the generic fallback",
   fcm.TEXTS.get("admin_delivery") == "طلب دليفري جديد" and fcm.TEXTS.get("admin_rx") == "روشتة جديدة")

# 2) روشتة جديدة -> إشعار إدارة واحد بالرقم الصح
fid = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st, rxb = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, cust)
ok("prescription created", st == 201)
rx = rxb["id"]
rx_calls = [x for x in calls if x["kind"] == "admin_rx"]
ok("new prescription notifies the admin panel once", len(rx_calls) == 1)
ok("prescription notification carries the id and kind",
   rx_calls and rx_calls[0]["oid"] == rx and rx_calls[0]["oid_kind"] == "prescription")
ok("prescription notification goes to admin accounts only", rx_calls and rx_calls[0]["uids"] == [admin_id] and cid not in rx_calls[0]["uids"])

# 3) طلب دليفري جديد -> إشعار إدارة بالطلب
calls.clear()
st, ob = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)
ok("delivery order created", st == 201)
oid = ob["id"]
deadline = time.time() + 3
while time.time() < deadline and not [x for x in calls if x["kind"] == "admin_delivery"]:
    time.sleep(.1)
dl = [x for x in calls if x["kind"] == "admin_delivery"]
ok("new delivery request notifies the admin panel", len(dl) == 1)
ok("delivery notification carries the order id and kind",
   dl and dl[0]["oid"] == oid and dl[0]["oid_kind"] == "delivery")
ok("delivery notification goes to admin accounts only", dl and dl[0]["uids"] == [admin_id])

# 4) إشعارات تانية للمستخدمين (شات/تحديثات) ما تتحولش لإشعار إدارة
calls.clear()
call("POST", "/delivery/orders/%d/cancel" % oid, {}, cust)
time.sleep(.4)
ok("customer cancel does not create an admin push", [x for x in calls if x["kind"] in ("admin_delivery", "admin_rx")] == [])

# 5) FCM مطفّي على السيرفر -> ولا إشعار إدارة، ولا استثناء
fcm.enabled = lambda: False
calls.clear()
fid2 = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st, _ = call("POST", "/medical/prescriptions", {"file_ids": [fid2], "region_id": 3}, cust)
ok("prescription still succeeds while FCM is off", st == 201)
ok("nothing is pushed while FCM is off", calls == [])

# 6) مفيش حسابات إدارة -> لا إشعار ولا كسر
fcm.enabled = lambda: True
ok("no admin accounts means zero recipients", fcm.notify_admins(type("C", (), {"execute": lambda *a, **k: (_ for _ in ()).throw(Exception("boom"))})(), "admin_rx", oid=1) == 0)
print("ALL PASS")
