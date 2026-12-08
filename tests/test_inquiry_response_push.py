import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ١ (8 ديسمبر 2026): رد الصيدلية على استفسار دواء ما كانش بيوقّظ جهاز العميل.
المسار /api/provider/inquiries/<id>/respond كان بيكتب صف في inquiry_responses وبس؛ الإشعار الداخلي بيتكتب من trigger
في notif.py (kind='medical.inquiry')، لكن مفيش أي بوش. التست بيثبت:
(أ) رد الصيدلية بيبعت بوش واحد للعميل على نفس مسار البوش الموجود (kind='medical'، target='/' — مش مسار جديد)،
(ب) الرد المتكرر بنفس الحالة والسعر مش بيبعت بوش تاني، وتغيير حقيقي (السعر/الحالة) بيبعت واحد،
(ج) الإشعار الداخلي زي ما هو (نفس النوع/الرابط/المرجع، صف واحد لكل تغيير — مفيش صف إشعار زيادة من البوش)،
(د) /api/push/state بيرجّع العدد اللي sw.js بيبني عليه تنبيه «تحديث طبي»، وبنفس مفاتيح الرد القديمة."""
import os, sys, json, time, tempfile, threading, urllib.request, urllib.error
TMP = tempfile.mkdtemp(prefix="laqino-inqpush-")
os.environ["LAQINO_DB"] = os.path.join(TMP, "t.db")
os.environ["LAQINO_UPLOADS"] = os.path.join(TMP, "up"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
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
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cust, pharm, pharm2 = user("01090000011", "عميل بوش"), user("01090000012", "صيدلية بوش"), user("01090000013", "صيدلية بوش 2")
ok("pharmacy apply", call("POST", "/providers/apply", {"name_ar": "صيدلية البوش", "region_id": 3, "address": "ش 1"}, pharm)[0] == 201)
ok("pharmacy apply 2", call("POST", "/providers/apply", {"name_ar": "صيدلية البوش 2", "region_id": 3, "address": "ش 2"}, pharm2)[0] == 201)
pid, pid2 = call("GET", "/me", None, pharm)[1]["id"], call("GET", "/me", None, pharm2)[1]["id"]
ok("pharmacies approved", call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)[0] == 200
   and call("POST", "/admin/providers/%d/review" % pid2, {"status": "approved"}, at)[0] == 200)
cust_id = call("GET", "/me", None, cust)[1]["id"]
EP = "https://fcm.googleapis.com/test-inquiry-push-1"
ok("customer device subscribed", call("POST", "/push/subscribe", {"endpoint": EP}, cust)[0] == 200)

# ---------- 1) الرد على استفسار: بوش واحد للعميل ----------
iq = call("POST", "/medical/inquiries", {"medicine_name": "بنادول", "region_id": 3}, cust)
ok("inquiry created", iq[0] in (200, 201) and iq[1]["status"] == "waiting")
iid = iq[1]["id"]

calls = []
real = server._push_to_users
server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    ok("pharmacy responds", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "available", "price": 25}, pharm)[0] == 200)
    time.sleep(0.9)  # medical_push يوقّظ في خيط بعد 0.25 ثانية
    ok("(أ) رد الصيدلية بيبعت بوش واحد للعميل على مسار البوش الموجود (kind=medical, target=/)",
       len(calls) == 1 and calls[0][0] == [cust_id] and calls[0][1]["kind"] == "medical" and calls[0][1]["target"] == "/"
       and calls[0][1].get("oid") is None)
    ok("(أ) البوش ما بيروحش للصيدلية نفسها", all(u != pid for u, _ in calls))

    # ---------- 2) الرد المتكرر بنفس الحالة والسعر: مفيش بوش تاني ----------
    ok("identical re-respond accepted", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "available", "price": 25}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) الرد المتكرر بنفس الحالة والسعر مش بيبعت بوش تاني", len(calls) == 1)

    # ---------- 3) تغيير حقيقي (السعر): بوش واحد جديد ----------
    ok("price change accepted", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "available", "price": 30}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) تغيير حقيقي في الرد بيبعت بوش واحد جديد", len(calls) == 2 and calls[1][0] == [cust_id])

    # ---------- 4) صيدلية تانية: بوش واحد ليها هي كمان، ومش بتكرر بوش الصيدلية الأولى ----------
    ok("second pharmacy responds", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "unavailable"}, pharm2)[0] == 200)
    time.sleep(0.9)
    ok("رد صيدلية تانية = بوش واحد إضافي للعميل", len(calls) == 3 and calls[2][0] == [cust_id])
    ok("same pharmacy re-respond still silent", (call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "unavailable"}, pharm2),
                                                 time.sleep(0.9), len(calls))[2] == 3)
finally:
    server._push_to_users = real

# ---------- 5) الإشعار الداخلي زي ما هو ----------
c = server.db()
try:
    rows = [dict(r) for r in c.execute("SELECT kind,title,body,link,ref_type,ref_id,read_at FROM notifications WHERE user_id=? ORDER BY id", (cust_id,))]
finally:
    c.close()
ok("(ج) صف واحد لكل تغيير حقيقي، بنفس النوع والرابط والمرجع (مفيش صف إشعار زيادة من البوش)",
   len(rows) == 3 and all(r["kind"] == "medical.inquiry" and r["link"] == "medical" and r["ref_type"] == "inquiry" and r["ref_id"] == iid for r in rows))
ok("(ج) نصوص الإشعار زي ما هي (متوفر / غير متوفر + اسم الصيدلية + السعر)",
   "متوفر" in rows[0]["title"] and "صيدلية البوش" in rows[0]["body"] and "25" in rows[0]["body"]
   and "30" in rows[1]["body"] and "غير متوفر" in rows[2]["title"])

# ---------- 6) /api/push/state: العدد اللي sw.js بيبني عليه تنبيه «تحديث طبي» ----------
st = call("POST", "/push/state", {"endpoint": EP})[1]
ok("(د) push state بيعدّ إشعارات الرد الطبي عشان sw.js يعرض «تحديث طبي» مش «لا توجد طلبات متاحة الآن»", st["medical"] == 3, )
ok("(د) نفس مفاتيح الرد القديمة بالحرف (مفيش مفتاح جديد ولا بيانات)", set(st) == {"pending", "chat", "medical", "orders", "courier", "rx_url"}, )
ok("(د) endpoint مجهول لسه أصفار", call("POST", "/push/state", {"endpoint": "https://fcm.googleapis.com/nobody-inq"})[1]
   == {"pending": 0, "chat": 0, "medical": 0, "orders": 0, "courier": False, "rx_url": None})

# ---------- 7) القراءة مش بتولّد بوش، والاستفسار المقفول ما بيقبلش رد ----------
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    call("GET", "/medical/inquiries", None, cust)
    call("POST", "/medical/inquiries/%d/cancel" % iid, {}, cust)
    ok("closed inquiry rejects a late respond", call("POST", "/provider/inquiries/%d/respond" % iid, {"status": "available", "price": 40}, pharm)[0] == 404)
    time.sleep(0.9)
    ok("مفيش بوش من قراءة الاستفسارات ولا من رد مرفوض", calls == [])
finally:
    server._push_to_users = real

srv.shutdown(); srv.server_close()
print("ALL INQUIRY RESPONSE PUSH TESTS PASSED")
