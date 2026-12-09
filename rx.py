# لاقينو — سعّر روشتتك (المرحلة 3). وحدة مستقلة بنمط notif.py/products.py: لا تستورد server.py.
# تبني فوق التدفق القائم (prescriptions / prescription_access / prescription_responses / medical_delivery_links) دون تغيير جداوله.
# الجديد:
#   صيدلية:   GET|POST /api/provider/prescriptions/<id>/quote   (تسعيرة ببنود: اسم + كمية + سعر الوحدة + متوفر؟)
#   عميل:     GET /api/medical/prescriptions/<id>/quotes          (مقارنة الأسعار، الأرخص أولًا)
#             POST /api/medical/prescriptions/<id>/close          (إغلاق الروشتة وسحب صلاحية الصيدليات غير المرتبطة بطلب توصيل)
#   إدارة:    POST /api/admin/prescriptions/<id>/forward-many     {provider_ids:[..]} أو {auto:true} (صيدليات المنطقة المعتمدة)
#             GET|POST /api/admin/rx/auto-forward                 {enabled} — تحويل تلقائي عند رفع الروشتة (افتراضيًا مغلق: قرار الإدارة)
# السعر الإجمالي يُكتب في prescription_responses.price كما كان، فيبقى طلب التوصيل والإشعارات القائمة تعمل بلا تعديل.
# لا تُرجع أي رقم هاتف أبدًا. توسعة إضافية آمنة: حالات الأصناف وجداول الأصناف المتوقعة ونطاق الحجز.
# الخطوة 4 (الروشتات):
#   • صور متعددة (حتى MAX_IMAGES): جدول rx_images؛ prescriptions.file_id يبقى الصورة الأولى (غلاف) فلا ينكسر أي كود قديم.
#   • اعتماد الإدارة للردود: عمود prescription_responses.review (pending|approved|rejected). الردود القديمة تُعتمد مرة واحدة عند الترحيل،
#     وأي إدخال/تعديل جديد يجعلها pending بـtrigger (فيغطي مسار الرد القديم /respond ومسار التسعيرة). العميل لا يرى ولا يطلب توصيلًا من رد غير معتمد.
#   • من استلم ومن فتح ومن رد: جدول rx_seen + GET /api/admin/rx/tracking (إدارة) وحقل pharmacies في /quotes (عميل، أسماء بلا هواتف).
#   • مرحلة الطلب stage: review → at_pharmacies → quoted → closed (تُحسب ولا تُخزَّن، فلا تعارض مع CHECK على prescriptions.status).
#   إدارة: GET /api/admin/rx/responses?review=pending|rejected|approved ، POST /api/admin/rx/responses/<rx>/<provider>/review {decision:approve|reject, reason}
import re, json, time, sqlite3
import gsearch

MAX_ITEMS, MAX_QTY, MAX_UNIT, MAX_TOTAL, MAX_AUTO, MAX_MANY = 30, 99, 100_000, 1_000_000, 8, 10
MAX_IMAGES = 5  # صور الروشتة الواحدة؛ الحد لكل طلب وليس إجماليًا لكل عميل
push_hook = None  # injected by server.py; best-effort generic push, no medical details
EXPIRE_DAYS_DEFAULT = 14  # روشتة أقدم من ذلك لا تقبل تسعيرات جديدة (settings.rx_expire_days اختياري)
STOCK_FRESH_HOURS_DEFAULT = 24  # نفس مفتاح server.py: stock_fresh_hours
SCHEMA = """
CREATE TABLE IF NOT EXISTS rx_quote_items(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id),
 line_no INTEGER NOT NULL, name TEXT NOT NULL, qty INTEGER NOT NULL DEFAULT 1, unit_price REAL, available INTEGER NOT NULL DEFAULT 1,
 PRIMARY KEY(prescription_id,provider_id,line_no));
CREATE TABLE IF NOT EXISTS rx_quote_item_status(prescription_id INTEGER NOT NULL, provider_id INTEGER NOT NULL, line_no INTEGER NOT NULL,
 item_status TEXT NOT NULL CHECK(item_status IN('available','unavailable','needs_confirmation')),
 PRIMARY KEY(prescription_id,provider_id,line_no),
 FOREIGN KEY(prescription_id,provider_id,line_no) REFERENCES rx_quote_items(prescription_id,provider_id,line_no) ON DELETE CASCADE);
CREATE TABLE IF NOT EXISTS rx_prescription_items(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), line_no INTEGER NOT NULL, name TEXT NOT NULL, qty INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL, PRIMARY KEY(prescription_id,line_no));
CREATE TABLE IF NOT EXISTS rx_claim_items(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), line_no INTEGER NOT NULL, name TEXT NOT NULL, qty INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL, PRIMARY KEY(prescription_id,provider_id,line_no));
CREATE TABLE IF NOT EXISTS rx_images(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), file_id INTEGER NOT NULL UNIQUE REFERENCES files(id), pos INTEGER NOT NULL, PRIMARY KEY(prescription_id,pos));
CREATE TABLE IF NOT EXISTS rx_seen(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), seen_at INTEGER NOT NULL, PRIMARY KEY(prescription_id,provider_id));
CREATE TABLE IF NOT EXISTS rx_claims(id INTEGER PRIMARY KEY, prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), claimed_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, released_at INTEGER, status TEXT NOT NULL CHECK(status IN('active','expired','released','completed')));
CREATE UNIQUE INDEX IF NOT EXISTS ux_rx_claim_active ON rx_claims(prescription_id) WHERE status='active';
CREATE INDEX IF NOT EXISTS ix_rx_claim_provider ON rx_claims(provider_id,status,expires_at);
CREATE TABLE IF NOT EXISTS rx_claim_attempts(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), attempted_at INTEGER NOT NULL, outcome TEXT NOT NULL, PRIMARY KEY(prescription_id,provider_id));
CREATE TABLE IF NOT EXISTS rx_search_links(parent_prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), child_prescription_id INTEGER NOT NULL UNIQUE REFERENCES prescriptions(id), search_kind TEXT NOT NULL CHECK(search_kind IN ('typed_items','item_photo')), created_at INTEGER NOT NULL, PRIMARY KEY(parent_prescription_id,child_prescription_id));
CREATE INDEX IF NOT EXISTS ix_rx_search_parent ON rx_search_links(parent_prescription_id,created_at);
CREATE TABLE IF NOT EXISTS rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), offered_at INTEGER NOT NULL, state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired','withdrawn','admin_direct')), PRIMARY KEY(prescription_id,provider_id));
CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id);
CREATE TABLE IF NOT EXISTS rx_partial_accepts(prescription_id INTEGER PRIMARY KEY REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), accepted_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS rx_direct(prescription_id INTEGER PRIMARY KEY REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), set_by INTEGER, set_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_rx_direct_provider ON rx_direct(provider_id);
"""


# المرحلة 54: الرد يُعتمد تلقائيًا فور وصوله (الكود في POST /api/provider/prescriptions/<id>)؛ الـtrigger يضعه pending أولًا، ولا يُشعِر الإدارة إلا إذا فُعِّل مفتاح الرجوع rx_manual_review.
# أي إدخال أو تعديل على رد الصيدلية يعيده «بانتظار الاعتماد» ويُشعِر الإدارة (في وضع الاعتماد اليدوي فقط). تحديث review نفسه لا يطلق الـtrigger (يخص أعمدة الرد فقط).
# البادئة ntf_ مقصودة: notif.uninstall() يحذف كل ntf_* مع جدول notifications فلا يبقى trigger يشير لجدول غير موجود.
# والعمود DEFAULT 'pending' (مغلق افتراضيًا): لو غاب الـtrigger لأي سبب يبقى الرد الجديد غير ظاهر للعميل حتى تعتمده الإدارة.
_TRIGGERS = (
    "DROP TRIGGER IF EXISTS ntf_rxresp_ins", "DROP TRIGGER IF EXISTS ntf_rxresp_upd",
    """CREATE TRIGGER ntf_rxresp_ins AFTER INSERT ON prescription_responses BEGIN
 UPDATE prescription_responses SET review='pending',review_reason=NULL,reviewed_at=NULL,reviewed_by=NULL WHERE prescription_id=NEW.prescription_id AND provider_id=NEW.provider_id;
 INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) SELECT id,'admin.rx_response','رد صيدلية على روشتة بانتظار الاعتماد','روشتة #'||NEW.prescription_id,'admin:rx','prescription',NEW.prescription_id,strftime('%s','now') FROM users WHERE role IN('admin','staff') AND COALESCE((SELECT value FROM settings WHERE key='rx_manual_review'),'0')='1';
END""",
    """CREATE TRIGGER ntf_rxresp_upd AFTER UPDATE OF status,price,note,updated_at ON prescription_responses BEGIN
 UPDATE prescription_responses SET review='pending',review_reason=NULL,reviewed_at=NULL,reviewed_by=NULL WHERE prescription_id=NEW.prescription_id AND provider_id=NEW.provider_id;
 INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) SELECT id,'admin.rx_response','رد صيدلية على روشتة بانتظار الاعتماد (تعديل)','روشتة #'||NEW.prescription_id,'admin:rx','prescription',NEW.prescription_id,strftime('%s','now') FROM users WHERE role IN('admin','staff') AND COALESCE((SELECT value FROM settings WHERE key='rx_manual_review'),'0')='1';
END""")


OFFER_COLUMNS = ("prescription_id", "provider_id", "offered_at", "state")
OFFER_DEFAULTS = {"state": "'expired'"}  # بقايا أقدم من عمود state: العرض انتهى زمنه (قرار المالك 8 ديسمبر 2026: expired مش open — عروض قديمة ما ترجعش تبان شغالة)
OFFERS_DDL = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), "
              "offered_at INTEGER NOT NULL, state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired','withdrawn','admin_direct')), PRIMARY KEY(prescription_id,provider_id))")


def _migrate_offer_states(c):
    """م89: توسيع CHECK بتاع rx_offers بحالتين إداريتين (withdrawn / admin_direct). SQLite مابيسمحش بتعديل CHECK،
    فإعادة بناء مرة واحدة فقط لو الـCHECK الحالي ما فيهوش القيمتين، مع نسخ الصفوف بالأعمدة بالاسم. آمنة للتكرار.

    عيب 8 ديسمبر 2026 (500: no such table: main.rx_offers_old): الـRENAME الافتراضي في SQLite (3.25+) بيعيد كتابة
    أجسام الـtriggers/views اللي بتشاور على الجدول، فـntf_rx_access (notif.py) بقى بيقرأ من rx_offers_old وبعد
    الـDROP أي INSERT في prescription_access بيرمي «no such table». الحل اتنقل لمكان واحد: core.rebuild.rebuild_table
    (legacy_alter_table + معاملة واحدة + rollback + تنظيف البقايا) — ونفس الدالة بتخدم order_offers في server.py."""
    row = c.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='rx_offers'").fetchone()
    if not row or not row[0]: return
    if "'withdrawn'" in row[0] and "'admin_direct'" in row[0]:
        if c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name IN('rx_offers_old','rx_offers_legacy')").fetchone():
            if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
            merge_leftover_safe(c, "rx_offers", OFFER_COLUMNS, OFFER_DEFAULTS)
        return
    rebuild_table(c, "rx_offers", OFFERS_DDL, OFFER_COLUMNS, defaults=OFFER_DEFAULTS)
    c.execute("CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id)")
    c.commit()


def install(c):
    c.executescript(SCHEMA)
    _migrate_offer_states(c)
    # Keep the legacy rx_quote_items column count unchanged so the previous application version can be restored safely.
    c.execute("INSERT OR IGNORE INTO rx_quote_item_status(prescription_id,provider_id,line_no,item_status) SELECT prescription_id,provider_id,line_no,CASE WHEN available=1 THEN 'available' ELSE 'unavailable' END FROM rx_quote_items")
    have = [r[1] for r in c.execute("PRAGMA table_info(prescription_responses)")]
    # الردود الموجودة قبل الخطوة 4 تبقى ظاهرة للعميل (تُعتمد عند الترحيل): لا نحجب بيانات قائمة بأثر رجعي.
    first = "review" not in have
    for col, ddl in (("review", "TEXT NOT NULL DEFAULT 'pending'"), ("review_reason", "TEXT"), ("reviewed_at", "INTEGER"), ("reviewed_by", "INTEGER")):
        if col not in have: c.execute("ALTER TABLE prescription_responses ADD COLUMN %s %s" % (col, ddl))
    if first: c.execute("UPDATE prescription_responses SET review='approved'")  # مرة واحدة عند الترحيل
    c.execute("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)")  # الـtrigger يقرأ rx_manual_review منه (نفس تعريف server.py)
    c.execute("CREATE TABLE IF NOT EXISTS rx_completed(prescription_id INTEGER PRIMARY KEY REFERENCES prescriptions(id), provider_id INTEGER NOT NULL, completed_at INTEGER NOT NULL)")  # المرحلة 55: الروشتة اكتمل ردها (بحث مقفول)
    for t in _TRIGGERS: c.execute(t)
    c.commit()


def _push_notification(user_id, kind, rx_id=None):
    """Push only the notification kind + the prescription NUMBER (قرار المالك: التطبيق يفتح الروشتة نفسها من الإشعار).
    لا أسماء أدوية ولا أسعار ولا بيانات عميل — الرقم وحده. الـhook القديم بمَعاملين يفضل شغّال (توافق خلفي)."""
    if not str(kind or '').startswith('rx.') or not callable(push_hook): return
    try:
        try: push_hook(int(user_id), str(kind), int(rx_id))  # الشكل الجديد: (user, kind, prescription_id)
        except TypeError: push_hook(int(user_id), str(kind))  # hook قديم بمَعاملين
    except Exception as e:
        import sys; sys.stderr.write("rx push hook failed: %r\n" % (e,))


def _notify(c, user_id, kind, title, body, link, rx_id):
    """أي خطأ هنا لا يُفشل العملية الأصلية."""
    try:
        cur = c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)", (user_id, kind, title, body, link, "prescription", rx_id, int(time.time())))
        if cur.rowcount: _push_notification(user_id, kind, rx_id)
    except Exception as e:
        import sys; sys.stderr.write("rx notify failed: %r\n" % (e,))


from core.helpers import contains_phone_number as _phone_in  # restructure D4
from core.rebuild import rebuild_table, merge_leftover_safe  # إعادة بناء جدول بأمان (فئة عيب 8 ديسمبر 2026)


def images_of(c, rx_id):
    """معرّفات صور الروشتة بالترتيب. روشتة قديمة بلا rx_images = صورتها الوحيدة file_id."""
    ids = [r[0] for r in c.execute("SELECT file_id FROM rx_images WHERE prescription_id=? ORDER BY pos", (rx_id,))]
    if ids: return ids
    r = c.execute("SELECT file_id FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    return [r[0]] if r and r[0] else []


def set_images(c, rx_id, file_ids):
    """يكتب الصور (الأولى = الغلاف prescriptions.file_id). لا commit."""
    c.execute("DELETE FROM rx_images WHERE prescription_id=?", (rx_id,))
    c.executemany("INSERT INTO rx_images VALUES(?,?,?)", [(rx_id, f, i) for i, f in enumerate(file_ids, 1)])
    c.execute("UPDATE prescriptions SET file_id=? WHERE id=?", (file_ids[0] if file_ids else None, rx_id))


def remove_image(c, file_id):
    """يُستدعى قبل حذف ملف: يرجع True إن عولج (الصورة من روشتة فيها صور أخرى فلا تُغلق)، False إن لم تكن في rx_images أو كانت الوحيدة."""
    r = c.execute("SELECT prescription_id FROM rx_images WHERE file_id=?", (file_id,)).fetchone()
    if not r: return False
    rid = r[0]; rest = [f for f in images_of(c, rid) if f != file_id]
    c.execute("DELETE FROM rx_images WHERE file_id=?", (file_id,))
    if not rest: return False
    c.execute("DELETE FROM rx_images WHERE prescription_id=?", (rid,))
    c.executemany("INSERT INTO rx_images VALUES(?,?,?)", [(rid, f, i) for i, f in enumerate(rest, 1)])
    c.execute("UPDATE prescriptions SET file_id=? WHERE id=?", (rest[0], rid))
    return True


def mark_seen_by_file(c, user_id, file_id):
    """صيدلية فتحت صورة روشتة مخوَّلة بها = «اطّلعت». لا يفشل أبدًا."""
    try:
        c.execute("INSERT OR IGNORE INTO rx_seen SELECT p.id,a.provider_id,? FROM prescription_access a JOIN prescriptions p ON p.id=a.prescription_id "
                  "WHERE a.provider_id=? AND (p.file_id=? OR ? IN (SELECT file_id FROM rx_images WHERE prescription_id=p.id))", (int(time.time()), user_id, file_id, file_id))
    except Exception: pass


def _ensure_completed(c):
    """الجدول بيتعمل مرة واحدة في rx.install وقت الإقلاع (سطر 106). ممنوع DDL على مسار الطلب —
    قفل DDL في core/guarded_sqlite.py بيرفض أي CREATE/DROP/ALTER من اتصال عادي (8 ديسمبر 2026)."""
    return bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='rx_completed'").fetchone())


def is_completed(c, rx_id):
    """المرحلة 55: الروشتة اكتمل ردها وقُفل بحثها (لا توزيع جديد). الطلب نفسه يبقى غير مغلق ليستطيع العميل طلب التوصيل."""
    if not _ensure_completed(c):
        # قاعدة قديمة بلا rx_completed: دليل الاكتمال الموجود أصلًا هو حجز بحالة completed لنفس الروشتة
        return bool(c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='completed' LIMIT 1", (rx_id,)).fetchone())
    return bool(c.execute("SELECT 1 FROM rx_completed WHERE prescription_id=?", (rx_id,)).fetchone())


def _completed_at(c, rx_id):
    if not _ensure_completed(c): return None
    r = c.execute("SELECT completed_at FROM rx_completed WHERE prescription_id=?", (rx_id,)).fetchone()
    return r[0] if r else None


def mark_completed(c, rx_id, provider_id, now=None):
    """يقفل البحث للروشتة: يُنهي الحجز النشط، يُغلق أي عروض مفتوحة، ويسحب الصلاحية من باقي الصيدليات (عدا من لها طلب توصيل).
    يرجع True لو هذه أول مرة. آمن عند التكرار."""
    now = int(now or time.time())
    has_tbl = _ensure_completed(c)  # قاعدة قديمة بلا الجدول = مش مكتمل، مش استثناء (مفيش DDL على مسار الطلب)
    if has_tbl and c.execute("SELECT 1 FROM rx_completed WHERE prescription_id=?", (rx_id,)).fetchone(): return False
    if has_tbl:
        c.execute("INSERT OR IGNORE INTO rx_completed(prescription_id,provider_id,completed_at) VALUES(?,?,?)", (rx_id, int(provider_id), now))
    c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
    try: c.execute("UPDATE rx_offers SET state='taken' WHERE prescription_id=? AND state='open'", (rx_id,))
    except sqlite3.OperationalError: pass  # قواعد بيانات قديمة بلا جدول العروض
    c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, int(provider_id)))
    c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id!=? AND provider_id NOT IN (" + _keep_delivery_access_sql() + ")", (rx_id, int(provider_id), rx_id))
    try: c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(NULL,'rx.completed',?,?,?)", (str(rx_id), json.dumps({"provider_id": int(provider_id)}), now))
    except Exception: pass
    # بحث النواقص الفرعي: لو اكتملت به الروشتة الأصلية يُقفل الأصل أيضًا.
    try: parents = c.execute("SELECT parent_prescription_id FROM rx_search_links WHERE child_prescription_id=?", (rx_id,)).fetchall()
    except sqlite3.OperationalError: parents = []
    for (parent,) in parents:
        if aggregate_status(c, parent) == "complete": mark_completed(c, parent, provider_id, now)
    return True


