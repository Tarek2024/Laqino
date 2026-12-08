import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""مسار الصيدلية: (1) الرد الكامل يصرّح إنه كامل ومفيش «ابعت الناقص لصيدلية تانية»، (2) إشعار طلب التوصيل للصيدلية
يحمل نوع يعرفه التطبيق + رقم الطلب + الشاشة الصح، (3) إشعار الروشتة الجديدة للصيدلية يحمل رقم الروشتة ونوعها،
(4) بعد رد الصيدلية حالة العميل ما تفضلش «بنستنى الرد»."""
import json, os, sys, tempfile, time, sqlite3
DB = tempfile.mktemp(prefix="laqino-phreply-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-phreply-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server, fcm
rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time())
c = server.db()
def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n, flush=True)
    if not cond: sys.exit(1)
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)
def call(user, method, path, body=None):
    c.commit()  # ما نسيبش معاملة مفتوحة على الاتصال الرئيسي (SQLite يقفل قاعدة البيانات)
    cc = server.db()
    try:
        h = H(body); handled = rx.handle(h, cc, user, method, path, {})
        assert handled, path
        return h.out
    finally: cc.close()
region = int((c.execute("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1").fetchone() or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())["id"])
def add_user(phone, name, role):
    salt = "ab" * 8
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)", (phone, name, server.hp("password1", salt), salt, role, region, now)).lastrowid
admin_id = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()["id"]
ADMIN = {"id": admin_id, "role": "admin"}
cust = add_user("01090770000", "عميل", "customer"); CUST = {"id": cust, "role": "customer"}
P = []
for i in range(2):
    pid = add_user("0109077%04d" % (i + 1), "ص%d" % i, "medical_provider")
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (pid, "صيدلية %d" % i, region, "ع", now))
    P.append(pid)
U = lambda pid: {"id": pid, "role": "medical_provider"}
def new_rx():
    fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (cust, "f%d.png" % time.time_ns(), "image/png", 1, now)).lastrowid
    r = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'','pending',?,'rx')", (cust, region, fid, now - 60)).lastrowid
    c.commit(); return r
it = lambda n, st: {"name": n, "qty": 1, "unit_price": 10 if st == "available" else None, "item_status": st}
partial = [it("بنادول", "available"), it("فولتارين", "unavailable")]
full = [it("بنادول", "available"), it("فولتارين", "available")]
call(ADMIN, "POST", "/api/admin/rx/distribution-mode", {"mode": "auto"})
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('rx_claim_mode','1')"); c.commit()

r = new_rx(); rx.auto_forward(c, r); c.commit()
code, det0 = call(CUST, "GET", "/api/medical/prescriptions/%d/quotes" % r)
ok("قبل الرد: awaiting_reply=True وhas_reply=False (stage=%s)" % det0.get("stage"), det0.get("awaiting_reply") is True and det0.get("has_reply") is False)

assert call(U(P[0]), "POST", "/api/provider/prescriptions/%d/accept" % r)[0] == 200
st_full, q_full = call(U(P[0]), "POST", "/api/provider/prescriptions/%d/quote" % r, {"items": full, "send_mode": "full"})
ok("رد كامل: status=%s" % q_full.get("status"), st_full == 200 and q_full.get("status") == "available")
ok("رد كامل: complete=True", q_full.get("complete") is True)
ok("رد كامل: can_search_missing=False (مفيش خيار «ابعت الناقص لصيدلية تانية»)", q_full.get("can_search_missing") is False)
ok("رد كامل: missing_items=[]", q_full.get("missing_items") == [])
ok("رد كامل: partial=False", q_full.get("partial") is False)
# ملاحظة: بعد الرد الكامل الحجز بيتقفل والصلاحية بتتسحب، فـGET للرد بترجع 404 (سلوك قديم مقصود) — بنفحص حقول شاشة الصيدلية على رد جزئي.


code, det1 = call(CUST, "GET", "/api/medical/prescriptions/%d/quotes" % r)
ok("بعد الرد الكامل: stage=%s (مش at_pharmacies/بنستنى الرد)" % det1.get("stage"), det1.get("stage") in ("quoted", "completed"))
ok("بعد الرد الكامل: has_reply=True وawaiting_reply=False", det1.get("has_reply") is True and det1.get("awaiting_reply") is False)
ok("الرد ظاهر للعميل بالكامل", any(x.get("complete") for x in (det1.get("quotes") or [])))

r2 = new_rx(); rx.auto_forward(c, r2); c.commit()
assert call(U(P[1]), "POST", "/api/provider/prescriptions/%d/accept" % r2)[0] == 200
st_p, q_p = call(U(P[1]), "POST", "/api/provider/prescriptions/%d/quote" % r2, {"items": partial, "send_mode": "partial"})
ok("رد ناقص: complete=False وcan_search_missing=True", st_p == 200 and q_p.get("complete") is False and q_p.get("can_search_missing") is True)
ok("رد ناقص: missing_items=%s" % (q_p.get("missing_items"),), "فولتارين" in (q_p.get("missing_items") or []))

ok("/provider يتحوّل لمسار يعرفه التطبيق", fcm.build_message("t", "order_update", 60, "/provider")["message"]["data"].get("url") == "/pharmacy.html")
m = fcm.build_message("t", "order_update", 60, "/pharmacy.html", oid=42, oid_kind="delivery")["message"]
ok("إشعار طلب التوصيل: kind + oid + oid_kind + url", m["data"] == {"kind": "order_update", "url": "/pharmacy.html", "oid": "42", "oid_kind": "delivery"})
ok("إشعار طلب التوصيل نصه للصيدلية مش نص المندوب", m["notification"]["body"] == fcm.TEXTS["order_update"] and fcm.TEXTS["order_update"] != fcm.TEXTS["order"])
captured = {}
orig = fcm.send
def fake_send(c, uids, ttl=300, kind="order", target=None, oid=None, oid_kind=None):
    captured.update({"uids": list(uids), "kind": kind, "target": target, "oid": oid, "oid_kind": oid_kind}); return len(uids)
fcm.send = fake_send
try:
    server._push_to_users(c, [P[0]], 60, kind="order_update", target="/pharmacy.html", oid=42, oid_kind="delivery")
finally:
    fcm.send = orig
ok("مسار الإرسال بيحمل kind=order_update + oid=42 + oid_kind=delivery", captured.get("kind") == "order_update" and captured.get("oid") == 42 and captured.get("oid_kind") == "delivery" and captured.get("uids") == [P[0]])

c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES('tok-ph1',?,'android',?,?)", (P[0], now, now)); c.commit()
captured.clear(); fcm.send = fake_send
try:
    server.medical_push(P[0], "rx.offer", 99)
    time.sleep(1.2)
finally:
    fcm.send = orig
ok("إشعار روشتة جديد للصيدلية بيتبعت FCM فعلًا وهدفه يفتح الروشتة نفسها: %s" % captured, captured.get("kind") == "medical" and captured.get("target") == "/pharmacy.html#rx=99" and captured.get("oid") == 99 and captured.get("oid_kind") == "prescription")  # قرار المالك 7 ديسمبر 2026: هدف الإشعار بقى /pharmacy.html#rx=<id>
m2 = fcm.build_message("t", "medical", 60, "/pharmacy.html", oid=99, oid_kind="prescription")["message"]
ok("إشعار الروشتة: kind + oid + oid_kind + الشاشة", m2["data"] == {"kind": "medical", "url": "/pharmacy.html", "oid": "99", "oid_kind": "prescription"})
print("كل اختبارات مسار الصيدلية نجحت", flush=True)
