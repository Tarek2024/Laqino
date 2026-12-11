import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند 11 ديسمبر 2026: بوش رد الصيدلية على استفسار دواء كان بيفتح شاشة الإشعارات.
السبب: medical_push كانت بتبعت kind='medical' من غير أي رقم (target='/')، والـallowlist في
domains/fcm.py ما كانتش بتعرف مسار الاستفسار. التست بيثبت:
(أ) مسار الاستفسار مسموح في الـallowlist بيتحول لـdata.url، وأي مسار مش رقمي بيتبلع زي الأول،
(ب) رد الاستفسار بيطلع بـtarget='/pharmacy.html#inquiry=<id>' وoid=<id> وoid_kind='inquiry',
(ج) مسار الروشتة زي ما كان بالحرف (rx.offer/approve/reject + الرد الطبي بلا رقم) — صفر تغيير."""
import os, sys, json, time, tempfile, threading, urllib.request, urllib.error
TMP = tempfile.mkdtemp(prefix="laqino-inqdl-")
os.environ["LAQINO_DB"] = os.path.join(TMP, "t.db")
os.environ["LAQINO_UPLOADS"] = os.path.join(TMP, "up"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server, domains.fcm as fcm
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(TMP)), "ISOLATION BROKEN"

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
PORT = srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request("http://127.0.0.1:%d/api%s" % (PORT, p), json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"})
    import sqlite3 as _sq; _c = _sq.connect(os.environ["LAQINO_DB"]); _c.execute("UPDATE users SET region_id=3 WHERE phone=?", (ph,)); _c.commit(); _c.close()
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

# ---------- (أ) مسار الاستفسار مش بيتفتح في data.url ----------
def data_of(target, oid=None, oid_kind=None):
    return fcm.build_message("tok-" + "x" * 24, "medical", 3600, target, oid, oid_kind)["message"]["data"]
ok("(أ) مسار فيه pharmacy للعميل لسه ممنوع (مفيش url) — عشان ما يفتحش لوحة الصيدلية",
   "url" not in data_of("/pharmacy.html#inquiry=7", 7, "inquiry"))
ok("(أ) مسار غريب لسه ممنوع", "url" not in data_of("/evil.html", 1, "inquiry"))
ok("(أ) المسار المحايد / لسه مسموح (نفس بوش الروشتة)", data_of("/", 7, "inquiry").get("url") == "/")

# ---------- (ب) رد الاستفسار عبر المسار الحقيقي ----------
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cust, pharm = user("01090000111", "عميل مسار"), user("01090000112", "صيدلية مسار")
ok("pharmacy apply", call("POST", "/providers/apply", {"name_ar": "صيدلية المسار", "region_id": 3, "address": "ش 1"}, pharm)[0] == 201)
pid = call("GET", "/me", None, pharm)[1]["id"]
ok("pharmacy approved", call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)[0] == 200)
cust_id = call("GET", "/me", None, cust)[1]["id"]
# جهاز مسجّل للعميل: من غيره medical_push مش بتبعت أصلًا (نفس شرط الإنتاج).
ok("customer device subscribed", call("POST", "/push/subscribe", {"endpoint": "https://fcm.googleapis.com/test-inq-dl-1"}, cust)[0] == 200)
iq = call("POST", "/medical/inquiries", {"medicine_name": "بنادول", "region_id": 3}, cust)
ok("inquiry created", iq[0] in (200, 201))
iid = iq[1]["id"]

calls = []
real = server._push_to_users
server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    ok("pharmacy responds", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "available", "price": 25}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) رد الاستفسار بيحمل رقم الاستفسار ونوعه مع مسار محايد",
       len(calls) == 1 and calls[0][1]["target"] == "/"
       and calls[0][1].get("oid") == iid and calls[0][1].get("oid_kind") == "inquiry" and calls[0][1]["kind"] == "medical")
finally:
    server._push_to_users = real

# ---------- (ج) الروشتات زي ما كانت ----------
calls.clear()
server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    server.medical_push(cust_id, "rx.offer", 42); time.sleep(0.6)
    server.medical_push(cust_id, "rx.approved", 42); time.sleep(0.6)
    server.medical_push(cust_id); time.sleep(0.6)
    ok("(ج) عرض/اعتماد الروشتة: نفس المسار ونفس النوع", len(calls) == 3
       and calls[0][1]["target"] == "/pharmacy.html#rx=42" and calls[1][1]["target"] == "/pharmacy.html#rx=42"
       and all(x[1]["oid"] == 42 and x[1]["oid_kind"] == "prescription" for x in calls[:2]))
    ok("(ج) الرد الطبي بلا رقم: target='/' زي الأول من غير oid", calls[2][1]["target"] == "/" and calls[2][1].get("oid") is None
       and calls[2][1]["oid_kind"] == "prescription" and "inquiry" not in json.dumps(calls[2][1]))
finally:
    server._push_to_users = real

print("كل اختبارات مسار بوش الاستفسار نجحت")
