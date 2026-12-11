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

def ok(n, cond, extra=None):
    print(("PASS " if cond else "FAIL ") + n + ("" if cond or extra is None else "  <%s>" % (extra,)))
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
    # قرار 8 ديسمبر 2026: /medical/inquiries بياخد منطقة السائل نفسه — كل حساب في الفيكستشر له منطقة (3).
    import sqlite3 as _sq; _c = _sq.connect(os.environ["LAQINO_DB"]); _c.execute("UPDATE users SET region_id=3 WHERE phone=?", (ph,)); _c.commit(); _c.close()
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cust, pharm, pharm2 = user("01090000011", "عميل بوش"), user("01090000012", "صيدلية بوش"), user("01090000013", "صيدلية بوش 2")
# قرار 8 ديسمبر 2026: /medical/inquiries بياخد منطقة السائل نفسه — العميل لازم منطقة.
import sqlite3 as _sq; _c = _sq.connect(os.environ["LAQINO_DB"]); _c.execute("UPDATE users SET region_id=3 WHERE phone=?", ("01090000011",)); _c.commit(); _c.close()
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
    # 11 ديسمبر 2026: البوش بقى بيحمل رقم الاستفسار ومساره عشان العميل يفتح الرد نفسه مش شاشة الإشعارات.
    ok("(أ) رد الصيدلية بيبعت بوش واحد للعميل وبيحمل رقم الاستفسار (kind=medical, oid_kind=inquiry)",
       len(calls) == 1 and calls[0][0] == [cust_id] and calls[0][1]["kind"] == "medical"
       and calls[0][1]["target"] == "/"
       and calls[0][1].get("oid") == iid and calls[0][1].get("oid_kind") == "inquiry")
    ok("(أ) البوش ما بيروحش للصيدلية نفسها", all(u != pid for u, _ in calls))

    # 11 ديسمبر 2026 (مراجعة عمرو): الفحص اللي فوق بيقف عند حدود _push_to_users، فمش شايف إن
    # build_message كان بيرمي oid_kind='inquiry' قبل ما يتبعت لـFCM. الفحص ده على الـpayload نفسه.
    import domains.fcm as _fcm
    _msg = _fcm.build_message("tok", "medical", 3600, "/", iid, "inquiry")["message"]["data"]
    ok("(أ) الـpayload الفعلي فيه oid و oid_kind=inquiry (التطبيق بيوجّه بيه)",
       _msg.get("oid") == str(iid) and _msg.get("oid_kind") == "inquiry", _msg)
    for _k in ("cart", "delivery", "prescription"):
        _m2 = _fcm.build_message("tok", "medical", 3600, "/", iid, _k)["message"]["data"]
        ok("(أ) oid_kind=%s لسه بيتبعت زي ما هو" % _k, _m2.get("oid_kind") == _k, _m2)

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

