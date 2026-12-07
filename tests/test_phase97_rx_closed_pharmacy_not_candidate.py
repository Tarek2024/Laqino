import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""عيب 7 ديسمبر 2026: صيدلية قافلة (providers.is_open=0) كانت لسه بتدخل مرشحة لاستقبال عروض الروشتات.

الإصلاح: شرط is_open=1 في استعلامات مرشحي التوزيع في rx.py فقط (بلا أي لمس لمنطق التوزيع التلقائي
ولا الاعتماد ولا الأجرة ولا الدليفري). الاختبار يتحقق إن:
  1) _claim_candidates ما بترجعش الصيدلية المقفولة وبترجع المفتوحة زي ما هي،
  2) _distribution_eligible (قائمة «المؤهلة» في شاشة الإدارة) ما بترجعهاش برضه،
  3) auto_forward ما بيعملش عرض ولا حجز للصيدلية المقفولة،
  4) الشرط بيقرأ الحالة الحالية: لما الصيدلية تتفتح بتظهر، ولما تتقفل بتختفي.
قاعدة بيانات SQLite مؤقتة حقيقية؛ بنستدعي rx مباشرة (نفس المسارات اللي بيستخدمها الخادم)."""
import os, tempfile, time

DB = tempfile.mktemp(prefix="laqino-rx-closed-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rx-closed-up-")

import server

rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time())
c = server.db()


def check(cond, name):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        raise SystemExit(1)


def setting(key, value):
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (key, value))


try:
    region_row = (c.execute("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1").fetchone()
                  or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())
    check(region_row is not None, "منطقة متاحة في قاعدة الاختبار")
    region = int(region_row["id"])

    # وضع البث التلقائي + نظام الحجز = نفس مسار المرشحين اللي بيتعرض عليهم الروشتة في الإنتاج
    setting("rx_distribution_mode", "auto")
    setting("rx_claim_mode", "1")
    setting("rx_claim_timeout_minutes", "10")
    setting("rx_total_timeout_minutes", "60")

    customer = c.execute(
        "INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
        ("01097000001", "عميل اختبار", server.hp("password1", "abababababababab"), "abababababababab", "customer", region, now)
    ).lastrowid

    def add_pharmacy(idx, is_open):
        pid = c.execute(
            "INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
            ("0109710000%d" % idx, "صيدلية %d" % idx, server.hp("password1", "cdcdcdcdcdcdcdcd"), "cdcdcdcdcdcdcdcd", "medical_provider", region, now)
        ).lastrowid
        c.execute(
            "INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled,is_open) "
            "VALUES(?,?,'pharmacy',?,?,'approved',?,1,?)",
            (pid, "صيدلية %d" % idx, region, "عنوان", now, is_open)
        )
        return pid

    open_ids = [add_pharmacy(i, 1) for i in range(1, 4)]
    closed_id = add_pharmacy(9, 0)

    file_id = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                        (customer, "rx-closed-test.png", "image/png", 1, now)).lastrowid
    rx_id = c.execute(
        "INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,?,'pending',?,'rx')",
        (customer, region, file_id, "اختبار الصيدلية المقفولة", now - 60)
    ).lastrowid
    c.commit()

    # 1) قائمة المرشحين للتوزيع
    cands = rx._claim_candidates(c, rx_id)
    check(closed_id not in cands, "الصيدلية المقفولة مش في مرشحي التوزيع")
    check(set(open_ids) <= set(cands), "الصيدليات المفتوحة لسه في المرشحين زي ما هي")

    # 2) قائمة «المؤهلة» اللي شاشة الإدارة بتستخدمها للتحويل التلقائي
    eligible = rx._distribution_eligible(c, region)
    check(closed_id not in eligible, "الصيدلية المقفولة مش في قائمة المؤهلة للتوزيع")
    check(set(open_ids) <= set(eligible), "الصيدليات المفتوحة لسه في قائمة المؤهلة")

    # 4) الشرط بيقرأ الحالة الحالية مش لحظة الإنشاء
    c.execute("UPDATE providers SET is_open=1 WHERE user_id=?", (closed_id,))
    c.execute("UPDATE providers SET is_open=0 WHERE user_id=?", (open_ids[2],))
    c.commit()
    cands2 = rx._claim_candidates(c, rx_id)
    check(closed_id in cands2, "لما الصيدلية تتفتح بترجع مرشحة")
    check(open_ids[2] not in cands2, "ولما التانية تتقفل بتخرج من المرشحين")
    c.execute("UPDATE providers SET is_open=0 WHERE user_id=?", (closed_id,))
    c.execute("UPDATE providers SET is_open=1 WHERE user_id=?", (open_ids[2],))
    c.commit()

    # 3) التوزيع الفعلي: مفيش عرض ولا حجز للصيدلية المقفولة
    rx.auto_forward(c, rx_id)
    c.commit()
    offered = {int(r[0]) for r in c.execute("SELECT provider_id FROM rx_offers WHERE prescription_id=?", (rx_id,))}
    claimed = {int(r[0]) for r in c.execute("SELECT provider_id FROM rx_claims WHERE prescription_id=?", (rx_id,))}
    attempted = {int(r[0]) for r in c.execute("SELECT provider_id FROM rx_claim_attempts WHERE prescription_id=?", (rx_id,))}
    check(closed_id not in offered, "مفيش عرض روشتة اتعمل للصيدلية المقفولة")
    check(closed_id not in claimed, "مفيش حجز اتعمل للصيدلية المقفولة")
    check(closed_id not in attempted, "مفيش محاولة عرض اتحسبت للصيدلية المقفولة")
    check(bool(offered | claimed), "التوزيع لسه شغال على الصيدليات المفتوحة")

    print("ALL PASS test_phase97_rx_closed_pharmacy_not_candidate")
finally:
    try:
        c.close()
    except Exception:
        pass