def open_prescription_count(c, customer_id):
    """عدد الروشتات المفتوحة للعميل (لحد الإساءة): المغلقة والمكتملة لا تُحتسب."""
    _ensure_completed(c)
    if not _ensure_completed(c):
        return c.execute("SELECT COUNT(*) FROM prescriptions WHERE customer_id=? AND status!='closed'", (customer_id,)).fetchone()[0]
    return c.execute("SELECT COUNT(*) FROM prescriptions WHERE customer_id=? AND status!='closed' AND id NOT IN (SELECT prescription_id FROM rx_completed)", (customer_id,)).fetchone()[0]


def stage_of(c, rx_id, status):
    if status == "closed": return "closed"
    if status == "pending": return "review"
    if is_completed(c, rx_id): return "completed"
    n = c.execute("SELECT COUNT(*) FROM prescription_responses WHERE prescription_id=? AND review='approved'", (rx_id,)).fetchone()[0]
    return "quoted" if n else "at_pharmacies"


def tracking(c, rx_id):
    """لكل صيدلية خوّلتها الإدارة: استلمت (دائمًا) ← اطّلعت (seen_at) ← ردّت (status/review). بلا هواتف."""
    out = []
    for r in c.execute("SELECT a.provider_id,COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,s.seen_at,x.status resp_status,x.price,x.review,x.review_reason,x.updated_at FROM prescription_access a JOIN providers p ON p.user_id=a.provider_id "
                       "LEFT JOIN rx_seen s ON s.prescription_id=a.prescription_id AND s.provider_id=a.provider_id LEFT JOIN prescription_responses x ON x.prescription_id=a.prescription_id AND x.provider_id=a.provider_id "
                       "WHERE a.prescription_id=? ORDER BY p.name_ar", (rx_id,)):
        out.append(dict(r))
    return out


def _setting(c, key, default):
    r = c.execute("SELECT value FROM settings WHERE key=?", (key,)).fetchone()
    try: return float(r["value"]) if r else float(default)
    except (TypeError, ValueError): return float(default)


def _setting_str(c, key, default=""):
    r = c.execute("SELECT value FROM settings WHERE key=?", (key,)).fetchone()
    return str(r[0]) if r and r[0] is not None else default


def distribution_mode(c):
    """الوضع المحفوظ في قاعدة البيانات: auto (بث لكل الصيدليات المؤهلة + حجز عند القبول) أو manual (الإدارة تحوّل). الافتراضي manual."""
    return "auto" if _setting_str(c, "rx_distribution_mode", "manual") == "auto" else "manual"


def _broadcast_on(c):
    """البث المتزامن يعمل فقط في الوضع التلقائي مع تفعيل نظام الحجز؛ غير ذلك يبقى السلوك السابق كما هو."""
    return distribution_mode(c) == "auto" and _setting(c, "rx_claim_mode", 0) == 1


def rx_pin(c, rx_id, pins=None):
    """صيدلية التوجيه المباشر للروشتة (rx_direct) أو None. pins = خريطة محمّلة مسبقًا لتفادي N+1 في اللستات."""
    if pins is not None: return pins.get(int(rx_id))
    r = c.execute("SELECT provider_id FROM rx_direct WHERE prescription_id=?", (int(rx_id),)).fetchone()
    return int(r[0]) if r else None


def pins_map(c, rx_ids=None):
    """خريطة {prescription_id: provider_id} باستعلام واحد — للستات والقوايم (ممنوع استعلام لكل صف)."""
    if rx_ids is None:
        return {int(r[0]): int(r[1]) for r in c.execute("SELECT prescription_id,provider_id FROM rx_direct")}
    ids = sorted({int(x) for x in rx_ids})
    if not ids: return {}
    q = ",".join("?" * len(ids))
    return {int(r[0]): int(r[1]) for r in c.execute("SELECT prescription_id,provider_id FROM rx_direct WHERE prescription_id IN (%s)" % q, tuple(ids))}


def rx_route(c, rx_id, pins=None):
    """مصدر الحقيقة الواحد لمسار الروشتة: direct (توجيه إداري مباشر) / claim (توزيع وحجز) / legacy (يدوي قديم)."""
    if rx_pin(c, rx_id, pins) is not None: return "direct"
    return "claim" if _claim_mode_for_request(c, rx_id, pins) else "legacy"


def _claim_mode_for_request(c, rx_id=None, pins=None):
    """حجز الصيدلية يكون مفعّلًا صراحةً أو للروشتات التي بدأت بالفعل عبر مسار الحجز.
    م89: الروشتة المثبتة بتوجيه إداري مباشر (rx_direct) خارج منطق الحجز والعروض تمامًا."""
    if rx_id is not None and rx_pin(c, rx_id, pins) is not None:
        return False
    if _setting(c, "rx_claim_mode", 0) == 1:
        return True
    if rx_id is None:
        return False
    return bool(c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone())


def _clean_items(raw):
    """يتحقق من بنود التسعيرة؛ يقبل item_status الجديد وavailable القديم للتوافق."""
    if not isinstance(raw, list) or not raw: raise ValueError("أضف بندًا واحدًا على الأقل")
    if len(raw) > MAX_ITEMS: raise ValueError("الحد الأقصى %d بندًا" % MAX_ITEMS)
    out, total = [], 0.0
    valid = ("available", "unavailable", "needs_confirmation")
    for i, it in enumerate(raw, 1):
        if not isinstance(it, dict): raise ValueError("بند غير صالح")
        name = str(it.get("name") or "").strip()
        if not 2 <= len(name) <= 80: raise ValueError("اسم البند %d مطلوب (2-80 حرفًا)" % i)
        status = str(it.get("item_status", it.get("status", ""))).strip().lower()
        if status not in valid:
            av = it.get("available", True)
            if isinstance(av, str): av = av.strip().lower() not in ("0", "false", "no", "")
            status = "available" if bool(av) else "unavailable"
        av = status == "available"
        q = it.get("qty", 1)
        if isinstance(q, bool): raise ValueError("كمية البند %d غير صالحة" % i)
        try: q = int(q)
        except (TypeError, ValueError): raise ValueError("كمية البند %d غير صالحة" % i)
        if not 1 <= q <= MAX_QTY: raise ValueError("كمية البند %d بين 1 و%d" % (i, MAX_QTY))
        up = None
        if av:
            v = it.get("unit_price")
            if isinstance(v, bool): raise ValueError("سعر البند %d غير صالح" % i)
            try: up = float(v)
            except (TypeError, ValueError): raise ValueError("أدخل سعر البند %d" % i)
            if not (0 < up <= MAX_UNIT) or up != up: raise ValueError("سعر البند %d غير صالح" % i)
            up = round(up, 2); total += up * q
        out.append({"line_no": i, "name": name, "qty": q, "unit_price": up, "available": 1 if av else 0, "item_status": status})
    return out, round(total, 2)


def _status_for(items):
    states = [i.get("item_status", "available" if i.get("available") else "unavailable") for i in items]
    if states and all(s == "available" for s in states): return "available"
    if states and all(s == "unavailable" for s in states): return "unavailable"
    return "needs_confirmation"


def _norm_item(name):
    return gsearch.norm(name)


def requested_items(c, rx_id, provider_id):
    return [dict(r) for r in c.execute("SELECT line_no,name,qty FROM rx_claim_items WHERE prescription_id=? AND provider_id=? ORDER BY line_no", (rx_id, provider_id)).fetchall()]


def requested_items_fn(c, rx_id, provider_id):
    return requested_items(c, rx_id, provider_id)


def _set_requested_items(c, rx_id, provider_id, items, now=None):
    now = int(now or time.time())
    c.execute("DELETE FROM rx_claim_items WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id))
    if items:
        c.executemany("INSERT INTO rx_claim_items(prescription_id,provider_id,line_no,name,qty,created_at) VALUES(?,?,?,?,?,?)",
                       [(rx_id, provider_id, i, str(x["name"]), int(x.get("qty", 1)), now) for i, x in enumerate(items, 1)])


def _expected_items(c, rx_id):
    return [dict(r) for r in c.execute("SELECT line_no,name,qty FROM rx_prescription_items WHERE prescription_id=? ORDER BY line_no", (rx_id,)).fetchall()]


def _coverage_prescription_ids(c, rx_id):
    """تجميع عروض البحث الفرعي مع الأصل، مع إبقاء كل رد مرتبطًا بطلبه الأصلي."""
    ids = [int(rx_id)]
    ids.extend(int(r[0]) for r in c.execute("SELECT child_prescription_id FROM rx_search_links WHERE parent_prescription_id=? ORDER BY created_at,child_prescription_id", (rx_id,)).fetchall())
    return list(dict.fromkeys(ids))


def aggregate_status(c, rx_id):
    """التوافر الكلي حسب الأصناف المتوقعة؛ لا يُحتسب أي رد غير معتمد كتوافر مؤكد. عروض الأبناء تغطي النواقص في الأصل."""
    expected = _expected_items(c, rx_id)
    coverage_ids = _coverage_prescription_ids(c, rx_id)
    marks = ",".join("?" * len(coverage_ids))
    approved = c.execute("SELECT prescription_id,provider_id,status FROM prescription_responses WHERE prescription_id IN (%s) AND review='approved' ORDER BY updated_at,provider_id" % marks, tuple(coverage_ids)).fetchall()
    if expected:
        from collections import Counter
        need = Counter((_norm_item(x["name"]), int(x["qty"])) for x in expected)
        covered = Counter()
        for r in approved:
            rows = c.execute("SELECT i.name,i.qty,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (r["prescription_id"], r["provider_id"])).fetchall()
            per = Counter((_norm_item(x["name"]), int(x["qty"])) for x in rows if x["item_status"] == "available")
            for k, n in per.items(): covered[k] = max(covered[k], n)
        if all(covered[k] >= n for k, n in need.items()): return "complete"
        return "partial" if any(covered.values()) else ("unavailable" if approved else "review")
    if any(r["status"] == "available" for r in approved): return "complete"
    if approved:
        has_available = c.execute("SELECT 1 FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) JOIN prescription_responses x ON x.prescription_id=i.prescription_id AND x.provider_id=i.provider_id WHERE i.prescription_id IN (%s) AND x.review='approved' AND COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END)='available' LIMIT 1" % marks, tuple(coverage_ids)).fetchone()
        return "partial" if has_available else "unavailable"
    pending = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id IN (%s) AND review='pending' LIMIT 1" % marks, tuple(coverage_ids)).fetchone()
    return "review" if pending else "unknown"


def _remaining_items(c, rx_id, provider_id=None):
    expected = _expected_items(c, rx_id)
    if not expected:
        if provider_id is None: return None
        rows = c.execute("SELECT i.name,i.qty,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (rx_id, provider_id)).fetchall()
        if not rows: return None
        missing = [dict(name=r["name"], qty=r["qty"]) for r in rows if r["item_status"] != "available"]
        return missing if missing else None
    from collections import Counter
    need = Counter((_norm_item(x["name"]), int(x["qty"])) for x in expected)
    covered = Counter()
    coverage_ids = _coverage_prescription_ids(c, rx_id)
    marks = ",".join("?" * len(coverage_ids))
    for r in c.execute("SELECT prescription_id,provider_id FROM prescription_responses WHERE prescription_id IN (%s) AND review='approved'" % marks, tuple(coverage_ids)).fetchall():
        rows = c.execute("SELECT i.name,i.qty,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (r["prescription_id"], r["provider_id"])).fetchall()
        per = Counter((_norm_item(x["name"]), int(x["qty"])) for x in rows if x["item_status"] == "available")
        for k, n in per.items(): covered[k] = max(covered[k], n)
    missing, used = [], Counter()
    for x in expected:
        key = (_norm_item(x["name"]), int(x["qty"]))
        if used[key] < covered[key]: used[key] += 1
        else: missing.append({"name": x["name"], "qty": x["qty"]})
    return missing


def forward(c, rx_id, provider_ids):
    """يمنح الصيدليات المعتمدة صلاحية رؤية الروشتة. يرجع عدد من أُضيف فعلًا (الجدد فقط)."""
    n = 0
    for pid in provider_ids:
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (pid,)).fetchone(): continue
        n += c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, pid)).rowcount
    if provider_ids: c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rx_id,))
    return n


def transfer_block_reason(c, rx_id, now=None):
    """سبب رفض التحويل الإداري — None = التحويل مسموح. قرار المالك: مفيش تحويل بعد الاستلام أو الرد."""
    now = int(now or time.time())
    r = c.execute("SELECT status FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if not r: return "روشتة غير موجودة"
    if r["status"] == "closed": return "الروشتة مغلقة"
    if c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone():
        return "صيدلية ردّت/سعّرت الروشتة بالفعل — مفيش تحويل بعد الرد"
    if c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND (status='completed' OR (status='active' AND expires_at>?)) LIMIT 1", (rx_id, now)).fetchone():
        return "صيدلية استلمت الروشتة (حجز) — مفيش تحويل بعد الاستلام"
    if c.execute("SELECT 1 FROM rx_partial_accepts WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone():
        return "العميل قبل عرض جزئي على الروشتة — مفيش تحويل بعد القبول"
    if c.execute("SELECT 1 FROM medical_delivery_links WHERE source_type='prescription' AND source_id=? LIMIT 1", (rx_id,)).fetchone():
        return "العميل طلب توصيل على الروشتة — مفيش تحويل بعد الطلب"
    return None


def _notify_direct_once(c, pid, rx_id, now):
    """إشعار «موجهة إليك مباشرة» بعد الـcommit — مرة واحدة لكل (صيدلية، روشتة) بعد آخر set_at.
    الحالة اللي مالهاش INSERT في prescription_access (الصيدلية كانت واخداها بالفعل) مالهاش trigger، فالإشعار هنا صريح."""
    last = c.execute("SELECT MAX(created_at) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_type='prescription' AND ref_id=?", (int(pid), int(rx_id))).fetchone()[0]
    pin = c.execute("SELECT set_at FROM rx_direct WHERE prescription_id=?", (int(rx_id),)).fetchone()
    if last and pin and int(last) >= int(pin[0]): return 0
    _notify(c, int(pid), "rx.direct", "روشتة موجهة إليك مباشرة من الإدارة", "روشتة #%d — رد عليها من غير حجز" % int(rx_id), "pharmacy", int(rx_id))
    return 1


def admin_transfer(c, rx_id, provider_ids, now=None, actor_id=None):
    """م89: التحويل الإداري = توجيه مباشر. صيدلية واحدة بتتثبت في rx_direct وبتاخد صلاحية بس —
    مفيش عرض ولا حجز ولا مهلة، والروشتة بتخرج من منطق التوزيع (كل مساراته بتستثني المثبتة).
    التحويل لصيدلية تانية = تحديث الـpin مش مسحه. كل الكتابة في معاملة واحدة (BEGIN IMMEDIATE) والإشعار بعد الـcommit."""
    now = int(now or time.time())
    ids = sorted({int(x) for x in (provider_ids or []) if not isinstance(x, bool)})
    if not ids: raise OfferError(400, "اختر صيدلية واحدة على الأقل")
    approved = [r[0] for r in c.execute("SELECT user_id FROM providers WHERE status='approved' AND user_id IN (%s)" % ",".join("?" * len(ids)), tuple(ids))]
    if not approved: raise OfferError(400, "الصيدليات المختارة مش معتمدة")
    if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
    why = transfer_block_reason(c, rx_id, now)
    if why: raise OfferError(409, why)
    target = set(approved)
    direct = len(target) == 1
    previous_pin = rx_pin(c, rx_id)
    if not direct and previous_pin is not None:
        # تحويل متعدد = رجوع للتوزيع العادي، فالتوجيه المباشر القديم يتمسح (زي «إعادة بحث»)
        c.execute("DELETE FROM rx_direct WHERE prescription_id=?", (rx_id,))
        try:
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (actor_id, "prescription.route_clear", str(rx_id), json.dumps({"reason": "multi_forward"}, ensure_ascii=False), now))
        except Exception: pass
    if direct:
        # ١) الـpin الأول — قبل أي تحرير، عشان مفيش لحظة يكون فيها الطلب حر ويتفتح لصيدلية تالتة
        # set_at بيتحرك بس لما الـpin يتغيّر فعلاً: تحويل متكرر لنفس الصيدلية مش «توجيه جديد».
        # قبل كده كان بيتكتب بـnow كل مرة، فإشعار rx.direct القديم كان يبان «أقدم من آخر توجيه»
        # ويتحوّل تاني لو التحويلين وقعوا في ثانيتين مختلفتين (tests/test_admin_rx_transfer.py).
        c.execute("INSERT INTO rx_direct(prescription_id,provider_id,set_by,set_at) VALUES(?,?,?,?) "
                  "ON CONFLICT(prescription_id) DO UPDATE SET provider_id=excluded.provider_id,set_by=excluded.set_by,"
                  "set_at=CASE WHEN rx_direct.provider_id=excluded.provider_id THEN rx_direct.set_at ELSE excluded.set_at END",
                  (rx_id, next(iter(target)), actor_id, now))
    before = [r[0] for r in c.execute("SELECT provider_id FROM prescription_access WHERE prescription_id=?", (rx_id,))]
    moved_from = sorted(p for p in before if p not in target)
    released = withdrawn = 0
    if moved_from:
        qm = ",".join("?" * len(moved_from))
        # ٢) تحرير حجز الصيدليات اللي خرجت، ٣) سحب صلاحيتها، ٤) إقفال عروضها بحالة صريحة (مش taken: دي مش «خسارة لمنافس»)
        released = c.execute("UPDATE rx_claims SET status='released',released_at=? WHERE prescription_id=? AND provider_id IN (%s) AND status='active'" % qm, (now, rx_id, *moved_from)).rowcount
        c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id IN (%s)" % qm, (rx_id, *moved_from))
        withdrawn = c.execute("UPDATE rx_offers SET state='withdrawn' WHERE prescription_id=? AND provider_id IN (%s) AND state='open'" % qm, (rx_id, *moved_from)).rowcount
    if direct:
        qm_t = ",".join("?" * len(target))
        # عرض مفتوح للصيدلية المستهدفة يتقفل admin_direct — الواجهة بتعرض فورم التسعير مش «احجز»
        c.execute("UPDATE rx_offers SET state='admin_direct' WHERE prescription_id=? AND provider_id IN (%s) AND state='open'" % qm_t, (rx_id, *target))
    added = already = 0
    for pid in approved:
        n = c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, pid)).rowcount
        added += n; already += 0 if n else 1
    c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rx_id,))
    try:
        c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)",
                  (actor_id, "prescription.route_direct" if direct else "prescription.forward", str(rx_id),
                   json.dumps({"provider_id": next(iter(target)) if direct else None, "previous_provider_id": previous_pin,
                               "action": ("update" if previous_pin else "set") if direct else "multi",
                               "moved_from": moved_from, "claim_released": released, "offers_withdrawn": withdrawn,
                               "direct": direct}, ensure_ascii=False), now))
    except Exception: pass
    c.commit()  # ٥) الـcommit قبل أي إشعار
    if direct:
        _notify_direct_once(c, next(iter(target)), rx_id, now)
    for pid in moved_from:
        _notify(c, pid, "rx.withdrawn", "اتسحبت الروشتة — الإدارة وجّهتها لصيدلية تانية", "روشتة #%d" % rx_id, "pharmacy", rx_id)
    c.commit()
    return {"ok": True, "added": added, "already": already, "moved_from": moved_from,
            "offers_opened": 0, "closed_offers": withdrawn, "claim_released": released,
            "route": "direct" if direct else "legacy", "pin_provider": next(iter(target)) if direct else None}


