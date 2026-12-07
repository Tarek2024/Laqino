import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك (7 ديسمبر 2026): «عايز أكشن في مشكلة» — الأدمن يعيد فتح روشتة محدش قبلها.
POST /api/admin/prescriptions/<id>/reopen-and-forward يشتغل حتى مع rx_claim_mode=1، يصفّر العداد،
يقفل العروض/الحجوزات القديمة بلا حذف، يفلتر الصيدليات المؤهلة، ويسجّل في audit_log.
قاعدة بيانات SQLite مؤقتة حقيقية؛ يستدعي rx.handle مباشرة (نفس المسارات التي يستخدمها الخادم)."""
import json, os, tempfile, time

DB = tempfile.mktemp(prefix="laqino-reopen-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-reopen-up-")
import server
rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time())
c = server.db()


class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)


def call(user, method, path, body=None):
    cc = server.db()
    try:
        h = H(body); handled = rx.handle(h, cc, user, method, path, {})
        assert handled, path
        return h.out
    finally:
        cc.close()


ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or exit(1))
q1 = lambda sql, *a: c.execute(sql, a).fetchone()[0]


def last_audit_detail():
    row = c.execute("SELECT detail FROM audit_log WHERE action='prescription.reopen_and_forward' ORDER BY id DESC LIMIT 1").fetchone()
    try: return json.loads(row[0]) if row and row[0] else {}
    except Exception: return {}


region = int((c.execute("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1").fetchone()
              or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())["id"])
admin_id = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()["id"]
ADMIN = {"id": admin_id, "role": "admin"}


def add_user(phone, name, role, region_id):
    salt = "ab" * 8
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                     (phone, name, server.hp("password1", salt), salt, role, region_id, now)).lastrowid


def add_pharmacy(phone, name, enabled):
    uid = add_user(phone, name, "medical_provider", region)
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled,is_open) VALUES(?,?,'pharmacy',?,?,'approved',?,?,1)",
              (uid, name, region, "عنوان", now, enabled))
    return uid


cust = add_user("01099990001", "عميل", "customer", region)
CUST = {"id": cust, "role": "customer"}
pa = add_pharmacy("01099990002", "صيدلية أ", 1)   # معتمدة + التوزيع مفعّل
pb = add_pharmacy("01099990003", "صيدلية ب", 1)   # معتمدة + التوزيع مفعّل
pc = add_pharmacy("01099990004", "صيدلية ج", 0)   # معتمدة بس التوزيع مقفول
PA = {"id": pa, "role": "medical_provider"}

# وضع الحجز مفعّل + توزيع تلقائي + منطقة الروشتة داخل مناطق التوزيع
for k, v in (("rx_claim_mode", "1"), ("rx_routing_mode", "automatic"), ("rx_distribution_mode", "auto"),
             ("rx_distribution_regions", json.dumps([region])), ("rx_claim_timeout_minutes", "10"),
             ("rx_total_timeout_minutes", "60")):
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))
c.commit()
ok("rx_claim_mode=1 (وضع الحجز اللي كان بيمنع أي تدخل يدوي)", rx._setting(c, "rx_claim_mode", 0) == 1)

old = now - 5 * 3600  # روشتة عمرها 5 ساعات: المهلة الكلية (60 دقيقة) خلصت من زمان
fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (cust, "rx%d.png" % old, "image/png", 1, old)).lastrowid
rxid = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'','pending',?,'rx')", (cust, region, fid, old)).lastrowid
# الحالة المعلّقة الحقيقية: حجز نشط انتهى وقته + عرض مفتوح + محاولات قديمة (لازم تفضل كتاريخ، بلا حذف)
c.execute("INSERT INTO rx_claims(prescription_id,provider_id,claimed_at,expires_at,released_at,status) VALUES(?,?,?,?,NULL,'active')", (rxid, pa, old, old + 600))
c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'open')", (rxid, pa, old))
c.execute("INSERT INTO rx_claim_attempts VALUES(?,?,?,'claimed')", (rxid, pa, old))
c.execute("INSERT INTO rx_claim_attempts VALUES(?,?,?,'declined')", (rxid, pb, old))
c.commit()
ok("قبل التدخل: search_state=ended_none (روشتة ميتة، محدش هيقبلها)", rx.search_state(c, rxid, now) == "ended_none")

before_money = (q1("SELECT COALESCE(SUM(amount),0) FROM wallet_entries"),
                q1("SELECT COALESCE(SUM(amount),0) FROM wallet_adjustments"),
                q1("SELECT COALESCE(SUM(commission),0) FROM delivery_orders"))

# ---- 1) صلاحيات: الأدمن بس
ok("customer cannot call it (403)", call(CUST, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pa]})[0] == 403)
ok("anonymous cannot call it (401)", call(None, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pa]})[0] == 401)
ok("unknown prescription (404)", call(ADMIN, "POST", "/api/admin/prescriptions/999999/reopen-and-forward", {"provider_ids": [pa]})[0] == 404)

# ---- 2) فلترة الصيدليات: distribution_enabled=0 مش بتاخد التحويل
st, out = call(ADMIN, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pc]})
ok("pharmacy with distribution_enabled=0 is refused (400): %s" % (out,), st == 400 and q1("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND provider_id=?", rxid, pc) == 0)

# ---- 3) التدخل نفسه: يشتغل في وضع الحجز
t0 = int(time.time())
st, out = call(ADMIN, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pa]})
ok("reopen-and-forward works while rx_claim_mode=1 (added=%s)" % (out.get("added") if isinstance(out, dict) else out,), st == 200 and out.get("added") == 1)
ok("counter reset: prescriptions.created_at = now", q1("SELECT created_at FROM prescriptions WHERE id=?", rxid) >= t0)
ok("search is active again: search_state=searching", rx.search_state(c, rxid, int(time.time())) == "searching")
ok("old claim closed as expired with released_at, no active claim left",
   q1("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", rxid) == 0
   and q1("SELECT status FROM rx_claims WHERE prescription_id=? AND provider_id=?", rxid, pa) == "expired"
   and q1("SELECT released_at FROM rx_claims WHERE prescription_id=? AND provider_id=?", rxid, pa) is not None)
ok("old open offer closed then re-offered (same row, no DELETE) — audit says closed_claims=%s closed_offers=%s" % (last_audit_detail().get("closed_claims"), last_audit_detail().get("closed_offers")),
   last_audit_detail().get("closed_claims") == 1 and last_audit_detail().get("closed_offers") == 1
   and q1("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", rxid, pa) == "open"
   and q1("SELECT offered_at FROM rx_offers WHERE prescription_id=? AND provider_id=?", rxid, pa) >= t0
   and q1("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", rxid) == 1)
ok("customer got a new-offer notification", q1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.reopened' AND ref_id=?", cust, rxid) >= 1)
ok("audit_log row names the admin, the operation and the pharmacies",
   q1("SELECT COUNT(*) FROM audit_log WHERE action='prescription.reopen_and_forward' AND actor_id=? AND target=?", admin_id, str(rxid)) >= 1
   and pa in last_audit_detail().get("provider_ids", []))

# ---- 4) الصيدلية بتقبل العرض فعلًا بعد إعادة الفتح (مش 200 وخلاص)
st, acc = call(PA, "POST", "/api/provider/prescriptions/%d/accept" % rxid)
ok("pharmacy accepts the new offer after reopen (code=%s)" % st, st == 200)
ok("active claim belongs to that pharmacy again", q1("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", rxid) == pa)
ok("the 60-minute counter really restarted (accept passed although the prescription is 5h old)",
   int(time.time()) - q1("SELECT created_at FROM prescriptions WHERE id=?", rxid) < 3600 and int(time.time()) - old > 3600)

# ---- 5) added=0 يبقى فشل مش نجاح
st, out = call(ADMIN, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pb]})
ok("first forward to b: added=1", st == 200 and out.get("added") == 1)
st, out = call(ADMIN, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"provider_ids": [pb]})
ok("second identical call: added=0 → error not success (code=%s)" % st, st == 400 and q1("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND provider_id=? AND state='open'", rxid, pb) == 1)

# ---- 6) auto:true بيحترم distribution_enabled
st, out = call(ADMIN, "POST", "/api/admin/prescriptions/%d/reopen-and-forward" % rxid, {"auto": True})
ok("auto:true targets only eligible pharmacies (a,b — not c with distribution_enabled=0): %s" % (out,), st == 200 and out.get("providers") == 2)
ok("distribution_enabled=0 pharmacy got neither offer nor access",
   q1("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND provider_id=?", rxid, pc) == 0
   and q1("SELECT COUNT(*) FROM prescription_access WHERE prescription_id=? AND provider_id=?", rxid, pc) == 0)

# ---- 7) مفيش أي أثر على الفلوس/المحفظة
after_money = (q1("SELECT COALESCE(SUM(amount),0) FROM wallet_entries"),
               q1("SELECT COALESCE(SUM(amount),0) FROM wallet_adjustments"),
               q1("SELECT COALESCE(SUM(commission),0) FROM delivery_orders"))
ok("no wallet/commission change before vs after %s" % (after_money,), before_money == after_money)

# ---- 8) الواجهة في لوحة الإدارة
ad = open(os.path.join(_R, "static", "js", "admin.js"), encoding="utf8").read()
ok("admin UI: reopen button + eligible list + confirm text wired",
   all(x in ad for x in ("reopen-and-forward", "window.rfReopen", "window.rfAuto", "إعادة بحث وتحويل",
                         "p.distribution_enabled", "مفتوح الآن", "العداد (مدة البحث الكلية) هيبدأ من جديد")))

print("ALL REOPEN-AND-FORWARD TESTS PASSED")
