import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""D-05: اعتذار صيدلية حاملة حجز — POST /api/provider/prescriptions/<id>/release-claim.
الحجز بيتحرر فورًا (بدل استناه المهلة) والطلب بيتحوّل للصيدلية اللي بعدها بنفس مسار انتهاء المهلة.
قاعدة بيانات SQLite مؤقتة حقيقية؛ يستدعي rx.handle مباشرة (نفس المسار اللي بيستخدمه الخادم)."""
import os, tempfile, time

DB = tempfile.mktemp(prefix="laqino-rxrelease-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rxrelease-up-")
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
    finally: cc.close()


region = int((c.execute("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1").fetchone() or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())["id"])


def add_user(phone, name, role):
    salt = "ab" * 8
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)", (phone, name, server.hp("password1", salt), salt, role, region, now)).lastrowid


admin_id = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()["id"]
ADMIN = {"id": admin_id, "role": "admin"}
cust = add_user("01090530000", "عميل", "customer"); CUST = {"id": cust, "role": "customer"}
P = []
for i in range(4):
    pid = add_user("0109054%04d" % (i + 1), "ص%d" % i, "medical_provider")
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (pid, "صيدلية %d" % i, region, "ع", now))
    P.append(pid)
U = lambda pid: {"id": pid, "role": "medical_provider"}


def new_rx():
    fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (cust, "f%d.png" % time.time_ns(), "image/png", 1, now)).lastrowid
    r = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'','pending',?,'rx')", (cust, region, fid, now - 60)).lastrowid
    c.commit(); return r


q1 = lambda sql, *a: c.execute(sql, a).fetchone()[0]

c.commit()  # مايفضلش قفل كتابة مفتوح على القاعدة قبل نداء المسار (النداء بيفتح اتصال تاني)
assert call(ADMIN, "POST", "/api/admin/rx/distribution-mode", {"mode": "auto"})[0] == 200
r = new_rx()
assert rx.auto_forward(c, r) == 1

# ---- 1) صيدلية تقبل العرض فتحصل على الحجز
assert call(U(P[0]), "POST", "/api/provider/prescriptions/%d/accept" % r)[0] == 200
assert q1("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", r) == P[0]
assert {x[0] for x in c.execute("SELECT provider_id FROM prescription_access WHERE prescription_id=?", (r,))} == {P[0]}
print("PASS الحجز النشط مع الصيدلية الأولى")

# ---- 2) الاعتذار يحرر الحجز فورًا ويسجّل المحاولة ويرجّع العرض لباقي الصيدليات
code, out = call(U(P[0]), "POST", "/api/provider/prescriptions/%d/release-claim" % r)
assert code == 200 and out["ok"] is True, (code, out)
assert out["next_provider"] is True, out
assert q1("SELECT status FROM rx_claims WHERE prescription_id=? AND provider_id=?", r, P[0]) == "released"
assert q1("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", r) == 0
assert q1("SELECT COUNT(*) FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", r, P[0]) == 1, "محاولة الصيدلية مسجّلة فالطلب مايترجّعش ليها"
assert q1("SELECT COUNT(*) FROM audit_log WHERE action='rx.claim_released' AND target=?", str(r)) == 1, "الاعتذار مسجّل في سجل التدقيق"
assert P[0] not in {x[0] for x in c.execute("SELECT provider_id FROM prescription_access WHERE prescription_id=?", (r,))}, "الصيدلية اللي اعتذرت مايفضلش عندها وصول"
open_offers = {x[0] for x in c.execute("SELECT provider_id FROM rx_offers WHERE prescription_id=? AND state='open'", (r,))}
assert P[0] not in open_offers and open_offers == set(P[1:]), open_offers
assert q1("SELECT COUNT(*) FROM notifications WHERE kind='rx.no_pharmacy' AND ref_id=?", r) == 0, "مافيش إشعار «تعذّر الاستكمال» وفيه صيدليات لسه"
print("PASS الاعتذار حرّر الحجز في نفس اللحظة، والطلب اتعرض على الصيدليات التانية")

# ---- 3) اعتذار تاني من نفس الصيدلية = 409، وصيدلية تانية تقدر تقبل
assert call(U(P[0]), "POST", "/api/provider/prescriptions/%d/release-claim" % r)[0] == 409
assert call(U(P[1]), "POST", "/api/provider/prescriptions/%d/accept" % r)[0] == 200
assert q1("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", r) == P[1]
print("PASS الاعتذار المكرر مرفوض، والصيدلية اللي بعدها قبِلت الحجز")

# ---- 4) الاعتذار بعد الرد مرفوض: الرد نفسه هو الموقف (وضع الاعتماد اليدوي: الرد لسه معلّق والحجز لسه نشط)
items = [{"name": "بنادول", "qty": 1, "unit_price": 10, "item_status": "available"}]
assert call(U(P[1]), "POST", "/api/provider/prescriptions/%d/quote" % r, {"items": items, "confirm_all": True})[0] == 200
assert q1("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", r) == 0, "الرد الكامل بيقفل الحجز"
code, out = call(U(P[1]), "POST", "/api/provider/prescriptions/%d/release-claim" % r)
assert code == 409, (code, out)
print("PASS بعد الرد الكامل مفيش حجز نشط والاعتذار مرفوض (409)")

c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('rx_manual_review','1')"); c.commit()
r3 = new_rx(); assert rx.auto_forward(c, r3) == 1
assert call(U(P[2]), "POST", "/api/provider/prescriptions/%d/accept" % r3)[0] == 200
assert call(U(P[2]), "POST", "/api/provider/prescriptions/%d/quote" % r3, {"items": items, "confirm_all": True})[0] == 200
assert q1("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", r3) == 1, "الرد المعلّق بيسيب الحجز"
code, out = call(U(P[2]), "POST", "/api/provider/prescriptions/%d/release-claim" % r3)
assert code == 409 and "ردّيت" in out["error"], (code, out)
print("PASS الرد المعلّق: الاعتذار مرفوض برسالة واضحة (عدّل تسعيرتك بدل الاعتذار)")
c.execute("DELETE FROM settings WHERE key='rx_manual_review'"); c.commit()

# ---- 5) من غير حجز: 409، وغير الصيدلية المعتمدة: 403، وغير المسجل: 401
r2 = new_rx(); rx.auto_forward(c, r2)
assert call(U(P[3]), "POST", "/api/provider/prescriptions/%d/release-claim" % r2)[0] == 409
assert call(CUST, "POST", "/api/provider/prescriptions/%d/release-claim" % r2)[0] == 403
assert call(None, "POST", "/api/provider/prescriptions/%d/release-claim" % r2)[0] == 401
print("PASS حدود الحماية: بلا حجز 409، حساب مش صيدلية 403، بلا تسجيل 401")

# ---- 6) رد جزئي معتمد: الصيدلية الحاملة اعتذرت → اللي بعدها تاخد الأصناف الناقصة بس
r4 = new_rx(); assert rx.auto_forward(c, r4) == 1
assert call(U(P[0]), "POST", "/api/provider/prescriptions/%d/accept" % r4)[0] == 200
scope = [{"name": "بنادول", "qty": 2}]
rx._set_requested_items(c, r4, P[0], scope, now); c.commit()
scope_now = lambda pid: [(x["name"], int(x["qty"])) for x in (rx.requested_items_fn(c, r4, pid) or [])]
want = [("بنادول", 2)]
assert scope_now(P[0]) == want, scope_now(P[0])
code, out = call(U(P[0]), "POST", "/api/provider/prescriptions/%d/release-claim" % r4)
assert code == 200 and out["next_provider"] is True, (code, out)
assert scope_now(P[1]) == want, (
    "الصيدلية اللي بعدها لازم تاخد الأصناف الناقصة بس، مش الروشتة كاملة", scope_now(P[1]))
# نطاق الصيدلية المعتذرة بيفضل متسجل (أثر للتدقيق) — بيتقرأ بس لما تكون هي الحاملة النشطة.
assert q1("SELECT outcome FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", r4, P[0]) == "released", "outcome المحاولة بقى released (التقارير تشوف الاعتذار)"
print("PASS الاعتذار بعد رد جزئي: اللي بعدها بتاخد الأصناف الناقصة بس، والمحاولة مسجّلة released")

# ---- 7) monitor_row: حالات الصيدليات القديمة زي ما هي، وreleased زي expired
r5 = new_rx(); assert rx.auto_forward(c, r5) == 1
assert call(U(P[0]), "POST", "/api/provider/prescriptions/%d/accept" % r5)[0] == 200
slot = lambda pid: next(x for x in rx.monitor_row(c, r5)["pharmacies"] if x["provider_id"] == pid)
assert slot(P[0])["state"] == "reserved", slot(P[0])
print("PASS monitor_row: حجز نشط = reserved")
c.execute("UPDATE rx_claims SET status='expired' WHERE prescription_id=? AND provider_id=?", (r5, P[0])); c.commit()
assert slot(P[0])["state"] == "claim_expired", slot(P[0])
print("PASS monitor_row: حجز منتهي بالمهلة = claim_expired")
c.execute("UPDATE rx_claims SET status='released' WHERE prescription_id=? AND provider_id=?", (r5, P[0])); c.commit()
assert slot(P[0])["state"] == "claim_expired", slot(P[0])
print("PASS monitor_row: حجز متحرر باعتذار = claim_expired (زي المنتهي بالمهلة)")
c.execute("UPDATE rx_claim_attempts SET outcome='declined' WHERE prescription_id=? AND provider_id=?", (r5, P[0])); c.commit()
assert slot(P[0])["state"] == "declined", slot(P[0])
print("PASS monitor_row: محاولة مرفوضة = declined")
print("ALL PASS release-claim (D-05)")