def _region_pharmacies(c, region_id, limit=None):
    rel = gsearch._related(c, region_id)
    if not rel: return []
    sql = "SELECT user_id FROM providers WHERE status='approved' AND region_id IN (%s) ORDER BY user_id" % ",".join("?" * len(rel))
    args = tuple(rel)
    if limit is not None:
        sql += " LIMIT ?"; args += (int(limit),)
    return [r[0] for r in c.execute(sql, args)]


def _distribution_regions(c):
    """المراكز المسموح بالتوزيع فيها (settings.rx_distribution_regions، JSON list). فاضي/غير موجود = كل المناطق."""
    r = c.execute("SELECT value FROM settings WHERE key='rx_distribution_regions'").fetchone()
    try: v = json.loads(r[0]) if r else []
    except (ValueError, TypeError): v = []
    return {int(x) for x in v if isinstance(x, int) and not isinstance(x, bool)} if isinstance(v, list) else set()


def _distribution_eligible(c, region_id):
    """صيدليات مؤهلة للتوزيع: معتمدة + التوزيع مفعّل عندها (distribution_enabled=1) + مفتوحة (is_open=1) + منطقتها (أو منطقة متداخلة)
    داخل rx_distribution_regions. القائمة الفاضية = مفيش ولا صيدلية مؤهلة (مش معناها كل الصيدليات)."""
    rel = gsearch._related(c, region_id)
    if not rel: return []
    allowed = _distribution_regions(c)
    if allowed and not (allowed & set(rel)): return []
    return [r[0] for r in c.execute("SELECT user_id FROM providers WHERE status='approved' AND distribution_enabled=1 AND is_open=1 AND region_id IN (%s) ORDER BY user_id" % ",".join("?" * len(rel)), tuple(rel))]


def _note_region_blocked(c, region_id, allowed):
    """توزيع متوقف في منطقة: مناطق التوزيع المفعّلة (rx_distribution_regions) لا تشملها ولا أي سلف/فرع ليها.
    صف audit_log + سطر لوج، مرة واحدة لكل منطقة كل 6 ساعات. بيتكتب على اتصال المستدعي نفسه (نفس معاملته،
    بلا كاتب تاني ولا انتظار قفل)، وما بيغيّرش أي سلوك توزيع، وأي خطأ في التسجيل بيتجاهَل."""
    try:
        if not region_id: return
        region_id = int(region_id)
        now = int(time.time())
        last = c.execute("SELECT MAX(at) FROM audit_log WHERE action='rx.distribution_region_blocked' AND target=?", (str(region_id),)).fetchone()[0]
        if last and now - int(last) < 6 * 3600: return  # نفس النافذة للّوج وللصف: مفيش سطر لكل محاولة
        r = c.execute("SELECT name_ar FROM regions WHERE id=?", (region_id,)).fetchone()
        name = r[0] if r else None
        own = not c.in_transaction  # لو المستدعي فاتح معاملة، الصف بيتنفذ جواها وبيتسجل معاها
        c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(NULL,'rx.distribution_region_blocked',?,?,?)",
                  (str(region_id), json.dumps({"region_id": region_id, "region_name": name, "allowed_regions": sorted(allowed),
                                                "reason": "region_not_in_distribution_regions"}, ensure_ascii=False), now))
        if own: c.commit()
        print("[RX-DISTRIBUTION] توزيع متوقف في المنطقة %s (%s): مناطق التوزيع المفعّلة %s لا تشملها ولا أي سلف/فرع ليها"
              % (region_id, name, sorted(allowed)), flush=True)
    except Exception:
        pass


def _claim_candidates(c, rx_id):
    if rx_pin(c, rx_id) is not None: return []  # م89: توجيه إداري مباشر — خارج التوزيع تمامًا
    row = c.execute("SELECT region_id FROM prescriptions WHERE id=? AND status!='closed' AND (file_id IS NOT NULL OR (kind='item' AND EXISTS (SELECT 1 FROM rx_prescription_items i WHERE i.prescription_id=prescriptions.id)))", (rx_id,)).fetchone()
    if not row: return []
    if _broadcast_on(c):
        # الوضع التلقائي: كل الصيدليات المعتمدة والمشاركة والمفتوحة في منطقة العميل (وما يتداخل معها) بلا سقف عددي.
        rel = gsearch._related(c, row['region_id'])
        if not rel: return []
        allowed = _distribution_regions(c)  # المراكز المسموح بالتوزيع فيها (settings.rx_distribution_regions): تُقارن بعلاقة منطقة الروشتة (سلف/فرع)
        if allowed and not (allowed & set(rel)):
            _note_region_blocked(c, row['region_id'], allowed)  # أثر واضح للأدمن بدل الصمت (بلا تغيير سلوك)
            return []
        return [r[0] for r in c.execute("SELECT user_id FROM providers WHERE status='approved' AND distribution_enabled=1 AND is_open=1 AND region_id IN (%s) ORDER BY user_id" % ",".join("?" * len(rel)), tuple(rel))]
    # مفتاح التحويل التلقائي العام يوجّه الروشتات الجديدة لصيدليات المنطقة المشاركة،
    # بصرف النظر عن وضع التوجيه اليدوي القديم. كل طلب يظل محجوزًا لصيدلية واحدة فقط.
    has_claim_history = bool(c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone())
    if _setting(c, "rx_claim_mode", 0) != 1 and (_setting(c, "rx_auto_forward", 0) == 1 or has_claim_history):
        rel = gsearch._related(c, row['region_id'])
        if not rel: return []
        sql = "SELECT user_id FROM providers WHERE status='approved' AND distribution_enabled=1 AND is_open=1 AND region_id IN (%s) ORDER BY user_id" % ",".join("?" * len(rel))
        return [r[0] for r in c.execute(sql, tuple(rel))]
    mode_row = c.execute("SELECT value FROM settings WHERE key='rx_routing_mode'").fetchone()
    mode = mode_row[0] if mode_row else 'direct'
    if mode == 'direct':
        dest = c.execute("SELECT value FROM settings WHERE key='rx_direct_provider_id'").fetchone()
        try: ids = [int(dest[0])] if dest and int(dest[0]) else []
        except (TypeError, ValueError): ids = []
        return [pid for pid in ids if c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (pid,)).fetchone()]
    reg = c.execute("SELECT value FROM settings WHERE key='rx_distribution_regions'").fetchone()
    try: selected = [int(x) for x in json.loads(reg[0])] if reg else []
    except Exception: selected = []
    if not selected: return []
    if not any(row['region_id'] in gsearch._related(c, x) for x in selected):
        _note_region_blocked(c, row['region_id'], selected)  # نفس الأثر في مسار التوجيه اليدوي القديم (بلا تغيير سلوك)
        return []
    rel = gsearch._related(c, row['region_id'])
    if not rel: return []
    # لا نختصر البحث لأول 8 صيدليات؛ نمرّ على كل الصيدليات المشاركة المؤهلة بالتتابع.
    sql = "SELECT user_id FROM providers WHERE status='approved' AND distribution_enabled=1 AND is_open=1 AND region_id IN (%s) ORDER BY user_id" % ",".join("?"*len(rel))
    return [r[0] for r in c.execute(sql, tuple(rel))]


def _claim_next(c, rx_id, now=None, requested_items=None):
    """يحجز صيدلية واحدة فقط؛ إذا وصل رد جزئي معتمد يوجّه الأصناف غير المؤكدة وحدها."""
    now = int(now or time.time())
    if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
    if rx_pin(c, rx_id) is not None: return None  # م89: مثبتة بتوجيه مباشر — مفيش حجز ولا سحب صلاحية
    total_minutes = int(_setting(c, 'rx_total_timeout_minutes', 60))
    # Typed missing-item searches have no mandatory prescription image; their explicit item list is the search scope.
    kind_row = c.execute("SELECT kind FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if requested_items is None and kind_row and kind_row["kind"] == "item":
        requested_items = _expected_items(c, rx_id) or None  # بحث بصورة فقط: لا قائمة أصناف مكتوبة = بلا نطاق
    created = c.execute("SELECT created_at FROM prescriptions WHERE id=? AND status!='closed'", (rx_id,)).fetchone()
    if not created: return None
    if is_completed(c, rx_id):
        # المرحلة 55: الروشتة اكتمل ردها؛ لا عرض ولا حجز جديد. لو تراجع الاكتمال (رد اتغيّر) يُفتح البحث من جديد.
        if aggregate_status(c, rx_id) == 'complete': return None
        if _ensure_completed(c):  # قاعدة قديمة بلا rx_completed: مفيش صف يتحذف أصلًا (مفيش DDL على مسار الطلب)
            c.execute("DELETE FROM rx_completed WHERE prescription_id=?", (rx_id,))
    if now - int(created['created_at']) >= total_minutes * 60:
        c.execute("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
        c.execute("UPDATE rx_offers SET state='expired' WHERE prescription_id=? AND state='open'", (rx_id,))
        c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, rx_id))
        return None
    active = c.execute("SELECT provider_id,expires_at FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchone()
    if active and active['expires_at'] > now: return active['provider_id']
    if active:
        response = c.execute("SELECT status,review FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rx_id, active['provider_id'])).fetchone()
        if aggregate_status(c, rx_id) == 'complete':
            c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
            c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, rx_id))
            mark_completed(c, rx_id, active['provider_id'], now)
            return active['provider_id']
        if response and response['review'] == 'pending':
            # انتظر قرار الإدارة قبل إرسال الروشتة مجددًا؛ قرار الاعتماد/الرفض سيستأنف التوزيع.
            c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
            c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, active['provider_id'], rx_id))
            return None
        if response:
            requested_items = (_expected_items(c, rx_id) or None) if (kind_row and kind_row["kind"] == "item") else None  # المرحلة 56: الروشتة كاملة وليس الناقص فقط
            c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
        else:
            # إذا انتهت مهلة صيدلية لم ترد، أعد إرسال نفس قائمة الأصناف الناقصة بدل الروشتة كاملة.
            prior_scope = requested_items_fn(c, rx_id, active['provider_id'])
            if prior_scope: requested_items = prior_scope
            c.execute("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active' AND expires_at<=?", (now, rx_id, now))
    c.execute("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active' AND expires_at<=?", (now, rx_id, now))
    c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, rx_id))
    if requested_items is not None and len(requested_items) == 0:
        return None
    if _broadcast_on(c):
        if _offer_all(c, rx_id, now, requested_items): return True
    for pid in ([] if _broadcast_on(c) else _claim_candidates(c, rx_id)):
        if c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone(): continue
        timeout = int(_setting(c, 'rx_claim_timeout_minutes', 10))
        try:
            c.execute("INSERT INTO rx_claims(prescription_id,provider_id,claimed_at,expires_at,status) VALUES(?,?,?,?, 'active')", (rx_id, pid, now, now + timeout*60))
        except Exception:
            active = c.execute("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchone()
            return active[0] if active else None
        c.execute("INSERT INTO rx_claim_attempts VALUES(?,?,?,'claimed')", (rx_id, pid, now))
        c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, pid))
        if requested_items is not None: _set_requested_items(c, rx_id, pid, requested_items, now)
        else: c.execute("DELETE FROM rx_claim_items WHERE prescription_id=? AND provider_id=?", (rx_id, pid))
        c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rx_id,))
        try:
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(NULL,'rx.claim',?,?,?)", (str(rx_id), json.dumps({'provider_id':pid,'claimed_at':now,'expires_at':now+timeout*60,'requested_items_only':requested_items is not None}), now))
        except Exception: pass
        return pid
    approved = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='approved' LIMIT 1", (rx_id,)).fetchone()
    if approved: c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rx_id,))
    else: c.execute("UPDATE prescriptions SET status='pending' WHERE id=? AND status='forwarded'", (rx_id,))
    return None


class OfferError(Exception):
    def __init__(self, code, msg): super().__init__(msg); self.code, self.msg = code, msg


def _keep_delivery_access_sql():
    return "SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled'"


def _offer_all(c, rx_id, now, requested_items=None):
    """يعرض الطلب في وقت واحد على كل الصيدليات المؤهلة التي لم تجرّبه بعد. لا حجز هنا: أول صيدلية تقبل (accept_offer) تحصل عليه.
    يرجع True إن بقي عرض مفتوح لصيدلية واحدة على الأقل. إعادة الاستدعاء آمنة ولا تكرر الإشعارات."""
    cands = [pid for pid in _claim_candidates(c, rx_id) if not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone()]
    if not cands: return False
    fresh = []
    for pid in cands:
        cur = c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'open') ON CONFLICT(prescription_id,provider_id) DO UPDATE SET state='open',offered_at=excluded.offered_at WHERE rx_offers.state IN('taken','expired')", (rx_id, pid, now))
        if cur.rowcount: fresh.append(pid)
        c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, pid))
        if requested_items is not None: _set_requested_items(c, rx_id, pid, requested_items, now)
        else: c.execute("DELETE FROM rx_claim_items WHERE prescription_id=? AND provider_id=?", (rx_id, pid))
    c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rx_id,))
    if fresh:
        try: c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(NULL,'rx.offer',?,?,?)", (str(rx_id), json.dumps({'provider_ids': fresh, 'requested_items_only': requested_items is not None}), now))
        except Exception: pass
        for pid in fresh:
            # phase-59 (بند 3): إشعار واحد للصيدلية في الجولة الواحدة؛ إعادة العرض في جولة جديدة لازم تنبّهها تاني —
            # المقارنة القديمة على (المستخدم، الروشتة) بلا وقت كانت بتكتم العرض الجديد نهائيًا (لا إشعار ولا push).
            if c.execute("SELECT 1 FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=? AND kind IN ('provider.prescription','rx.offer') AND created_at>=?", (pid, rx_id, now - 5)).fetchone(): continue
            _notify(c, pid, "rx.offer", "طلب روشتة جديد في منطقتك", "أول صيدلية تقبل الطلب تحصل على حجز مؤقت — روشتة #%d" % rx_id, "pharmacy", rx_id)
    return True