# ---------- 7) الملاحظة بس (نفس الحالة والسعر): تتحدث، ومفيش بوش ----------
iqn = call("POST", "/medical/inquiries", {"medicine_name": "بروفين", "region_id": 3}, cust)[1]["id"]
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    ok("first response on the new inquiry", call("POST", "/provider/inquiries/%d/respond" % iqn, {"status": "available", "price": 30}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("أول رد = بوش واحد", len(calls) == 1)
    calls.clear()
    ok("note-only save accepted", call("POST", "/provider/inquiries/%d/respond" % iqn, {"status": "available", "price": 30, "note": "العلبة 20 قرص"}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) الملاحظة بس مش تغيير حقيقي: مفيش بوش", calls == [])
    c = server.db()
    try: row = c.execute("SELECT note,status,price FROM inquiry_responses WHERE inquiry_id=? AND provider_id=?", (iqn, pid)).fetchone()
    finally: c.close()
    ok("الملاحظة اتحدثت فعلًا (سلوك الـUPSERT القديم محفوظ)", row["note"] == "العلبة 20 قرص" and row["status"] == "available" and row["price"] == 30)
finally:
    server._push_to_users = real

# ---------- 8) رد بعد انتهاء مدة الاستفسار: مرفوض وبلا بوش ----------
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    iq2 = call("POST", "/medical/inquiries", {"medicine_name": "أوجمنتين", "region_id": 3}, cust)[1]["id"]
    c = server.db()
    try: c.execute("UPDATE medicine_inquiries SET created_at=? WHERE id=?", (int(time.time()) - 40 * 3600, iq2)); c.commit()
    finally: c.close()
    ok("respond on an expired inquiry -> 404", call("POST", "/provider/inquiries/%d/respond" % iq2, {"status": "available", "price": 12}, pharm)[0] == 404)
    time.sleep(0.9)
    ok("مفيش بوش لاستفسار منتهي", calls == [])
finally:
    server._push_to_users = real

# ---------- 9) رد متزامن: طلبان في نفس اللحظة على نفس الاستفسار = بوش واحد (٤ جولات) ----------
# القرار في respond() بيطلع من نفس جملة الـUPSERT (DO UPDATE ... WHERE + rowcount)، فمهما تداخل الطلبان
# واحد بس بيشوف rowcount=1. كل جولة: استفسار جديد + طلبان متزامنان بـBarrier، والمطلوب 200 للاتنين وبوش
# واحد للجولة. أربع جولات بتدي فرص تداخل كفاية إن أي كسر للذرّية يبان.
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
ROUNDS = 4
try:
    results, iqs = [], []
    for _ in range(ROUNDS):
        iq = call("POST", "/medical/inquiries", {"medicine_name": "كتافلام", "region_id": 3}, cust)[1]["id"]; iqs.append(iq)
        res = []; bar = threading.Barrier(2)
        def _respond(iq=iq, bar=bar, res=res):
            bar.wait(10)
            res.append(call("POST", "/provider/inquiries/%d/respond" % iq, {"status": "available", "price": 18}, pharm)[0])
        th = [threading.Thread(target=_respond) for _ in range(2)]
        [t.start() for t in th]; [t.join(15) for t in th]
        results.append(sorted(res))
        call("POST", "/medical/inquiries/%d/cancel" % iq, {}, cust)  # نقفل الاستفسار عشان حد الاستفسارات المفتوحة
    time.sleep(1.5)
    ok("كل الطلبات المتزامنة رجعت 200 (٤ جولات × ٢ طلب، مفيش 500 ولا 409)", all(r == [200, 200] for r in results))
    ok("(ب) ٤ جولات رد متزامن = ٤ بوش بالظبط (واحد لكل جولة)", len(calls) == ROUNDS)
    c = server.db()
    try:
        rows = sum(c.execute("SELECT COUNT(*) FROM inquiry_responses WHERE inquiry_id=? AND provider_id=?", (i, pid)).fetchone()[0] for i in iqs)
    finally:
        c.close()
    ok("صف رد واحد لكل استفسار", rows == ROUNDS)
finally:
    server._push_to_users = real

# ---------- 9ب) إثبات ذرّية القرار على مستوى قاعدة البيانات ----------
# الاختبار اللي فوق (طلبين HTTP متزامنين) بيثبت السلوك لكنه مش حساس لكسر الذرّية: لو رجّعنا القرار لقراءة
# سابقة (prev ثم UPSERT) بيفضل ينجح لأن الطلبين بيتسلسلوا بسرعة. الإثبات الحقيقي إن شكل الجملة نفسه ذرّي:
# خيطان على اتصالين مستقلين بيحاولوا نفس الرد في نفس اللحظة، ولازم واحد بس يشوف rowcount=1.
RACE_SQL = ("INSERT INTO inquiry_responses(inquiry_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,?,?) "
            "ON CONFLICT(inquiry_id,provider_id) DO UPDATE SET status=excluded.status,price=excluded.price,note=excluded.note,updated_at=excluded.updated_at "
            "WHERE inquiry_responses.status IS NOT excluded.status OR inquiry_responses.price IS NOT excluded.price")
c = server.db()
try:
    iq_race = c.execute("INSERT INTO medicine_inquiries(customer_id,region_id,medicine_name,note,status,created_at) VALUES(?,?,?,?,?,?)",
                        (cust_id, 3, "اختبار ذرّية", None, "open", int(time.time()))).lastrowid
    c.commit()
finally:
    c.close()
bar2 = threading.Barrier(2); counts = []
def _race():
    cc = server.db()
    try:
        bar2.wait(10)
        counts.append(cc.execute(RACE_SQL, (iq_race, pid, "available", 21, "", int(time.time()))).rowcount)
        cc.commit()
    finally:
        cc.close()
th = [threading.Thread(target=_race) for _ in range(2)]
[t.start() for t in th]; [t.join(20) for t in th]
ok("(ب) خيطان متزامنان على نفس الرد: واحد بس بيشوف تغيير حقيقي (rowcount=1) والتاني صفر", sorted(counts) == [0, 1])
_src = open(os.path.join(HERE, "server.py"), encoding="utf-8").read()
ok("respond() بيستخدم شكل الجملة الذرّي (شرط DO UPDATE ... WHERE موجود في السيرفر)",
   "ON CONFLICT(inquiry_id,provider_id) DO UPDATE" in _src
   and "WHERE inquiry_responses.status IS NOT excluded.status OR inquiry_responses.price IS NOT excluded.price" in _src)

# ---------- 10) عميل بلا اشتراك push: الرد بينجح ومفيش محاولة إرسال ----------
cust2 = user("01090000014", "عميل بلا اشتراك")
iq4 = call("POST", "/medical/inquiries", {"medicine_name": "فولتارين", "region_id": 3}, cust2)[1]["id"]
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    ok("respond for a customer with no push subscription -> 200", call("POST", "/provider/inquiries/%d/respond" % iq4, {"status": "available", "price": 9}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("مفيش محاولة إرسال لعميل من غير جهاز مسجل", calls == [])
finally:
    server._push_to_users = real

# ---------- 11) فشل البوش ----------
# (أ) فشل متزامن: medical_push نفسه (أو بدء الخيط) بيرمي — ده اللي البوابة في respond() بتلقطه:
#     الرد بيتحفظ، 200 بترجع، والفشل بيتسجل في error_log.
def _boom(*a, **k): raise RuntimeError("push blew up")
real_mp = server.medical_push
server.medical_push = _boom
try:
    ok("(أ) medical_push بيرمي (فشل متزامن): الرد يرجع 200 (الصيدلية ما تشوفش 500 وتعيّد)",
       call("POST", "/provider/inquiries/%d/respond" % iq4, {"status": "available", "price": 11}, pharm)[0] == 200)
finally:
    server.medical_push = real_mp
c = server.db()
try:
    saved = c.execute("SELECT price FROM inquiry_responses WHERE inquiry_id=? AND provider_id=?", (iq4, pid)).fetchone()
    logged = c.execute("SELECT COUNT(*) FROM error_log WHERE message LIKE '%inquiry push failed%'").fetchone()[0]
finally:
    c.close()
ok("(أ) الرد الجديد اتحفظ رغم الفشل المتزامن", saved is not None and saved["price"] == 11)
ok("(أ) الفشل المتزامن اتسجل في error_log", logged >= 1)

# (ب) فشل الإرسال جوه خيط medical_push: بيتلقط جوّه medical_push وبيتطبع على stderr، مش بيرجع للعميل
#     ومش بيوصل error_log. اللي بنثبته: الرد بيتحفظ، 200 بترجع، ومفيش صف error_log جديد — سلوك موجود بالتصميم.
def _send_boom(*a, **k): raise RuntimeError("web push blew up")
real_send = server._push_to_users; server._push_to_users = _send_boom
try:
    ok("(ب) فشل الإرسال جوه الخيط: الرد يرجع 200", call("POST", "/provider/inquiries/%d/respond" % iq4, {"status": "available", "price": 13}, pharm)[0] == 200)
    time.sleep(0.9)
finally:
    server._push_to_users = real_send
c = server.db()
try:
    saved = c.execute("SELECT price FROM inquiry_responses WHERE inquiry_id=? AND provider_id=?", (iq4, pid)).fetchone()
    logged = c.execute("SELECT COUNT(*) FROM error_log WHERE message LIKE '%inquiry push failed%'").fetchone()[0]
finally:
    c.close()
ok("(ب) الرد الجديد اتحفظ", saved is not None and saved["price"] == 13)
ok("(ب) فشل الإرسال جوه الخيط ما بيوصلش error_log (بيتطبع على stderr بس — فجوة معروفة)", logged == 1)

# ---------- 12) تغيير الحالة لوحده لنفس الصيدلية (available → unavailable) = بوش واحد ----------
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    ok("status change accepted", call("POST", "/provider/inquiries/%d/respond" % iqn, {"status": "unavailable"}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) تغيير الحالة لوحده (available → unavailable) = بوش واحد", len(calls) == 1 and calls[0][0] == [cust_id])
    ok("same new status again accepted", call("POST", "/provider/inquiries/%d/respond" % iqn, {"status": "unavailable"}, pharm)[0] == 200)
    time.sleep(0.9)
    ok("(ب) تكرار نفس الحالة الجديدة = مفيش بوش تاني", len(calls) == 1)
finally:
    server._push_to_users = real

srv.shutdown(); srv.server_close()
print("ALL INQUIRY RESPONSE PUSH TESTS PASSED")
