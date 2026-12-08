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

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

calls = []
fcm.enabled = lambda: True

def fake_send(c, uids, ttl=300, **kw):
    calls.append({"uids": list(uids), "kind": kw.get("kind"), "oid": kw.get("oid"), "oid_kind": kw.get("oid_kind")})
    return len(list(uids))

fcm.send = fake_send

def wait_for(kind, seconds=3.0):
    """الإرسال الإداري fire-and-forget في ثريد مستقل: نستنى وصوله بمهلة بدل ما نفترض إنه خلص."""
    deadline = time.time() + seconds
    while time.time() < deadline:
        found = [x for x in calls if x["kind"] == kind]
        if found:
            return found
        time.sleep(.05)
    return []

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
rx_calls = wait_for("admin_rx")
ok("new prescription notifies the admin panel once", len(rx_calls) == 1)
ok("prescription notification carries the id and kind",
   rx_calls and rx_calls[0]["oid"] == rx and rx_calls[0]["oid_kind"] == "prescription")
ok("prescription notification goes to admin accounts only", rx_calls and rx_calls[0]["uids"] == [admin_id] and cid not in rx_calls[0]["uids"])

# 3) طلب دليفري جديد -> إشعار إدارة بالطلب
calls.clear()
st, ob = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)
ok("delivery order created", st == 201)
oid = ob["id"]
dl = wait_for("admin_delivery")
ok("new delivery request notifies the admin panel", len(dl) == 1)
ok("delivery notification carries the order id and kind",
   dl and dl[0]["oid"] == oid and dl[0]["oid_kind"] == "delivery")
ok("delivery notification goes to admin accounts only", dl and dl[0]["uids"] == [admin_id])

# 4) إشعارات تانية للمستخدمين (شات/تحديثات) ما تتحولش لإشعار إدارة
calls.clear()
call("POST", "/delivery/orders/%d/cancel" % oid, {}, cust)
time.sleep(.4)
ok("customer cancel does not create an admin push", [x for x in calls if x["kind"] in ("admin_delivery", "admin_rx")] == [])

# 5) FCM بطيء/معلّق ما يأخّرش إنشاء الطلب ولا الروشتة (fire-and-forget + مهلة قصيرة)
slow_calls = []

def slow_send(c, uids, ttl=300, **kw):
    time.sleep(3)
    slow_calls.append(kw.get("kind"))   # مش بنلمس calls: الإرسال ده متأخر عن لحظة القياس
    return len(list(uids))

fcm.send = slow_send
calls.clear()
t0 = time.time()
fid3 = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st_rx, _ = call("POST", "/medical/prescriptions", {"file_ids": [fid3], "region_id": 3}, cust)
rx_elapsed = time.time() - t0
t1 = time.time()
st_dl, _ = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "ccc", "dropoff_text": "ddd"}, cust)
dl_elapsed = time.time() - t1
ok("prescription creation returns fast even when FCM hangs (%.2fs)" % rx_elapsed, st_rx == 201 and rx_elapsed < 1.0)
ok("delivery order creation returns fast even when FCM hangs (%.2fs)" % dl_elapsed, st_dl == 201 and dl_elapsed < 1.0)
fcm.send = fake_send

# 6) FCM مطفّي على السيرفر -> ولا إشعار إدارة، ولا استثناء
time.sleep(3.5)   # نستنى ثريدات الخطوة اللي فاتت تخلص (3 ثواني) عشان ما تلوثش القياس
fcm.enabled = lambda: False
calls.clear()
fid2 = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st, _ = call("POST", "/medical/prescriptions", {"file_ids": [fid2], "region_id": 3}, cust)
ok("prescription still succeeds while FCM is off", st == 201)
time.sleep(.5)
ok("nothing is pushed while FCM is off", [x for x in calls if str(x["kind"]).startswith("admin_")] == [])

# 7) مفيش حسابات إدارة -> لا إشعار ولا كسر
fcm.enabled = lambda: True
ok("no admin accounts means zero recipients", fcm.notify_admins(type("C", (), {"execute": lambda *a, **k: (_ for _ in ()).throw(Exception("boom"))})(), "admin_rx", oid=1) == 0)
print("ALL PASS")