def accept_offer(c, rx_id, provider_id, now=None):
    """قبول ذري: أول صيدلية تنجح تحصل على الحجز المؤقت وتختفي الروشتة عن باقي الصيدليات. الفهرس الفريد ux_rx_claim_active يمنع حجزين نشطين.
    يرفع OfferError عند الفشل. لا commit (يتولاه المستدعي)."""
    now = int(now or time.time())
    if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
    p = c.execute("SELECT status,created_at FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if not p or p['status'] == 'closed': raise OfferError(404, "غير موجود")
    if now - int(p['created_at']) >= max(1, int(_setting(c, 'rx_total_timeout_minutes', 60))) * 60: raise OfferError(409, "انتهت مهلة البحث لهذا الطلب")
    offer = c.execute("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id)).fetchone()
    if not offer: raise OfferError(404, "لم يُعرض هذا الطلب على صيدليتك")
    active = c.execute("SELECT provider_id,expires_at FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchone()
    if active and int(active['expires_at']) > now:
        if int(active['provider_id']) == int(provider_id): return {"expires_at": int(active['expires_at']), "already": True}
        raise OfferError(409, "سبقتك صيدلية أخرى إلى هذا الطلب")
    if offer['state'] != 'open': raise OfferError(409, "لم يعد هذا العرض متاحًا لصيدليتك")
    # محاولة في جولة سابقة (قبل إعادة الفتح من الأدمن: created_at بيتصفّر) ما بتمنعش القبول تاني — نفس الجولة بس هي اللي بتمنع
    attempt = c.execute("SELECT attempted_at FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id)).fetchone()
    if attempt and int(attempt['attempted_at']) >= int(p['created_at']): raise OfferError(409, "سبق لصيدليتك التعامل مع هذا الطلب")
    c.execute("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active' AND expires_at<=?", (now, rx_id, now))
    timeout = int(_setting(c, 'rx_claim_timeout_minutes', 10))
    try: c.execute("INSERT INTO rx_claims(prescription_id,provider_id,claimed_at,expires_at,status) VALUES(?,?,?,?, 'active')", (rx_id, provider_id, now, now + timeout * 60))
    except sqlite3.IntegrityError: raise OfferError(409, "سبقتك صيدلية أخرى إلى هذا الطلب")
    c.execute("INSERT OR IGNORE INTO rx_claim_attempts VALUES(?,?,?,'claimed')", (rx_id, provider_id, now))
    c.execute("UPDATE rx_offers SET state='accepted' WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id))
    c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id IN (SELECT provider_id FROM rx_offers WHERE prescription_id=? AND state='open') AND provider_id NOT IN (" + _keep_delivery_access_sql() + ")", (rx_id, rx_id, rx_id))
    c.execute("UPDATE rx_offers SET state='taken' WHERE prescription_id=? AND state='open'", (rx_id,))
    try: c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,'rx.claim',?,?,?)", (provider_id, str(rx_id), json.dumps({'provider_id': provider_id, 'claimed_at': now, 'expires_at': now + timeout * 60, 'via': 'accept'}), now))
    except Exception: pass
    return {"expires_at": now + timeout * 60, "already": False}


def decline_offer(c, rx_id, provider_id, now=None):
    """اعتذار الصيدلية عن عرض مفتوح: يُسجَّل كمحاولة منتهية فلا يُعاد عرضه عليها، وتنتهي دورة البحث عند اكتمال كل الصيدليات."""
    now = int(now or time.time())
    if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
    offer = c.execute("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id)).fetchone()
    if not offer: raise OfferError(404, "لم يُعرض هذا الطلب على صيدليتك")
    if offer['state'] != 'open': raise OfferError(409, "لم يعد هذا العرض مفتوحًا")
    c.execute("UPDATE rx_offers SET state='declined' WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id))
    c.execute("INSERT OR IGNORE INTO rx_claim_attempts VALUES(?,?,?,'declined')", (rx_id, provider_id, now))
    c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id=? AND provider_id NOT IN (" + _keep_delivery_access_sql() + ")", (rx_id, provider_id, rx_id))
    try: c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,'rx.offer_declined',?,?,?)", (provider_id, str(rx_id), None, now))
    except Exception: pass
    maybe_notify_search_end(c, rx_id, now)


def close_for_archive(c, rx_id, now=None):
    """أرشفة روشتة لسه في التوزيع (قرار المالك 7 ديسمبر 2026): «اقفلها لو في توزيع، لو مفيش خلاص».
    الأرشفة كمان تقفل الروشتة: status='closed' + أي حجز نشط يتحوّل 'released' + العروض المفتوحة تتقفل.
    روشتة مقفولة أصلًا = مفيش أي تغيير في الحالة (الأرشفة بس). بترجع تفاصيل اللي اتغيّر للتسجيل في audit،
    أو None لو الحالة مقفولة أصلًا. مش منطق توزيع جديد: نفس أقفال المسارات القائمة."""
    now = int(now or time.time())
    row = c.execute("SELECT status FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if not row or row['status'] == 'closed': return None
    released = c.execute("UPDATE rx_claims SET status='released',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id)).rowcount
    expired = c.execute("UPDATE rx_offers SET state='expired' WHERE prescription_id=? AND state='open'", (rx_id,)).rowcount
    c.execute("UPDATE prescriptions SET status='closed' WHERE id=?", (rx_id,))
    return {"from_status": row['status'], "released_claims": released, "expired_offers": expired}


def release_claim(c, rx_id, provider_id, now=None):
    """اعتذار الصيدلية عن حجز نشط لسه ما ردّتش عليه: الحجز بيتحرر فورًا بدل ما تستنى مهلة الحجز،
    والطلب بيتحوّل للصيدلية اللي بعدها بنفس مسار انتهاء المهلة (_claim_next) — مش منطق توزيع جديد.
    الاعتذار بعد الرد مرفوض: رد الصيدلية هو موقفها، وتعدّله من شاشة التسعير."""
    now = int(now or time.time())
    if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
    p = c.execute("SELECT status,created_at FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if not p or p['status'] == 'closed': raise OfferError(404, "غير موجود")
    active = c.execute("SELECT provider_id,expires_at FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchone()
    if not active or int(active['provider_id']) != int(provider_id):
        raise OfferError(409, "مفيش حجز نشط باسم صيدليتك على الطلب ده — يمكن المهلة خلصت واتحوّل لصيدلية تانية")
    if int(active['expires_at']) <= now:
        raise OfferError(409, "انتهت مهلة الحجز — الطلب اتحوّل لصيدلية تانية")
    if c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id)).fetchone():
        raise OfferError(409, "ردّيت على الطلب بالفعل — عدّل تسعيرتك بدل الاعتذار")
    # نطاق الأصناف الناقصة بيتقرأ قبل تحرير الحجز: بعد التحويل مابقاش active،
    # فلو قريناه بعدين الصيدلية اللي بعدها تاخد الروشتة كاملة بدل الناقص بس.
    prior_scope = requested_items_fn(c, rx_id, provider_id)
    c.execute("UPDATE rx_claims SET status='released',released_at=? WHERE prescription_id=? AND provider_id=? AND status='active'", (now, rx_id, provider_id))
    # outcome المحاولة: الصيدلية عندها صف 'claimed' أصلًا، فالـINSERT OR IGNORE لوحده
    # مابيغيّرش حاجة — التحديث الأول عشان تقارير المحاولات تشوف الاعتذار.
    c.execute("UPDATE rx_claim_attempts SET outcome='released' WHERE prescription_id=? AND provider_id=?", (rx_id, provider_id))
    c.execute("INSERT OR IGNORE INTO rx_claim_attempts VALUES(?,?,?,'released')", (rx_id, provider_id, now))
    try: c.execute("UPDATE rx_offers SET state='declined' WHERE prescription_id=? AND provider_id=? AND state='open'", (rx_id, provider_id))
    except sqlite3.OperationalError: pass  # قواعد بيانات قديمة بلا جدول العروض
    try: c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,'rx.claim_released',?,?,?)", (provider_id, str(rx_id), json.dumps({'provider_id': provider_id, 'released_at': now}), now))
    except Exception: pass
    nxt = _claim_next(c, rx_id, now, requested_items=prior_scope or None)
    maybe_notify_search_end(c, rx_id, now)
    return {"next_provider": bool(nxt)}


def _past_deadline(c, rx_id, now):
    p = c.execute("SELECT created_at FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    return bool(p) and now >= int(p['created_at']) + max(1, int(_setting(c, 'rx_total_timeout_minutes', 60))) * 60


def _partial_view(d):
    items = d.get("items", [])
    return {"provider_id": d["provider_id"], "pharmacy": d["pharmacy"], "price": d["price"], "updated_at": d["updated_at"],
            "confirmed": [{"name": i["name"], "qty": i["qty"], "unit_price": i["unit_price"]} for i in items if i["item_status"] == "available"],
            "unavailable": [{"name": i["name"], "qty": i["qty"]} for i in items if i["item_status"] == "unavailable"],
            "undecided": [{"name": i["name"], "qty": i["qty"]} for i in items if i["item_status"] == "needs_confirmation"],
            "confirmed_count": sum(1 for i in items if i["item_status"] == "available")}


def best_partial(c, rx_id):
    """أفضل عرض جزئي معتمد: أكثر أصناف مؤكدة (المجهولة/تحتاج مراجعة لا تُحتسب) ← أقل أصناف غير محسومة (اكتمال بيانات العرض) ← الأسبق ردًا ← رقم الصيدلية. ثابت وقابل للتكرار."""
    cands = [d for d in quotes_for(c, rx_id) if d["partial"]]
    if not cands: return None
    key = lambda d: (-sum(1 for i in d["items"] if i["item_status"] == "available"), sum(1 for i in d["items"] if i["item_status"] == "needs_confirmation"), d["updated_at"], d["provider_id"])
    return _partial_view(min(cands, key=key))


def search_state(c, rx_id, now=None, pins=None):
    """حالة البحث للعميل. الانتهاء لا يُستنتج من الوقت وحده: لا حجز نشط، لا عروض مفتوحة، لا صيدليات لم تُجرّب، ولا رد بانتظار الإدارة.
    المهلة الكلية سقف أمان فقط (تُغلق العروض المفتوحة عند بلوغها)."""
    now = int(now or time.time())
    if not _claim_mode_for_request(c, rx_id, pins): return "not_enabled"
    if aggregate_status(c, rx_id) == "complete": return "complete"
    over = _past_deadline(c, rx_id, now)
    if c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (rx_id, now)).fetchone(): return "searching"
    if not over:
        if c.execute("SELECT 1 FROM rx_offers WHERE prescription_id=? AND state='open' LIMIT 1", (rx_id,)).fetchone(): return "searching"
        if any(not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone() for pid in _claim_candidates(c, rx_id)): return "searching"
    if c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='pending' LIMIT 1", (rx_id,)).fetchone(): return "awaiting_partial_approval"
    if best_partial(c, rx_id):
        return "partial_accepted" if c.execute("SELECT 1 FROM rx_partial_accepts WHERE prescription_id=?", (rx_id,)).fetchone() else "ended_partial"
    return "ended_none"


def maybe_notify_search_end(c, rx_id, now=None):
    now = int(now or time.time())
    st = search_state(c, rx_id, now)
    if st in ("ended_partial", "ended_none"): _end_notice(c, rx_id, now, deadline=_past_deadline(c, rx_id, now))
    return st


def _end_notice(c, rid, now, deadline=False, fallback=None):
    """إشعار واحد للعميل عند نهاية البحث: عند وجود عرض جزئي صالح يُخبره بظهور أفضل عرض، وإلا الإشعارات السابقة كما كانت."""
    if best_partial(c, rid):
        return _claim_terminal_notification(c, rid, 'rx.search_ended', 'انتهى البحث وظهر أفضل عرض جزئي', 'لم تتوفر الروشتة كاملة. راجع أفضل عرض جزئي متاح واختر قبوله أو متابعة البحث عن الأصناف الناقصة.', now)
    if fallback: return _claim_terminal_notification(c, rid, *fallback, now)
    if deadline:
        any_reply = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? LIMIT 1", (rid,)).fetchone()  # عيب يوسف 4:27: «راجع الردود» كذب لما مفيش أي رد — نص مختلف لما مفيش ردود
        body = 'انتهت مهلة البحث عن الأصناف المتبقية. راجع الردود المتاحة في طلبك.' if any_reply else 'انتهت مهلة البحث. مفيش صيدلية ردت على روشتتك. تقدر تبحث تاني أو تدوّر على الدوا بالاسم.'
        return _claim_terminal_notification(c, rid, 'rx.claim_timeout', 'انتهت مهلة البحث عن طلبك', body, now)
    return _claim_terminal_notification(c, rid, 'rx.no_pharmacy', 'تعذّر استكمال الأصناف', 'لم يتبقَّ صيدليات مشاركة مؤهلة للبحث عن الأصناف غير المتوفرة. الردود السابقة محفوظة ويمكنك مراجعتها.', now)



def complete_claim_on_full_approval(c, rx_id, provider_id, now=None):
    """اعتماد رد كامل يوقف أي توزيع نشط، مع الاحتفاظ بالصلاحية اللازمة لطلبات التوصيل."""
    now = int(now or time.time())
    active = c.execute("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchall()
    c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rx_id))
    c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rx_id, provider_id))
    c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id!=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, provider_id, rx_id))
    mark_completed(c, rx_id, provider_id, now)  # المرحلة 55: قفل البحث رسميًا (عروض مفتوحة + مرحلة «اكتملت»)
    return bool(active)


def _claim_terminal_notification(c, rx_id, kind, title, body, now):
    """Send one in-app customer notice for a terminal claim state; notification failures never break claim processing."""
    try:
        row = c.execute("SELECT customer_id FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
        if not row: return 0
        exists = c.execute("SELECT 1 FROM notifications WHERE user_id=? AND kind=? AND ref_type='prescription' AND ref_id=? LIMIT 1",
                           (row['customer_id'], kind, rx_id)).fetchone()
        if exists: return 0
        cur = c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                        (row['customer_id'], kind, title, body, 'medical', 'prescription', rx_id, int(now)))
        if cur.rowcount: _push_notification(row['customer_id'], kind)
        return 1
    except Exception as e:
        import sys
        sys.stderr.write("rx claim notification failed: %r\n" % (e,))
        return 0


def advance_claim_after_review(c, rx_id, provider_id, response_status, now=None, decision="approved"):
    """بعد اعتماد/رفض رد: أوقف البحث إذا اكتملت التغطية، وإلا وزّع الأصناف غير المؤكدة فقط."""
    now = int(now or time.time())
    if not _claim_mode_for_request(c, rx_id): return None
    p = c.execute("SELECT status,created_at FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if not p or p['status'] == 'closed': return None
    if aggregate_status(c, rx_id) == 'complete':
        full = c.execute("SELECT provider_id FROM prescription_responses WHERE prescription_id=? AND review='approved' ORDER BY CASE WHEN status='available' THEN 0 ELSE 1 END,updated_at DESC LIMIT 1", (rx_id,)).fetchone()
        complete_claim_on_full_approval(c, rx_id, full['provider_id'] if full else provider_id, now)
        return 'complete'
    remaining = _remaining_items(c, rx_id, provider_id)
    active = c.execute("SELECT provider_id,expires_at FROM rx_claims WHERE prescription_id=? AND status='active'", (rx_id,)).fetchone()
    if decision == 'rejected' and active and int(active['provider_id']) == int(provider_id) and int(active['expires_at']) > now:
        # Keep the claim editable after rejection; the pharmacy can correct and resubmit its quote.
        return 'review'
    if active and int(active['provider_id']) != int(provider_id):
        # A timed-out claim may already have moved. Narrow its scope if the new pharmacy has not replied yet.
        exists = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rx_id, active['provider_id'])).fetchone()
        return 'searching'  # المرحلة 56: لا تضييق للنطاق؛ كل صيدلية جديدة تُسعّر الروشتة كلها
    if active and int(active['provider_id']) == int(provider_id):
        c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND provider_id=? AND status='active'", (now, rx_id, provider_id))
        c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rx_id, provider_id, rx_id))
    if remaining == []:
        complete_claim_on_full_approval(c, rx_id, provider_id, now)
        return 'complete'
    nxt = _claim_next(c, rx_id, now)  # المرحلة 56: توزيع الروشتة كلها (الاكتمال يُحسب من `remaining` أعلاه)
    if nxt: return 'searching'
    candidates = _claim_candidates(c, rx_id)
    untried = [pid for pid in candidates if not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone()]
    if not untried and now < int(p['created_at']) + int(_setting(c, 'rx_total_timeout_minutes', 60))*60:
        _end_notice(c, rx_id, now)
        return 'exhausted'
    return 'searching'


def auto_approve_response(c, rx_id, provider_id, status, now=None):
    """المرحلة 57: اعتماد تلقائي لرد الصيدلية القادم من المسار القديم /respond (الوضع اليدوي)، بنفس منطق مسار /quote.
    يرجع True لو اتعتمد، False لو الاعتماد اليدوي مفعّل (يبقى pending لقرار الإدارة)."""
    if _setting(c, "rx_manual_review", 0) == 1: return False
    now = int(now or time.time())
    c.execute("UPDATE prescription_responses SET review='approved',review_reason=NULL,reviewed_at=?,reviewed_by=NULL WHERE prescription_id=? AND provider_id=?", (now, rx_id, provider_id))
    claim_mode = _claim_mode_for_request(c, rx_id)
    if claim_mode: advance_claim_after_review(c, rx_id, provider_id, status, now, decision="approved")
    cust = c.execute("SELECT customer_id FROM prescriptions WHERE id=?", (rx_id,)).fetchone()
    if cust and (not claim_mode or status == "available"): _notify(c, cust["customer_id"], "rx.quote", "وصلك رد على روشتتك", "روشتة #%d — راجع الردود" % rx_id, "medical", rx_id)
    return True


def routing_state(c, rx_id, now=None, pins=None):
    now = int(now or time.time())
    if rx_pin(c, rx_id, pins) is not None: return 'direct'
    if not _claim_mode_for_request(c, rx_id, pins): return 'legacy'
    overall = aggregate_status(c, rx_id)
    if overall == 'complete': return 'complete'
    if c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (rx_id, now)).fetchone(): return 'searching'
    if c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='pending' LIMIT 1", (rx_id,)).fetchone(): return 'review'
    candidates = _claim_candidates(c, rx_id)
    if any(not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone() for pid in candidates): return 'searching'
    return 'exhausted' if c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='approved' LIMIT 1", (rx_id,)).fetchone() else 'unavailable'


def refresh_claims(c, now=None):
    # Safe to call from request handlers and the periodic background worker.
    # Include total-deadline expiry even if a claim timeout was configured longer.
    if _setting(c, 'rx_claim_mode', 0) != 1 and not _setting(c, 'rx_auto_forward', 0) == 1:
        if not c.execute("SELECT 1 FROM rx_claims WHERE status='active' LIMIT 1").fetchone() and not c.execute("SELECT 1 FROM rx_offers WHERE state='open' LIMIT 1").fetchone(): return 0
    now = int(now or time.time())
    total_minutes = max(1, int(_setting(c, 'rx_total_timeout_minutes', 60)))
    ids = [r[0] for r in c.execute(
        "SELECT DISTINCT cl.prescription_id FROM rx_claims cl "
        "JOIN prescriptions p ON p.id=cl.prescription_id "
        "WHERE cl.status='active' AND (cl.expires_at<=? OR p.created_at<=?) "
        "AND NOT EXISTS (SELECT 1 FROM rx_direct d WHERE d.prescription_id=cl.prescription_id)",
        (now, now-total_minutes*60)).fetchall()]
    # عروض البث المفتوحة التي بلغت سقف الأمان بلا قبول: تُغلق ويُبلَّغ العميل.
    for (rid,) in c.execute("SELECT DISTINCT o.prescription_id FROM rx_offers o JOIN prescriptions p ON p.id=o.prescription_id WHERE o.state='open' AND p.status!='closed' AND p.created_at<=? AND NOT EXISTS (SELECT 1 FROM rx_direct d WHERE d.prescription_id=o.prescription_id)", (now-total_minutes*60,)).fetchall():
        if rid not in ids: ids.append(rid)
    for rid in ids:
        _claim_next(c, rid, now)
        active = c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (rid, now)).fetchone()
        if active:
            continue
        p = c.execute("SELECT customer_id,created_at FROM prescriptions WHERE id=?", (rid,)).fetchone()
        if not p:
            continue
        overall = aggregate_status(c, rid)
        if overall == 'complete':
            continue
        if now >= int(p['created_at']) + total_minutes * 60:
            _end_notice(c, rid, now, deadline=True)
        else:
            # لا نعلن تعذّر الاستكمال بينما رد بانتظار اعتماد الإدارة.
            pending_review = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='pending' LIMIT 1", (rid,)).fetchone()
            candidates = _claim_candidates(c, rid)
            untried = [pid for pid in candidates if not c.execute(
                "SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rid, pid)).fetchone()]
            open_offer = c.execute("SELECT 1 FROM rx_offers WHERE prescription_id=? AND state='open' LIMIT 1", (rid,)).fetchone()
            if not pending_review and not untried and not open_offer:
                _end_notice(c, rid, now)
    if ids: c.commit()
    return len(ids)


def stuck_direct_alerts(c, now=None):
    """م89: روشتة مثبتة على صيدلية مش معتمدة (اتوقفت أو اتحذفت) = محتاجة تدخل، مش معلقة بصمت.
    إشعار واحد لكل (روشتة) لكل حساب أدمن/موظف، وبيتكرر لو ظهرت صيدلية تانية متوقفة لنفس الروشتة بعد إصلاحها."""
    now = int(now or time.time())
    rows = c.execute("SELECT d.prescription_id,d.provider_id FROM rx_direct d JOIN prescriptions p ON p.id=d.prescription_id "
                     "LEFT JOIN providers pr ON pr.user_id=d.provider_id "
                     "WHERE p.status!='closed' AND COALESCE(pr.status,'')!='approved'").fetchall()
    n = 0
    for row in rows:
        rid, pid = int(row[0]), int(row[1])
        if c.execute("SELECT 1 FROM notifications WHERE kind='admin.rx_direct_stuck' AND ref_type='prescription' AND ref_id=? AND body LIKE ?", (rid, "%%#%d)%%" % pid)).fetchone():
            continue
        for a in c.execute("SELECT id FROM users WHERE role IN ('admin','staff')").fetchall():
            _notify(c, a[0], "admin.rx_direct_stuck", "روشتة موجهة لصيدلية متوقفة",
                    "روشتة #%d — الصيدلية المستهدفة (#%d) مش معتمدة، محتاجة تدخل" % (rid, pid), "admin:rx", rid)
        n += 1
    if n: c.commit()
    return n


def auto_forward(c, rx_id):
    """التوزيع الآلي يظل مغلقًا افتراضيًا. عند تفعيله تُمنح صيدلية واحدة الحجز لمدة 10 دقائق؛
    إذا لم ترد، يعيد العامل توزيع الطلب على الصيدلية التالية دون حذف الردود السابقة.
    إعداد rx_claim_mode=1 يظل كافيًا لتشغيل مسار الحجز القديم حتى إن كان المفتاح العام مغلقًا.
    """
    try:
        r = c.execute("SELECT region_id FROM prescriptions WHERE id=? AND status='pending' AND (file_id IS NOT NULL OR (kind='item' AND EXISTS (SELECT 1 FROM rx_prescription_items i WHERE i.prescription_id=prescriptions.id)))", (rx_id,)).fetchone()
        if not r: return 0
        if _setting(c, "rx_claim_mode", 0) != 1 and _setting(c, "rx_auto_forward", 0) != 1:
            return 0
        if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
        assigned = _claim_next(c, rx_id)
        if not assigned:
            active = c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (rx_id, int(time.time()))).fetchone() or c.execute("SELECT 1 FROM rx_offers WHERE prescription_id=? AND state='open' LIMIT 1", (rx_id,)).fetchone()
            pending_review = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='pending' LIMIT 1", (rx_id,)).fetchone()
            candidates = _claim_candidates(c, rx_id)
            untried = [pid for pid in candidates if not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? AND provider_id=?", (rx_id, pid)).fetchone()]
            if not active and not pending_review and not untried:
                _end_notice(c, rx_id, int(time.time()), fallback=('rx.no_pharmacy', 'تعذّر استكمال الأصناف',
                            'لم نعثر على صيدلية مشاركة مؤهلة حاليًا. الردود السابقة محفوظة ويمكنك مراجعتها أو المحاولة لاحقًا.'))
        c.commit()
        return 1 if assigned else 0
    except Exception:
        try: c.rollback()
        except Exception: pass
        return 0


def quotes_for(c, rx_id, approved_only=True):
    """تسعيرات الروشتة المعتمدة من الإدارة فقط (ما لم يُطلب غير ذلك) مرتبة: كاملة متوفرة (الأرخص أولًا) ← جزئية ← غير متوفر/يحتاج تأكيد. بلا هواتف."""
    fresh_cut = time.time() - _setting(c, "stock_fresh_hours", STOCK_FRESH_HOURS_DEFAULT) * 3600
    rows = c.execute("SELECT x.provider_id,COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,p.address,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name,x.status,x.price,x.note,x.updated_at,"
                     "(SELECT d.order_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=x.prescription_id AND d.provider_id=x.provider_id AND o.status!='cancelled' ORDER BY d.order_id DESC LIMIT 1) delivery_order_id "
                     "FROM prescription_responses x JOIN providers p ON p.user_id=x.provider_id JOIN regions g ON g.id=p.region_id WHERE x.prescription_id=? AND p.status='approved'" + (" AND x.review='approved'" if approved_only else ""), (rx_id,)).fetchall()
    items = {}
    for i in c.execute("SELECT i.provider_id,i.line_no,i.name,i.qty,i.unit_price,i.available,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? ORDER BY i.provider_id,i.line_no", (rx_id,)):
        items.setdefault(i["provider_id"], []).append({"name": i["name"], "qty": i["qty"], "unit_price": i["unit_price"], "available": bool(i["available"]), "item_status": i["item_status"]})
    out = []
    for r in rows:
        d = dict(r); d["items"] = items.get(r["provider_id"], []); d["fresh"] = r["updated_at"] > fresh_cut
        d["complete"] = r["status"] == "available"
        d["partial"] = r["status"] == "needs_confirmation" and any(i["available"] for i in d["items"])
        d["missing"] = [i["name"] for i in d["items"] if i.get("item_status") != "available"]
        _req = requested_items(c, rx_id, r["provider_id"])
        d["requested_items_only"] = bool(_req)
        d["scope_label"] = "رد على الأصناف الناقصة فقط" if d["requested_items_only"] else "رد على الروشتة"
        out.append(d)
    rank = lambda d: (0 if d["complete"] and d["fresh"] else 1 if d["complete"] else 2 if d["partial"] else 3, -sum(1 for i in d.get("items", []) if i["available"]) if d["partial"] else (d["price"] if d["price"] is not None else 0), d["updated_at"] if d["partial"] else -d["updated_at"])
    out.sort(key=rank)
    best = next((d for d in out if d["complete"] and d["fresh"] and d["price"]), None)
    for d in out: d["cheapest"] = d is best
    return out


def customer_quotes(c, rx_id, now=None):
    """المرحلة 56: ما يراه العميل. في وضع البحث التلقائي الردود الجزئية تتحفظ ولا تظهر أثناء البحث؛
    عند نهايته يظهر أفضل رد جزئي فقط (مع أي رد كامل، ومن قُبل جزئيًا أو له طلب توصيل). خارج هذا الوضع: السلوك القديم."""
    now = int(now or time.time())
    quotes = quotes_for(c, rx_id)
    if not _claim_mode_for_request(c, rx_id): return quotes
    st = search_state(c, rx_id, now)
    keep = lambda d: d["complete"] or d.get("delivery_order_id")
    if st in ("searching", "awaiting_partial_approval"):
        return [d for d in quotes if keep(d)]
    if st == "complete" and any(d["complete"] for d in quotes):
        # phase-64: وصل رد كامل ← الجزئي ما يظهرش جنبه (إلا اللي له طلب توصيل قائم). لو الاكتمال جاي من تجميع بحث نواقص فرعي (مفيش رد كامل واحد هنا) نسيب الردود زي ما هي.
        return [d for d in quotes if keep(d) or not d["partial"]]
    if st in ("ended_partial", "partial_accepted"):
        bp = best_partial(c, rx_id)
        acc = c.execute("SELECT provider_id FROM rx_partial_accepts WHERE prescription_id=?", (rx_id,)).fetchone()
        ids = {int(bp["provider_id"])} if bp else set()
        if acc: ids.add(int(acc[0]))
        return [d for d in quotes if keep(d) or not d["partial"] or int(d["provider_id"]) in ids]
    return quotes


def hidden_provider_ids(c, rx_id, now=None):
    """phase-61: الصيدليات اللي ردّها معتمد لكنه مخفي عن العميل حاليًا (رد جزئي أثناء البحث). بيتستخدم لتصفية `responses` في قائمة العميل فالعدّاد «ردّت N» ما يعدّش الردود المخفية."""
    vis = {int(d["provider_id"]) for d in customer_quotes(c, rx_id, now)}
    return {int(d["provider_id"]) for d in quotes_for(c, rx_id)} - vis


def customer_stage(c, rx_id, status, now=None, pins=None):
    """phase-59: المرحلة اللي العميل يشوفها. «وصلت ردود» ما تظهرش إلا لو في رد ظاهر له فعلًا؛ الرد الجزئي المخفي أثناء البحث يفضل «عند الصيدليات»."""
    st = stage_of(c, rx_id, status)
    if st == "quoted" and not customer_quotes(c, rx_id, now): return "at_pharmacies"
    if st in ("at_pharmacies", "review") and _claim_mode_for_request(c, rx_id, pins) and search_state(c, rx_id, now, pins) == "ended_none": return "search_ended"  # قراره 15:44: قايمة العميل بطلت «عند الصيدليات» بعد انتهاء البحث بلا رد — مفتاح جديد ترجمته في index.js
    return st


def partial_delivery_enabled(c):
    """مفتاح توصيل العرض الجزئي وردود بحوث النواقص (قراره 15:44): مطفي افتراضيًا، ويتفتح على نسخة الاختبار من /admin/settings."""
    return _setting(c, "rx_partial_delivery", 0) == 1


def partial_delivery_ok(c, rx_id, provider_id, now=None):
    """استثناء بوابة «الصيدلية لم تعد مخوّلة»: الصيدلية مقبول عرضها الجزئي (rx_partial_accepts)، أو هي صاحبة أفضل عرض جزئي بعد نهاية البحث. لا شيء أوسع من كده."""
    if not partial_delivery_enabled(c): return False
    if c.execute("SELECT 1 FROM rx_partial_accepts WHERE prescription_id=? AND provider_id=?", (rx_id, int(provider_id))).fetchone(): return True
    if search_state(c, rx_id, now) in ("ended_partial", "partial_accepted"):
        bp = best_partial(c, rx_id)
        return bool(bp) and int(bp["provider_id"]) == int(provider_id)
    return False


RESEARCH_MAX = 3            # ناديا 4:08: سقف 3 جولات إعادة لكل روشتة — كل جولة بتعيد إشعار الصيدليات
RESEARCH_COOLDOWN = 600     # وكولداون 10 دقايق بين جولة وجولة

def research_state(c, rx_id):
    """عدّاد جولات «ابحث تاني» وآخر ضغطة — يُحسب من صفوف rx.research في سجل التدقيق (فحص كريم)، لا عمود منفصل ولا ذاكرة."""
    r = c.execute("SELECT COUNT(*) n, COALESCE(MAX(at),0) last FROM audit_log WHERE action='rx.research' AND target=?", (str(int(rx_id)),)).fetchone()
    return (int(r["n"]), int(r["last"]))

def research_left(c, rx_id):
    return max(0, RESEARCH_MAX - research_state(c, rx_id)[0])


def reply_in_live_cart(c, rx_id, provider_id):
    """حارس فلوس (طلب المدير 3:54): رد داخل طلب سلة حي (cart_rx_stops في cart_orders مش منتهٍ ولا ملغي، والوقفة غير مرفوضة) يمنع طلب توصيل منفصل لنفس الرد — وإلا العميل يدفع لمندوبين عن نفس الرد. جداول السلة مش على main، فالفحص بيتخطى بهدوء لحد ما موديول cart_rx يهبط. بيغطي الرد على الأصل وعلى بحث النواقص الفرعي (parent_prescription_id)."""
    if not c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='cart_rx_stops'").fetchone(): return False
    return bool(c.execute("SELECT 1 FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.provider_id=? AND (s.prescription_id=? OR s.parent_prescription_id=?) AND s.stop_status!='rejected' AND o.status NOT IN ('completed','cancelled') LIMIT 1", (int(provider_id), int(rx_id), int(rx_id))).fetchone())


def child_reply_source(c, parent_id, provider_id):
    """رد معتمد وظاهر للعميل من نفس الصيدلية على بحث نواقص فرعي مربوط بالأب؛ يرجّع id الفرع وإلا None. يشتغل فقط والمفتاح مفتوح."""
    if not partial_delivery_enabled(c): return None
    for r in c.execute("SELECT l.child_prescription_id FROM rx_search_links l JOIN prescription_responses x ON x.prescription_id=l.child_prescription_id AND x.provider_id=? AND x.review='approved' WHERE l.parent_prescription_id=? ORDER BY l.created_at DESC", (int(provider_id), parent_id)):
        cid = int(r[0])
        vq = next((x for x in customer_quotes(c, cid) if int(x["provider_id"]) == int(provider_id)), None)
        if vq and (vq["complete"] or vq["partial"]): return cid
    return None


def customer_aggregate(c, rx_id, now=None, pins=None):
    """phase-59: ملخص التوافر للعميل. أثناء البحث (أو بانتظار اعتماد رد) ما يتقالش «توافر جزئي» ولا «لا يوجد توافر مؤكد» لأن الردود دي لسه مخفية."""
    agg = aggregate_status(c, rx_id)
    if agg in ("partial", "unavailable") and _claim_mode_for_request(c, rx_id, pins) and search_state(c, rx_id, now, pins) in ("searching", "awaiting_partial_approval"): return "unknown"
    return agg


MONITOR_PAGE = 50


def reply_shape(c, rx_id, provider_id, resp_status=None, price=None, review=None, at=None):
    """شكل رد الصيدلية: كامل / جزئي / رفض، وكام صنف متاح من إجمالي بنود الرد — قراءة فقط. None لو مفيش رد.
    «كامل» = الرد status=available، «جزئي» = needs_confirmation، «رفض» = unavailable (نفس تصنيف MS في اللوحة)."""
    if not resp_status: return None
    rows = c.execute("SELECT COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) st FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=?", (int(rx_id), int(provider_id))).fetchall()
    total = len(rows)
    avail = sum(1 for r in rows if r[0] == "available")
    undecided = sum(1 for r in rows if r[0] == "needs_confirmation")
    shape = "refused" if resp_status == "unavailable" else ("full" if resp_status == "available" else "partial")
    return {"status": resp_status, "shape": shape, "available": avail, "total": total, "undecided": undecided,
            "price": price, "review": review, "at": at}


def monitor_row(c, rx_id, now=None, pins=None):
    """شاشة المتابعة (قراءة فقط): كل صيدلية ارتبطت بالروشتة وحالتها، وحالة البحث والنواقص. دوال قراءة فقط بلا أي كتابة ولا تجديد حجوزات."""
    now = int(now or time.time())
    p = c.execute("SELECT p.id,p.status,p.kind,p.created_at,p.note,p.file_id,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name,us.name customer FROM prescriptions p JOIN regions g ON g.id=p.region_id JOIN users us ON us.id=p.customer_id WHERE p.id=?", (rx_id,)).fetchone()
    if not p: return None
    d = dict(p); d["images"] = images_of(c, rx_id); d["stage"] = stage_of(c, rx_id, p["status"])
    ph = {}
    def slot(pid):
        if pid not in ph: ph[pid] = {"provider_id": pid, "pharmacy": None, "state": "received", "status": None, "price": None, "review": None, "replied_at": None, "seen_at": None, "reserved_until": None, "claimed_at": None}
        return ph[pid]
    for r in c.execute("SELECT provider_id FROM prescription_access WHERE prescription_id=?", (rx_id,)): slot(r[0])
    for r in c.execute("SELECT provider_id,seen_at FROM rx_seen WHERE prescription_id=?", (rx_id,)): slot(r[0])["seen_at"] = r[1]
    offers = {r[0]: r[1] for r in c.execute("SELECT provider_id,state FROM rx_offers WHERE prescription_id=?", (rx_id,))}
    attempts = {r[0]: r[1] for r in c.execute("SELECT provider_id,outcome FROM rx_claim_attempts WHERE prescription_id=?", (rx_id,))}
    claims = {}
    for r in c.execute("SELECT provider_id,status,claimed_at,expires_at FROM rx_claims WHERE prescription_id=? ORDER BY id", (rx_id,)): claims[r[0]] = r  # آخر حجز للصيدلية
    resp = {r["provider_id"]: r for r in c.execute("SELECT provider_id,status,price,review,updated_at FROM prescription_responses WHERE prescription_id=?", (rx_id,))}
    for pid in set(offers) | set(attempts) | set(claims) | set(resp): slot(pid)
    regions = {}
    if ph:
        _q = ",".join("?" * len(ph))
        for r in c.execute("SELECT p.user_id,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name FROM providers p LEFT JOIN regions g ON g.id=p.region_id WHERE p.user_id IN (%s)" % _q, tuple(ph)):
            regions[int(r[0])] = r[1]
    for pid, e in ph.items():
        nm = c.execute("SELECT name_ar FROM providers WHERE user_id=?", (pid,)).fetchone(); e["pharmacy"] = nm[0] if nm else "#%d" % pid
        e["region"] = regions.get(int(pid)) or ""
        cl = claims.get(pid)
        if cl: e["claimed_at"] = cl["claimed_at"]
        if pid in resp:
            r = resp[pid]; e.update(state="replied", status=r["status"], price=r["price"], review=r["review"], replied_at=r["updated_at"])
        elif cl and cl["status"] == "active" and int(cl["expires_at"]) > now: e.update(state="reserved", reserved_until=int(cl["expires_at"]))
        elif offers.get(pid) == "declined" or attempts.get(pid) == "declined": e["state"] = "declined"
        elif offers.get(pid) == "open": e["state"] = "offered"
        elif cl and cl["status"] in ("active", "expired", "released"): e.update(state="claim_expired", reserved_until=int(cl["expires_at"]))  # released = الصيدلية اعتذرت والحجز اتحرر فورًا
        elif offers.get(pid) == "admin_direct": e["state"] = "admin_direct"
        elif offers.get(pid) == "withdrawn": e["state"] = "withdrawn"
        elif offers.get(pid) == "taken": e["state"] = "taken"
        elif offers.get(pid) == "expired": e["state"] = "offer_expired"
        # شكل الرد (كامل/جزئي/رفض + كام صنف متاح من الإجمالي) — عشان سطر الصيدلية يقول كل حاجة في مكان واحد
        e["reply"] = reply_shape(c, rx_id, pid, e.get("status"), e.get("price"), e.get("review"), e.get("replied_at"))
    _pin = rx_pin(c, rx_id, pins)
    if _pin is not None and _pin in ph and ph[_pin]["state"] == "received": ph[_pin]["state"] = "direct"
    d["pharmacies"] = sorted(ph.values(), key=lambda x: (x["pharmacy"] or "", x["provider_id"]))
    d["routing"] = rx_route(c, rx_id, pins)
    d["direct_provider_id"] = _pin
    d["search_state"] = search_state(c, rx_id, now, pins)
    d["aggregate_status"] = aggregate_status(c, rx_id)
    rem = _remaining_items(c, rx_id)
    if rem is None:  # لا قائمة أصناف مرجعية للروشتة: النواقص = غير المتوفر/غير المحسوم في أفضل عرض جزئي معتمد
        bp = best_partial(c, rx_id); rem = (bp["unavailable"] + bp["undecided"]) if bp else []
    d["missing_items"] = [dict(name=i["name"], qty=i["qty"]) for i in rem]
    link = c.execute("SELECT parent_prescription_id FROM rx_search_links WHERE child_prescription_id=?", (rx_id,)).fetchone()
    d["parent_id"] = link[0] if link else None
    kids = []
    for k in c.execute("SELECT child_prescription_id,search_kind,created_at FROM rx_search_links WHERE parent_prescription_id=? ORDER BY created_at,child_prescription_id", (rx_id,)).fetchall():
        cs = c.execute("SELECT status FROM prescriptions WHERE id=?", (k[0],)).fetchone()
        kids.append({"id": k[0], "search_kind": k[1], "created_at": k[2], "status": cs[0] if cs else None, "search_state": search_state(c, k[0], now),
                     "replies": c.execute("SELECT COUNT(*) FROM prescription_responses WHERE prescription_id=?", (k[0],)).fetchone()[0],
                     "items": [dict(name=i["name"], qty=i["qty"]) for i in c.execute("SELECT name,qty FROM rx_prescription_items WHERE prescription_id=? ORDER BY line_no", (k[0],))]})
    d["missing_searches"] = kids
    return d


def monitor_list(c, status="all", before=None, now=None):
    now = int(now or time.time())
    where, args = ["p.archived_at IS NULL"], []  # المؤرشفة بتخرج من شاشة المتابعة (الصفوف باقية، العرض بس)
    if status != "all": where.append("p.status=?"); args.append(status)
    if before: where.append("p.id<?"); args.append(int(before))
    sql = "SELECT p.id FROM prescriptions p WHERE " + " AND ".join(where) + " ORDER BY p.id DESC LIMIT ?"
    ids = [r[0] for r in c.execute(sql, tuple(args) + (MONITOR_PAGE + 1,))]
    more = len(ids) > MONITOR_PAGE; ids = ids[:MONITOR_PAGE]
    total = c.execute("SELECT COUNT(*) FROM prescriptions WHERE archived_at IS NULL" + (" AND status=?" if status != "all" else ""), (status,) if status != "all" else ()).fetchone()[0]
    pins = pins_map(c, ids)
    return {"items": [monitor_row(c, i, now, pins) for i in ids], "has_more": more, "next_before": ids[-1] if more else None, "total": total, "page_size": MONITOR_PAGE}


def rx_attention(c, rx_id, now=None, pins=None):
    """قراءة فقط: هل الروشتة محتاجة تدخل فعلًا، وليه؟ القرار من حالة البحث الحقيقية (ردود/حجز/عروض/مهلة)،
    مش من prescriptions.status لوحده — محرك الحجز بيرجّع status='pending' لما مفيش رد معتمد، فكانت روشتات
    صيدليات ردت عليها (أو البحث فيها خلص) بتتعلَّم «لسه ما اتوزعتش» وتفضل في قايمة «محتاج تدخل» للأبد."""
    now = int(now or time.time())
    p = c.execute("SELECT id,status,created_at,region_id,archived_at FROM prescriptions WHERE id=?", (int(rx_id),)).fetchone()
    out = {"needs": None, "key": None, "search_state": None}
    if not p or p["archived_at"]: return out
    st = p["status"]
    if st in ("closed", "archived"): return out
    mins = max(0, int((now - int(p["created_at"] or 0)) / 60))
    pin = rx_pin(c, rx_id, pins)
    if pin is not None and not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (pin,)).fetchone():
        return {**out, "needs": "الصيدلية المستهدفة (توجيه مباشر) مش معتمدة — محتاجة تدخل", "key": "pin_unapproved"}
    rr = c.execute("SELECT COUNT(*) n,SUM(CASE WHEN review='pending' THEN 1 ELSE 0 END) pend,MAX(updated_at) last FROM prescription_responses WHERE prescription_id=?", (rx_id,)).fetchone()
    replies = int(rr["n"] or 0); pending_review = int(rr["pend"] or 0)
    if pending_review:
        return {**out, "needs": "رد صيدلية بانتظار اعتماد الإدارة من %d دقيقة" % _mins_between(now, rr["last"]), "key": "review_pending"}
    ss = search_state(c, rx_id, now, pins) if st in ("pending", "forwarded") else None
    out["search_state"] = ss
    if replies: return {**out, "key": "has_reply"}  # فيه رد فعلًا — مفيش تدخل مطلوب، القرار للعميل/الأدمن على الرد نفسه
    if c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (rx_id, now)).fetchone():
        return {**out, "key": "reserved"}  # صيدلية حاجزة الطلب — مش سكوت
    # «البحث عمره ما بدأ» ≠ «البحث خلص ومفيش». روشتة من غير أي عرض ولا محاولة ولا إرسال لصيدلية
    # كانت بتتقرأ ended_none (المهلة عدّت ومفيش حجز/عرض) فتخرج من «محتاج تدخل» وهي أخطر حالة: واقفة ومحدش شافها.
    never_started = (not c.execute("SELECT 1 FROM rx_offers WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone()
                     and not c.execute("SELECT 1 FROM rx_claim_attempts WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone()
                     and not c.execute("SELECT 1 FROM prescription_access WHERE prescription_id=? LIMIT 1", (rx_id,)).fetchone())
    if ss in ("complete", "partial_accepted", "ended_partial", "ended_none") and not (never_started and st == "pending"):
        return {**out, "key": "search_ended"}  # البحث خلص فعلًا (ولو بلا رد) — حالة منتهية مش «محتاجة تدخل»
    if st == "pending":
        if distribution_mode(c) == "auto" and not _distribution_eligible(c, p["region_id"]):
            return {**out, "needs": "مفيش صيدلية مؤهلة للتوزيع في منطقة الروشتة", "key": "no_eligible"}
        if mins >= 15: return {**out, "needs": "لسه ما اتوزعتش من %d دقيقة" % mins, "key": "not_distributed"}
        return out
    if st == "forwarded":
        if ss == "searching" and mins >= 20:
            return {**out, "needs": "من غير رد صيدلية من %d دقيقة" % mins, "key": "no_reply"}
        if ss == "not_enabled" and mins >= 20:
            return {**out, "needs": "مستنية تحويل إداري من %d دقيقة" % mins, "key": "manual_wait"}
    return out


def _mins_between(now, at):
    try: return max(0, int((int(now) - int(at or 0)) / 60))
    except (TypeError, ValueError): return 0


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب. الأخطاء تُرجَع مباشرة عبر h.send."""
    if not path.startswith(("/api/provider/prescriptions/", "/api/medical/prescriptions/", "/api/admin/prescriptions/", "/api/admin/rx/")): return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    now = int(time.time())

    # ---------- صيدلية ----------
    if path.startswith("/api/provider/prescriptions/") and (_setting(c, "rx_claim_mode", 0) == 1 or _setting(c, "rx_auto_forward", 0) == 1):
        refresh_claims(c, now); c.commit()
    m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/(accept|decline)", path)
    if m and method == "POST":
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب الصيدلية غير معتمد")
        rid = int(m[1])
        _pin = rx_pin(c, rid)
        if _pin is not None and int(_pin) == int(u["id"]):
            h.send(409, {"code": "ROUTED_DIRECT", "error": "الروشتة موجهة لصيدليتك مباشرة — سعّرها من غير حجز"}); return True
        try:
            if m[2] == "accept":
                r = accept_offer(c, rid, u["id"], now); c.commit()
                h.send(200, {"ok": True, "expires_at": r["expires_at"], "claim_minutes": int(_setting(c, 'rx_claim_timeout_minutes', 10)), "requested_items": requested_items(c, rid, u["id"])}); return True
            decline_offer(c, rid, u["id"], now); c.commit()
            h.send(200, {"ok": True}); return True
        except OfferError as e:
            try: c.rollback()
            except Exception: pass
            return err(e.code, e.msg)
    m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/release-claim", path)
    if m and method == "POST":
        # اعتذار صيدلية حاملة حجز (D-05): نفس شروط مسار accept/decline، وبيحرر الحجز فورًا.
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب الصيدلية غير معتمد")
        rid = int(m[1])
        try:
            r = release_claim(c, rid, u["id"], now); c.commit()
            h.send(200, {"ok": True, "next_provider": r["next_provider"]}); return True
        except OfferError as e:
            try: c.rollback()
            except Exception: pass
            return err(e.code, e.msg)
    m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/quote", path)
    if m:
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب الصيدلية غير معتمد")
        rid = int(m[1])
        rx = c.execute("SELECT p.id,p.status,p.created_at,p.file_id FROM prescription_access a JOIN prescriptions p ON p.id=a.prescription_id WHERE a.prescription_id=? AND a.provider_id=?", (rid, u["id"])).fetchone()
        _pin = rx_pin(c, rid)
        if _pin is not None and int(_pin) != int(u["id"]):
            # 403 للصيدلية المرتبطة بالروشتة بس؛ صيدلية مالهاش صلاحية تاخد 404 زي قبل كده (ما نكشفش وجودها)
            if c.execute("SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?", (rid, u["id"])).fetchone():
                h.send(403, {"code": "ROUTED_DIRECT_OTHER", "error": "الروشتة موجهة لصيدلية تانية — مش مسموح لك ترد عليها"}); return True
        if _claim_mode_for_request(c, rid):
            claim = c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND provider_id=? AND status='active' AND expires_at>?", (rid, u["id"], now)).fetchone()
            if not claim:
                # وضع الحجز: الصيدلية اللي عندها access بس من غير حجز نشط تاخد عقد واضح بدل 404 مبهم
                if rx and rx["status"] != "closed":
                    h.send(409, {"code": "CLAIM_REQUIRED", "error": "احجز الروشتة الأول (استلام) وبعدها سعّرها"}); return True
                return err(404, "انتهت مهلة حجز الطلب أو لم يعد مخصصًا لصيدليتك")
        if not rx or rx["status"] == "closed" or (rx["file_id"] is None and not c.execute("SELECT 1 FROM rx_prescription_items WHERE prescription_id=? LIMIT 1", (rid,)).fetchone()): return err(404, "غير موجود")
        if method == "GET":
            its = [dict(i) for i in c.execute("SELECT i.name,i.qty,i.unit_price,i.available,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (rid, u["id"]))]
            r = c.execute("SELECT status,price,note,updated_at,review,review_reason FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rid, u["id"])).fetchone()
            scope = requested_items(c, rid, u["id"])
            c.execute("INSERT OR IGNORE INTO rx_seen VALUES(?,?,?)", (rid, u["id"], now)); c.commit()
            _resp = dict(r) if r else None
            _complete = bool(_resp and _resp.get("status") == "available")
            h.send(200, {"items": its, "requested_items": scope, "response": _resp, "images": images_of(c, rid),
                         "complete": _complete, "missing_items": [i["name"] for i in its if i.get("item_status") != "available"],
                         "can_search_missing": bool(_resp) and not _complete,
                         "scope_label": "رد على الأصناف الناقصة فقط" if scope else "رد على الروشتة"}); return True
        if method == "POST":
            if rx["created_at"] < now - _setting(c, "rx_expire_days", EXPIRE_DAYS_DEFAULT) * 86400: return err(409, "انتهت صلاحية هذه الروشتة")
            d = h.body()
            # الأصناف اللي الصيدلية قالت إنها مش متاحة (قبل ما وضع البحث التلقائي يشيلها من القايمة) — دي أساس «الناقص».
            _declared_missing = [str(x.get("name") or "").strip() for x in (d.get("items") or []) if isinstance(x, dict)
                                 and str(x.get("item_status", "")).strip().lower() in ("unavailable", "needs_confirmation") and str(x.get("name") or "").strip()]
            claim_mode = _claim_mode_for_request(c, rid)
            # المرحلة 56: اختيار الصيدلية الصريح — "full" (الروشتة كاملة ← إرسال) أو "partial" (تم إرسال المتاح وسيتم توفير الناقص).
            # الاسم القديم confirm_all=true يُعامَل كـ "full" للتوافق مع الواجهات القديمة (الوضع القديم: حالة لكل بند).
            send_mode = str(d.get("send_mode") or "").strip().lower()
            explicit = bool(send_mode)
            if not send_mode and d.get("confirm_all") in (True, 1, "1", "true", "on"): send_mode = "full"
            if send_mode not in ("", "full", "partial"): return err(400, "اختيار الإرسال غير صالح")
            raw_items = d.get("items")
            if claim_mode and explicit and isinstance(raw_items, list):
                # الوضع الجديد: الصيدلية تكتب المتاح فقط بلا حالة لكل صنف؛ كل بند مكتوب = متاح، وعدد البنود هو مقياس أفضل رد جزئي.
                raw_items = [dict(x, item_status="available", available=True) for x in raw_items if isinstance(x, dict) and str(x.get("item_status", "")).strip().lower() not in ("unavailable", "needs_confirmation")]
            try: items, total = _clean_items(raw_items)
            except ValueError as e: return err(400, str(e))
            if total > MAX_TOTAL: return err(400, "الإجمالي كبير جدًا")
            st = _status_for(items); note = str(d.get("note") or "")[:300]
            if claim_mode and explicit: st = "available" if send_mode == "full" else "needs_confirmation"
            scope = requested_items(c, rid, u["id"]) if claim_mode else []
            if scope:
                from collections import Counter
                expected = Counter((_norm_item(x["name"]), int(x["qty"])) for x in scope)
                supplied = Counter((_norm_item(x["name"]), int(x["qty"])) for x in items)
                if explicit and send_mode == "partial":
                    if not (supplied - expected == Counter()) or not supplied: return err(400, "سعّر من الأصناف المحددة فقط، وبنفس الكميات")
                elif expected != supplied: return err(400, "سعّر الأصناف الناقصة المحددة فقط، وبنفس الكميات")
            if claim_mode and not explicit:
                if not send_mode:
                    if st == "available": return err(400, "اختر: الروشتة كاملة ← إرسال، أو تم إرسال المتاح وسيتم توفير الناقص")
                    send_mode = "partial"
                if send_mode == "full" and st != "available":
                    return err(400, "الروشتة كاملة تتطلب توافر كل الأصناف؛ اختر «تم إرسال المتاح وسيتم توفير الناقص»")
                if send_mode == "partial" and st == "available":
                    return err(400, "كل الأصناف متوفرة؛ اختر «الروشتة كاملة ← إرسال»")
            if _phone_in(note) or any(_phone_in(i["name"]) for i in items): return err(400, "ممنوع كتابة أرقام هاتف في التسعيرة، التواصل يتم عبر لاقينو")
            if claim_mode and not explicit and not scope and not _expected_items(c, rid):
                active = c.execute("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", (rid,)).fetchone()
                if active and int(active["provider_id"]) == int(u["id"]):
                    c.executemany("INSERT OR IGNORE INTO rx_prescription_items(prescription_id,line_no,name,qty,created_at) VALUES(?,?,?,?,?)", [(rid, i["line_no"], i["name"], i["qty"], now) for i in items])
            c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(prescription_id,provider_id) DO UPDATE SET status=excluded.status,price=excluded.price,note=excluded.note,updated_at=excluded.updated_at",
                      (rid, u["id"], st, total if any(i["available"] for i in items) else None, note, now))
            c.execute("DELETE FROM rx_quote_item_status WHERE prescription_id=? AND provider_id=?", (rid, u["id"]))
            c.execute("DELETE FROM rx_quote_items WHERE prescription_id=? AND provider_id=?", (rid, u["id"]))
            c.executemany("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,?,?,?)", [(rid, u["id"], i["line_no"], i["name"], i["qty"], i["unit_price"], i["available"]) for i in items])
            c.executemany("INSERT INTO rx_quote_item_status(prescription_id,provider_id,line_no,item_status) VALUES(?,?,?,?)", [(rid, u["id"], i["line_no"], i["item_status"]) for i in items])
            c.execute("INSERT OR IGNORE INTO rx_seen VALUES(?,?,?)", (rid, u["id"], now))
            review = "pending"
            if _setting(c, "rx_manual_review", 0) != 1:
                # المرحلة 54: اعتماد تلقائي فوري؛ نفس منطق الحجز والنواقص الذي كان يعمل بعد اعتماد الإدارة اليدوي.
                c.execute("UPDATE prescription_responses SET review='approved',review_reason=NULL,reviewed_at=?,reviewed_by=NULL WHERE prescription_id=? AND provider_id=?", (now, rid, u["id"]))
                review = "approved"
                if claim_mode: advance_claim_after_review(c, rid, u["id"], st, now, decision="approved")
                cust = c.execute("SELECT customer_id FROM prescriptions WHERE id=?", (rid,)).fetchone()
                if cust and (not claim_mode or st == "available"): _notify(c, cust["customer_id"], "rx.quote", "وصلك رد على روشتتك", "روشتة #%d — راجع الردود" % rid, "medical", rid)
            # بند 1: الرد لازم يقول صريح إنه كامل ولا ناقص، ومين الأصناف الناقصة — التطبيق بيبني عليه قرار
            # «إرسال الأصناف الناقصة لصيدلية تانية»، فممنوع يفضل مجرد status='available' بلا flag.
            complete = (st == "available")
            missing_items = list(_declared_missing) + [i["name"] for i in items if i.get("item_status") != "available" or not i.get("available")]
            if complete: missing_items = []  # الرد الكامل = كل حاجة متوفرة، مهما كانت الحالة القديمة
            if not complete:  # في وضع البحث التلقائي الصيدلية بتكتب المتاح بس، فالناقص = المطلوب منها ناقص اللي كتبته
                _exp = scope or (_expected_items(c, rid) or [])
                _have = {_norm_item(i["name"]) for i in items if i["available"]}
                for _x in _exp:
                    if _norm_item(_x["name"]) not in _have and _x["name"] not in missing_items: missing_items.append(_x["name"])
            c.commit(); h.send(200, {"ok": True, "status": st, "total": total, "review": review, "send_mode": send_mode or None,
                                     "complete": complete, "partial": (not complete) and any(i["available"] for i in items),
                                     "missing_items": missing_items, "items_count": len(items),
                                     "can_search_missing": (not complete),  # الرد الكامل = مفيش أصناف ناقصة → مفيش خيار «ابعت الناقص لصيدلية تانية»
                                     "scope_label": "رد على الأصناف الناقصة فقط" if scope else "رد على الروشتة"}); return True
        return err(404, "غير موجود")

    # ---------- عميل: بحث فرعي مستقل عن الأصناف الناقصة ----------
    m_child = re.fullmatch(r"/api/medical/prescriptions/(\d+)/missing-search", path)
    if m_child and method == "POST":
        if not u: return err(401, "سجّل الدخول أولًا")
        parent_id = int(m_child[1])
        parent = c.execute("SELECT id,region_id,status,created_at FROM prescriptions WHERE id=? AND customer_id=?", (parent_id, u["id"])).fetchone()
        if not parent: return err(404, "غير موجود")
        if parent["status"] == "closed": return err(409, "الطلب الأصلي مغلق")
        if not _claim_mode_for_request(c, parent_id): return err(409, "ميزة البحث التلقائي عن النواقص غير مفعّلة")
        # البحث الفرعي مسموح بعد انتهاء بحث الأصل (حتى لو بلغ سقف الأمان)؛ للطلب الفرعي مهلته الكلية الخاصة.
        # المرحلة 56: العميل يكتب الصنف الناقص بإيده أو يبعت صورته فقط (الصيدلية ما بتكتبش الناقص)؛ يمشي بنفس التوزيع والحجز والمهلة.
        if aggregate_status(c, parent_id) == "complete": return err(409, "تم استكمال الروشتة بالفعل")
        body = h.body()
        requested = body.get("items")
        cleaned = []
        if isinstance(requested, list) and requested:
            try: cleaned, _ = _clean_items([dict(x, item_status="unavailable") if isinstance(x, dict) and "item_status" not in x and "status" not in x and "available" not in x else x for x in requested])
            except (ValueError, TypeError): return err(400, "قائمة الأصناف غير صالحة")
            if any(_phone_in(x["name"]) for x in cleaned): return err(400, "ممنوع كتابة أرقام هاتف في اسم الصنف")
        raw_ids = body.get("file_ids") or []
        if not cleaned and not raw_ids: return err(400, "اكتب اسم الصنف الناقص أو ارفع صورته")
        if not isinstance(raw_ids, list) or len(raw_ids) > 1: return err(400, "يمكن إرفاق صورة واحدة واضحة للصنف الناقص")
        fids = []
        for x in raw_ids:
            try: fid = int(x) if not isinstance(x, bool) else None
            except (TypeError, ValueError): fid = None
            if fid is None or fid in fids: return err(400, "الصورة غير صالحة")
            if not c.execute("SELECT 1 FROM files WHERE id=? AND owner_id=?", (fid, u["id"])).fetchone(): return err(400, "ارفع الصورة من حسابك أولًا")
            if c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (fid,)).fetchone(): return err(400, "هذه الصورة ليست صورة دواء")
            if c.execute("SELECT 1 FROM prescriptions WHERE file_id=? UNION SELECT 1 FROM rx_images WHERE file_id=?", (fid, fid)).fetchone(): return err(409, "الصورة مستخدمة بالفعل؛ ارفع صورة منفصلة للصنف")
            fids.append(fid)
        check = c.execute("SELECT 1 FROM rx_search_links WHERE parent_prescription_id=? LIMIT 1", (parent_id,)).fetchone()
        # Allow multiple historical child searches, but don't create duplicate active searches for the same parent.
        if c.execute("SELECT 1 FROM rx_search_links l WHERE l.parent_prescription_id=? AND (EXISTS (SELECT 1 FROM rx_claims cl WHERE cl.prescription_id=l.child_prescription_id AND cl.status='active' AND cl.expires_at>?) OR EXISTS (SELECT 1 FROM prescription_responses pr WHERE pr.prescription_id=l.child_prescription_id AND pr.review='pending'))", (parent_id, now)).fetchone():
            return err(409, "يوجد بحث فرعي قيد المعالجة أو المراجعة؛ انتظر اكتماله قبل إنشاء بحث آخر")
        if c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active' AND expires_at>?", (parent_id, now)).fetchone():
            return err(409, "انتظر انتهاء أو إكمال المحاولة الحالية قبل بدء بحث فرعي")
        if open_prescription_count(c, u["id"]) >= 5:
            return err(429, "لديك 5 طلبات روشتة مفتوحة بالفعل؛ أكمل أو أغلق طلبًا سابقًا أولًا")
        cur = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,created_at,kind) VALUES(?,?,?,?,?,'item')", (u["id"], parent["region_id"], fids[0] if fids else None, ("بحث نواقص للروشتة #%d — " % parent_id) + str(body.get("note") or "").strip()[:200], now))
        child_id = int(cur.lastrowid)
        c.execute("INSERT INTO rx_search_links(parent_prescription_id,child_prescription_id,search_kind,created_at) VALUES(?,?,?,?)", (parent_id, child_id, "item_photo" if fids else "typed_items", now))
        if fids: set_images(c, child_id, fids)
        if cleaned: c.executemany("INSERT INTO rx_prescription_items(prescription_id,line_no,name,qty,created_at) VALUES(?,?,?,?,?)", [(child_id, i, x["name"], x["qty"], now) for i, x in enumerate(cleaned, 1)])
        c.commit()
        assigned = auto_forward(c, child_id)
        c.commit()
        h.send(201, {"ok": True, "id": child_id, "parent_prescription_id": parent_id, "kind": "item", "search_kind": "item_photo" if fids else "typed_items", "provider_assigned": bool(assigned), "items": [{"name": x["name"], "qty": x["qty"]} for x in cleaned]}); return True

    m_ap = re.fullmatch(r"/api/medical/prescriptions/(\d+)/accept-partial", path)
    if m_ap and method == "POST":
        if not u: return err(401, "سجّل الدخول أولًا")
        rid = int(m_ap[1])
        rx_ = c.execute("SELECT status FROM prescriptions WHERE id=? AND customer_id=?", (rid, u["id"])).fetchone()
        if not rx_: return err(404, "غير موجود")
        if rx_["status"] == "closed": return err(409, "الطلب مغلق")
        st = search_state(c, rid, now)
        if st not in ("ended_partial", "partial_accepted"): return err(409, "لا يوجد عرض جزئي نهائي للقبول بعد")
        bp = best_partial(c, rid)
        try: pid_ = int(h.body().get("provider_id"))
        except (TypeError, ValueError): return err(400, "حدد الصيدلية")
        if not bp or int(bp["provider_id"]) != pid_:
            old = c.execute("SELECT provider_id FROM rx_partial_accepts WHERE prescription_id=?", (rid,)).fetchone()
            if not (old and int(old[0]) == pid_): return err(409, "المعروض للقبول هو أفضل عرض جزئي فقط")
        old = c.execute("SELECT provider_id FROM rx_partial_accepts WHERE prescription_id=?", (rid,)).fetchone()
        if old and int(old[0]) != pid_: return err(409, "سبق قبول عرض جزئي آخر")
        if not old:
            c.execute("INSERT INTO rx_partial_accepts VALUES(?,?,?)", (rid, pid_, now))
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.partial_accepted", str(rid), json.dumps({"provider_id": pid_}), now))
        c.commit()
        msg = "تم تسجيل قبول العرض الجزئي. هذا لا يعني شراء الأدوية تلقائيًا؛ اضغط «ابحث عن صنف ناقص» لمتابعة البحث عن الأصناف الناقصة" + ("، أو اطلب التوصيل لاحقًا." if partial_delivery_enabled(c) else ".")  # قراره 15:44: نص الرسالة يسمّي الزرار بنفس اسمه في index.js (rxMissingBtn)؛ مراجعة كريم: الوعد بالتوصيل ميظهرش والمفتاح مطفي
        h.send(200, {"ok": True, "search_state": "partial_accepted", "message": msg}); return True

    m_children = re.fullmatch(r"/api/medical/prescriptions/(\d+)/children", path)
    if m_children and method == "GET":
        if not u: return err(401, "سجّل الدخول أولًا")
        parent_id = int(m_children[1])
        if not c.execute("SELECT 1 FROM prescriptions WHERE id=? AND customer_id=?", (parent_id, u["id"])).fetchone(): return err(404, "غير موجود")
        rows = c.execute("SELECT p.id,p.status,p.created_at,l.search_kind FROM rx_search_links l JOIN prescriptions p ON p.id=l.child_prescription_id WHERE l.parent_prescription_id=? ORDER BY l.created_at,p.id", (parent_id,)).fetchall()
        h.send(200, [dict(r) for r in rows]); return True

    # ---------- عميل ----------
    m = re.fullmatch(r"/api/medical/prescriptions/(\d+)/(quotes|close|remaining|research)", path)
    if m:
        if not u: return err(401, "سجّل الدخول أولًا")
        rid = int(m[1])
        rx = c.execute("SELECT id,status,created_at FROM prescriptions WHERE id=? AND customer_id=?", (rid, u["id"])).fetchone()
        if not rx: return err(404, "غير موجود")
        if m[2] == "quotes" and method == "GET":
            pend = c.execute("SELECT COUNT(*) FROM prescription_responses WHERE prescription_id=? AND review='pending'", (rid,)).fetchone()[0]
            hid = hidden_provider_ids(c, rid, now)  # phase-61: «ردّت N» ما تعدّش الرد الجزئي المخفي أثناء البحث
            ph = [{"pharmacy": t["pharmacy"], "seen": t["seen_at"] is not None, "quoted": t["review"] == "approved" and int(t["provider_id"]) not in hid} for t in tracking(c, rid)]
            total_minutes = int(_setting(c, 'rx_total_timeout_minutes', 60))
            elapsed = max(0, now - int(rx['created_at']))
            timed_out = elapsed >= total_minutes * 60
            quotes = customer_quotes(c, rid, now)
            if partial_delivery_enabled(c):  # قراره 15:44: ردود بحوث النواقص الفرعية تظهر ضمن عروض الأب — العرض فقط، customer_quotes/quotes_for لا تتغير؛ كل رد حامل delivery_source_id = id الفرع
                for _ch in c.execute("SELECT child_prescription_id FROM rx_search_links WHERE parent_prescription_id=? ORDER BY created_at", (rid,)):
                    for _q in customer_quotes(c, int(_ch[0]), now):
                        _q["delivery_source_id"] = int(_ch[0]); quotes.append(_q)
            bp = best_partial(c, rid); sstate = search_state(c, rid, now)
            _pin = rx_pin(c, rid)
            _pname = (c.execute("SELECT COALESCE(NULLIF(name_en,''),name_ar) FROM providers WHERE user_id=?", (_pin,)).fetchone() or [None])[0] if _pin else None
            h.send(200, {"id": rid, "status": rx["status"], "stage": customer_stage(c, rid, rx["status"], now), "images": images_of(c, rid), "quotes": quotes,
                 "routing": "direct" if _pin else rx_route(c, rid), "direct_pharmacy": ({"id": _pin, "name": _pname} if _pin else None),
                 "has_reply": bool(quotes) or bool(pend), "awaiting_reply": (not quotes) and not pend and not timed_out,  # بند 4: العميل يعرف إن الرد وصل بدل «بنستنى الرد»
                "partial_delivery_enabled": partial_delivery_enabled(c), "pending_review": pend, "pharmacies": ph, "timed_out": timed_out, "no_reply": timed_out and not quotes and not pend, "elapsed_seconds": elapsed, "total_timeout_minutes": total_minutes, "best_partial_provider_id": bp['provider_id'] if bp else None, "best_partial": bp if sstate in ("ended_partial", "partial_accepted") else None, "search_state": sstate, "completed": is_completed(c, rid), "completed_at": _completed_at(c, rid), "partial_accepted_provider_id": (lambda z: z[0] if z else None)(c.execute("SELECT provider_id FROM rx_partial_accepts WHERE prescription_id=?", (rid,)).fetchone()), "remaining_enabled": _claim_mode_for_request(c, rid), "aggregate_status": customer_aggregate(c, rid, now), "routing_state": routing_state(c, rid, now), "parent_prescription_id": (lambda z: z[0] if z else None)(c.execute("SELECT parent_prescription_id FROM rx_search_links WHERE child_prescription_id=?", (rid,)).fetchone()), "child_searches": [dict(x) for x in c.execute("SELECT p.id,p.status,p.created_at,l.search_kind FROM rx_search_links l JOIN prescriptions p ON p.id=l.child_prescription_id WHERE l.parent_prescription_id=? ORDER BY l.created_at,p.id", (rid,)).fetchall()], "remaining_items": _remaining_items(c, rid) or []}); return True
        if m[2] == "remaining" and method == "POST":
            if rx['status'] == 'closed': return err(409, 'الطلب مغلق بالفعل')
            if not _claim_mode_for_request(c, rid): return err(409, 'ميزة البحث عن باقي الأصناف غير مفعّلة بعد')
            total_minutes = int(_setting(c, 'rx_total_timeout_minutes', 60))
            if now - int(rx['created_at']) >= total_minutes * 60: return err(409, 'انتهت مهلة البحث الكلية لهذا الطلب')
            partial = c.execute("SELECT 1 FROM prescription_responses WHERE prescription_id=? AND review='approved' AND status IN('needs_confirmation','unavailable') LIMIT 1", (rid,)).fetchone()
            if not partial: return err(409, 'لا توجد أصناف ناقصة معتمدة للبحث عنها')
            if aggregate_status(c, rid) == 'complete': return err(409, 'تم التأكد من توافر جميع الأصناف بالفعل')
            remaining = _remaining_items(c, rid)
            active = c.execute("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", (rid,)).fetchone()
            if active:
                c.execute("UPDATE rx_claims SET status='completed',released_at=? WHERE prescription_id=? AND status='active'", (now, rid))
                c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rid, active['provider_id'], rid))
            nxt = _claim_next(c, rid, now, requested_items=remaining)
            c.commit()
            h.send(200 if nxt else 409, {"ok": bool(nxt), "provider_assigned": bool(nxt), "message": 'تم إرسال الطلب لصيدلية أخرى للبحث عن باقي الأصناف' if nxt else 'لم تعد هناك صيدليات مؤهلة لم تجرب هذا الطلب'}); return True
        if m[2] == "research" and method == "POST":
            # مراجعة كريم: «انتهى البحث» كانت طريقًا مسدودًا — جولة بحث جديدة لنفس الروشتة (الصورة لا يمكن إعادة رفعها كروشتة جديدة).
            # فحص كريم: الفحوص والحذف والتصفير داخل BEGIN IMMEDIATE — ضغطتان متزامنتان لا تعدّيان معًا ولا تمسح الثانية حجز الأولى
            if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
            if rx['status'] == 'closed': c.rollback(); return err(409, 'الطلب مغلق بالفعل')
            if not _claim_mode_for_request(c, rid): c.rollback(); return err(409, 'البحث التلقائي غير مفعّل')
            if search_state(c, rid, now) != 'ended_none': c.rollback(); return err(409, 'إعادة البحث متاحة فقط بعد انتهاء البحث بلا ردود')
            cnt, last = research_state(c, rid)
            if cnt >= RESEARCH_MAX: c.rollback(); return err(409, 'خلصت المحاولات على الروشتة دي. تقدر تدوّر على الدوا بالاسم.')
            if last and now - last < RESEARCH_COOLDOWN: c.rollback(); return err(429, 'استنى شوية قبل ما تبدأ بحث جديد')
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,'rx.research',?,?,?)", (u['id'], str(rid), None, now))  # الصف نفسه هو عدّاد الجولة وموعدها
            c.execute("DELETE FROM rx_claim_attempts WHERE prescription_id=?", (rid,))
            c.execute("DELETE FROM rx_claims WHERE prescription_id=?", (rid,))
            c.execute("DELETE FROM rx_offers WHERE prescription_id=?", (rid,))
            c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id NOT IN (" + _keep_delivery_access_sql() + ")", (rid, rid))
            c.execute("DELETE FROM notifications WHERE ref_type='prescription' AND ref_id=? AND kind IN ('rx.search_ended','rx.claim_timeout','rx.no_pharmacy')", (rid,))
            c.execute("UPDATE prescriptions SET created_at=?, status='pending' WHERE id=?", (now, rid))  # المهلة الكلية تُحسب من created_at — الجولة الجديدة تبدأ عدّها من الآن
            c.commit()
            auto_forward(c, rid)
            h.send(200, {"ok": True, "search_state": search_state(c, rid)}); return True
        if m[2] == "close" and method == "POST":
            if rx["status"] == "closed": return err(409, "الروشتة مغلقة بالفعل")
            c.execute("UPDATE prescriptions SET status='closed' WHERE id=?", (rid,))
            # تبقى الصلاحية فقط للصيدلية التي لها طلب توصيل غير ملغي (تحتاج الروشتة لتجهيز الطلب)
            c.execute("DELETE FROM prescription_access WHERE prescription_id=? AND provider_id NOT IN (SELECT d.provider_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type='prescription' AND d.source_id=? AND o.status!='cancelled')", (rid, rid))
            c.commit(); h.send(200, {"ok": True}); return True
        return err(404, "غير موجود")

    # ---------- إدارة ----------
    if path.startswith(("/api/admin/prescriptions/", "/api/admin/rx/")):
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff"): return err(403, "ليس لديك صلاحية")
        if path == "/api/admin/rx/distribution-mode":
            def _info():
                return {"mode": distribution_mode(c), "claim_mode": _setting(c, "rx_claim_mode", 0) == 1,
                        "claim_timeout_minutes": int(_setting(c, "rx_claim_timeout_minutes", 10)), "total_timeout_minutes": int(_setting(c, "rx_total_timeout_minutes", 60)),
                        "eligible_pharmacies": c.execute("SELECT COUNT(*) FROM providers WHERE status='approved' AND distribution_enabled=1").fetchone()[0],
                        "active_claims": c.execute("SELECT COUNT(*) FROM rx_claims WHERE status='active' AND expires_at>?", (now,)).fetchone()[0],
                        "open_offers": c.execute("SELECT COUNT(*) FROM rx_offers WHERE state='open'").fetchone()[0]}
            if method == "GET": h.send(200, _info()); return True
            if method == "POST":
                if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
                b = h.body(); mode = b.get("mode")
                tt, ct = b.get("total_timeout_minutes"), b.get("claim_timeout_minutes")
                if mode is None and (tt is not None or ct is not None):
                    # phase-65: ضبط المهل بالدقيقة من شاشة الإدارة (بدون تغيير وضع التوزيع)
                    try:
                        total_m = int(tt) if tt is not None else int(_setting(c, "rx_total_timeout_minutes", 60))
                        claim_m = int(ct) if ct is not None else int(_setting(c, "rx_claim_timeout_minutes", 10))
                    except (TypeError, ValueError): return err(400, "المهلة لازم تكون رقم صحيح بالدقائق")
                    if not 1 <= claim_m <= 60: return err(400, "مهلة الحجز من 1 إلى 60 دقيقة")
                    if not 5 <= total_m <= 240: return err(400, "مدة البحث الكلية من 5 إلى 240 دقيقة")
                    if claim_m > total_m: return err(400, "مهلة الحجز لا يمكن أن تزيد عن مدة البحث الكلية")
                    old_t = (int(_setting(c, "rx_claim_timeout_minutes", 10)), int(_setting(c, "rx_total_timeout_minutes", 60)))
                    for k, val in (("rx_claim_timeout_minutes", str(claim_m)), ("rx_total_timeout_minutes", str(total_m))):
                        c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, val))
                    c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.timeouts", None, json.dumps({"claim_from": old_t[0], "claim_to": claim_m, "total_from": old_t[1], "total_to": total_m}), now))
                    c.commit(); h.send(200, {"ok": True, **_info()}); return True
                if mode not in ("auto", "manual"): return err(400, "الوضع: auto أو manual")
                old = distribution_mode(c)
                # التبديل لا يحذف طلبات ولا ردودًا ولا حجوزات قائمة: الحجوزات النشطة تنتهي بمهلتها، والتغيير يسري على الطلبات الجديدة.
                for k, val in (("rx_distribution_mode", mode), ("rx_claim_mode", "1" if mode == "auto" else "0"), ("rx_auto_forward", "0")):
                    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, val))
                c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.distribution_mode", mode, json.dumps({"from": old}), now))
                c.commit(); h.send(200, {"ok": True, **_info()}); return True
        if path == "/api/admin/rx/auto-forward":
            if method == "GET": h.send(200, {"enabled": _setting(c, "rx_auto_forward", 0) == 1}); return True
            if method == "POST":
                if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
                on = "1" if h.body().get("enabled") in (True, 1, "1", "true") else "0"
                c.execute("INSERT INTO settings(key,value) VALUES('rx_auto_forward',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (on,))
                c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.auto_forward", on, None, now))
                c.commit(); h.send(200, {"ok": True, "enabled": on == "1"}); return True
        if path == "/api/admin/rx/manual-review":
            if method == "GET": h.send(200, {"enabled": _setting(c, "rx_manual_review", 0) == 1}); return True
            if method == "POST":
                if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
                on = "1" if h.body().get("enabled") in (True, 1, "1", "true") else "0"
                c.execute("INSERT INTO settings(key,value) VALUES('rx_manual_review',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (on,))
                c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.manual_review", on, None, now))
                c.commit(); h.send(200, {"ok": True, "enabled": on == "1"}); return True
        if path == "/api/admin/rx/responses" and method == "GET":
            rv = (q.get("review") or ["pending"])[0]
            if rv not in ("pending", "approved", "rejected"): return err(400, "حالة غير صالحة")
            rows = c.execute("SELECT x.prescription_id,x.provider_id,COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,x.status,x.price,x.note,x.updated_at,x.review,x.review_reason FROM prescription_responses x JOIN providers p ON p.user_id=x.provider_id "
                             "JOIN prescriptions r ON r.id=x.prescription_id WHERE x.review=? AND r.status!='closed' ORDER BY x.updated_at LIMIT 100", (rv,)).fetchall()
            out = []
            for r in rows:
                d = dict(r); d["images"] = images_of(c, r["prescription_id"])
                d["items"] = [dict(i) for i in c.execute("SELECT i.name,i.qty,i.unit_price,i.available,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) item_status FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (r["prescription_id"], r["provider_id"]))]
                out.append(d)
            h.send(200, out); return True
        m = re.fullmatch(r"/api/admin/rx/responses/(\d+)/(\d+)/review", path)
        if m and method == "POST":
            rid, pid = int(m[1]), int(m[2]); d = h.body(); dec = d.get("decision"); reason = str(d.get("reason") or "").strip()
            if dec not in ("approve", "reject"): return err(400, "القرار: approve أو reject")
            if dec == "reject" and not 5 <= len(reason) <= 300: return err(400, "سبب الرفض مطلوب (5 إلى 300 حرف) ويظهر للصيدلية")
            rr = c.execute("SELECT x.review,x.status response_status,r.customer_id,r.status prescription_status FROM prescription_responses x JOIN prescriptions r ON r.id=x.prescription_id WHERE x.prescription_id=? AND x.provider_id=?", (rid, pid)).fetchone()
            if not rr: return err(404, "غير موجود")
            if rr["prescription_status"] == "closed": return err(409, "الروشتة مغلقة")
            new = "approved" if dec == "approve" else "rejected"
            if rr["review"] == new: return err(409, "القرار نفسه مسجَّل بالفعل")
            if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
            fresh = c.execute("SELECT review FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rid, pid)).fetchone()
            if not fresh: return err(404, "غير موجود")
            if fresh["review"] == new: return err(409, "القرار نفسه مسجَّل بالفعل")
            c.execute("UPDATE prescription_responses SET review=?,review_reason=?,reviewed_at=?,reviewed_by=? WHERE prescription_id=? AND provider_id=?", (new, reason if new == "rejected" else None, now, u["id"], rid, pid))
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "rx.response." + new, "%d/%d" % (rid, pid), json.dumps({"reason": reason or None}, ensure_ascii=False), now))
            if _claim_mode_for_request(c, rid):
                advance_claim_after_review(c, rid, pid, rr["response_status"], now, decision=new)
            if new == "approved":
                if not _claim_mode_for_request(c, rid) or rr["response_status"] == "available":
                    _notify(c, rr["customer_id"], "rx.quote", "وصلك رد على روشتتك", "روشتة #%d — راجع التسعيرات" % rid, "medical", rid)
                _notify(c, pid, "rx.approved", "اعتمدت الإدارة تسعيرتك", "روشتة #%d" % rid, "pharmacy", rid)
            else:
                _notify(c, pid, "rx.rejected", "رفضت الإدارة تسعيرتك", ("روشتة #%d — %s" % (rid, reason))[:200], "pharmacy", rid)
            c.commit(); h.send(200, {"ok": True, "review": new}); return True
        if path == "/api/admin/rx/monitor" and method == "GET":
            # شاشة المتابعة: قراءة فقط (admin/staff). status = all|pending|forwarded|closed، before = رقم آخر روشتة في الصفحة السابقة.
            stt = (q.get("status") or ["all"])[0]
            if stt not in ("all", "pending", "forwarded", "closed"): return err(400, "حالة غير صالحة")
            bf = (q.get("before") or [None])[0]
            if bf is not None and not str(bf).isdigit(): return err(400, "مؤشر غير صالح")
            h.send(200, monitor_list(c, stt, bf, now)); return True
        if path == "/api/admin/rx/tracking" and method == "GET":
            out = []
            for r in c.execute("SELECT p.id,p.status,p.created_at,p.note,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name,us.name customer FROM prescriptions p JOIN regions g ON g.id=p.region_id JOIN users us ON us.id=p.customer_id WHERE p.status='forwarded' AND p.archived_at IS NULL ORDER BY p.id DESC LIMIT 50"):
                d = dict(r); d["stage"] = stage_of(c, r["id"], r["status"]); d["images"] = images_of(c, r["id"]); d["pharmacies"] = tracking(c, r["id"]); out.append(d)
            h.send(200, out); return True
        m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/forward-many", path)
        if method == "POST" and m:
            rid = int(m[1]); d = h.body()
            raw_ids = d.get("provider_ids")
            single = isinstance(raw_ids, list) and len(raw_ids) == 1 and d.get("auto") not in (True, 1, "1", "true")
            if _setting(c, "rx_claim_mode", 0) == 1 and not single:  # وضع الحجز: التحويل لصيدلية واحدة بس — تقدر تحجز وتسعّر عليها لوحدها
                h.send(409, {"code": "CLAIM_MODE_ACTIVE", "error": "وضع الحجز مفعّل — التحويل بيبقى لصيدلية واحدة بس، والروشتة بتتعرض عليها لوحدها وتقدر تحجز وتسعّر"})
                return True
            rrow = c.execute("SELECT region_id FROM prescriptions WHERE id=? AND file_id IS NOT NULL AND status!='closed'", (rid,)).fetchone()
            if not rrow: return err(400, "روشتة متاحة مطلوبة")
            # قرار المالك (7 ديسمبر 2026): auto:true يحترم distribution_enabled وrx_distribution_regions — مش أي صيدلية معتمدة في المنطقة
            if d.get("auto") in (True, 1, "1", "true"): ids = _distribution_eligible(c, rrow["region_id"])
            else:
                raw = d.get("provider_ids")
                if not isinstance(raw, list) or not raw or len(raw) > MAX_MANY: return err(400, "اختر صيدلية واحدة إلى %d صيدليات" % MAX_MANY)
                try: ids = sorted({int(x) for x in raw if not isinstance(x, bool)})
                except (TypeError, ValueError): return err(400, "صيدليات غير صالحة")
            if not ids: return err(409, "لا توجد صيدليات معتمدة في منطقة الروشتة")
            why = transfer_block_reason(c, rid, now)
            if why: return err(409, why)
            try:
                res = admin_transfer(c, rid, ids, now, actor_id=u["id"])
            except OfferError as e:
                return err(e.code, e.msg)
            c.commit(); h.send(200, {**res, "providers": len(ids)}); return True
        m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/reopen-and-forward", path)
        if method == "POST" and m:
            # قرار المالك (7 ديسمبر 2026): «عايز أكشن في مشكلة» — الأدمن يعيد فتح روشتة محدش قبلها ويحوّلها،
            # حتى في وضع الحجز (rx_claim_mode=1) اللي كان بيقفل التدخل اليدوي تمامًا، ولو المهلة الكلية خلصت.
            if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
            rid = int(m[1]); d = h.body()
            row = c.execute("SELECT id,region_id,status,customer_id,created_at FROM prescriptions WHERE id=?", (rid,)).fetchone()
            if not row: return err(404, "روشتة غير موجودة")
            if row["status"] == "closed": return err(409, "الروشتة مغلقة")
            eligible = _distribution_eligible(c, row["region_id"])
            if not eligible: return err(400, "مفيش صيدلية مؤهلة في منطقة الروشتة (لازم معتمدة + التوزيع مفعّل عندها + المنطقة ضمن مناطق التوزيع)")
            if d.get("auto") in (True, 1, "1", "true"):
                ids = list(eligible)
            else:
                raw = d.get("provider_ids")
                if not isinstance(raw, list) or not raw or len(raw) > MAX_MANY: return err(400, "اختر صيدلية واحدة إلى %d صيدليات" % MAX_MANY)
                try: wanted = sorted({int(x) for x in raw if not isinstance(x, bool)})
                except (TypeError, ValueError): return err(400, "صيدليات غير صالحة")
                keep = set(eligible); ids = [pid for pid in wanted if pid in keep]
                if not ids: return err(400, "الصيدليات المختارة مش مؤهلة (لازم معتمدة + التوزيع مفعّل + داخل مناطق التوزيع)")
            # جولة شغالة (المهلة الكلية لسه ما خلصتش) وفيها عرض مفتوح للصيدليات المختارة = مفيش حاجة جديدة تتحوّل.
            # جولة ميتة (المهلة خلصت) = كل عروضها القديمة بتتقفل وتتفتح من جديد، فالتدخل بيفرق فعلًا.
            alive = (now - int(row["created_at"])) < max(1, int(_setting(c, 'rx_total_timeout_minutes', 60))) * 60
            if alive:
                already = {r[0] for r in c.execute("SELECT provider_id FROM rx_offers WHERE prescription_id=? AND state='open'", (rid,))}
                if set(ids) <= already: return err(400, "الصيدليات المختارة عندها عرض مفتوح في جولة شغالة — مفيش حاجة جديدة تتحوّل")
            if not c.in_transaction: c.execute('BEGIN IMMEDIATE')
            # 0) مسح التوجيه المباشر: «إعادة بحث» هي المكان الوحيد اللي بيمسح الـpin (التحويل لصيدلية تانية بيحدّثه)
            pin_cleared = c.execute("DELETE FROM rx_direct WHERE prescription_id=?", (rid,)).rowcount
            if pin_cleared:
                c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "prescription.route_clear", str(rid), json.dumps({"reason": "reopen_and_forward"}, ensure_ascii=False), now))
            # 1) إقفال القديم بحالة واضحة — بلا أي DELETE، والتاريخ يفضل موجود
            closed_claims = c.execute("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active'", (now, rid)).rowcount
            closed_offers = c.execute("UPDATE rx_offers SET state='expired' WHERE prescription_id=? AND state='open'", (rid,)).rowcount
            # 2) تصفير العداد: created_at=الآن فالمهلة الكلية (60 دقيقة) تبدأ من جديد، والبحث يرجع نشط
            c.execute("UPDATE prescriptions SET created_at=? WHERE id=?", (now, rid))
            added = 0
            for pid in ids:
                cur = c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'open') ON CONFLICT(prescription_id,provider_id) DO UPDATE SET state='open',offered_at=excluded.offered_at WHERE rx_offers.state!='open'", (rid, pid, now))
                added += cur.rowcount
                c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (rid, pid))
                _notify(c, pid, "rx.offer", "طلب روشتة جديد في منطقتك", "أول صيدلية تقبل الطلب تحصل على حجز مؤقت — روشتة #%d" % rid, "pharmacy", rid)
            c.execute("UPDATE prescriptions SET status='forwarded' WHERE id=? AND status='pending'", (rid,))
            # 3) إشعار العميل إن فيه عرض جديد على روشتته (عشان ميتلخبطش لو كان فاكرها خلصت)
            _notify(c, row["customer_id"], "rx.reopened", "فيه عرض جديد على روشتتك", "إدارة لاقينو أعادت فتح البحث على روشتة #%d — صيدلية بتشوف طلبك دلوقتي." % rid, "medical", rid)
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "prescription.reopen_and_forward", str(rid), json.dumps({"provider_ids": ids, "added": added, "closed_claims": closed_claims, "closed_offers": closed_offers}, ensure_ascii=False), now))
            if not added:
                c.rollback()
                return err(400, "مفيش عرض جديد اتعمل — الصيدليات المختارة عندها عرض مفتوح في الجولة الحالية")
            c.commit()
            h.send(200, {"ok": True, "added": added, "providers": len(ids), "created_at": now, "closed_claims": closed_claims, "closed_offers": closed_offers, "search_state": search_state(c, rid, now)}); return True
    return False
