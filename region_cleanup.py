# لاقينو — ترحيل بيانات لمرة واحدة: حذف مناطق مركز الرياض الفرعية العشر وأجورتها.
# قرار المالك (7 ديسمبر 2026، 11:54 م): «شيل دول نهائي» — العشرة كانوا بذرة قديمة في server.py، اتشالوا من الكود،
# والصفوف فضلت في قاعدة الإنتاج مقفولة (is_active=0) تحت «مركز الرياض» (3).
#
# القواعد:
#   - بيتحذف بس الصفوف اللي: parent_id=3 و level='zone' و slug من العشرة المعروفة (أرقامهم في الإنتاج 4..13) — مقفولة (is_active=0، وهي حالة الإنتاج)
#     أو اتفعّلت بالغلط: المفعّل بيتحذف برضه لأن المطلوب إزالتهم نهائي، وبيتسجّل في التقرير وفي الـaudit.
#   - community_areas.region عمود نصّي فيه اسم المنطقة مش id، فمفيش ربط بالـid ومش داخل فحص الاعتماديات ومش بيتلمس.
#   - بيتحذف معاهم صفوف region_fees بتاعتهم (إعدادات المنطقة نفسها) وصفوف region_neighbors اللي على أي واحدة منهم
#     (علاقة جيرة بين منطقة ومنطقة، مالهاش معنى بعد حذف الطرف التاني). أي صف تاني في أي جدول ممنوع يتلمس.
#   - قبل أي مسح بيفحص كل جدول فيه region_id أو neighbor_id، وأبناء المنطقة في جدول regions نفسه: محلات، صيدليات، مناديب، عملاء، طلبات توصيل، طلبات سلة،
#     روشتات، استعلامات أدوية، إعلانات سوق، أطباء، معامل، حملات رئيسية، ومناطق فرعية تحتها.
#     neighbor_id كان العمود الغايب (مراجعة 8 ديسمبر 2026): region_neighbors هو الجدول الوحيد اللي بيشاور على regions باسم تاني،
#     فصف جيرة زي (3 ← منطقة فرعية) كان غير مرئي للفحص والـDELETE كان بيرمي IntegrityError كل إقلاع.
#     parent_id في الجداول التانية مش مرجع منطقة (categories.parent_id تصنيف أب) فمش بيتحسب — كان بيمنع الترحيل غلط.
#     لو لقى أي اعتمادية: بيوقف من غير أي مسح، بيسجّل السبب، ومش بيحط العلامة — فبيجرّب تاني في التشغيل الجاي.
#   - idempotent: علامة في settings + فحص وجود الصفوف. التشغيل المتكرر مش بيعمل حاجة.
#   - مش بيستورد server.py (نفس نمط chat.py / rx.py / market.py).
import time

MARKER = "region_cleanup_riyad_subzones"
PARENT = 3  # «مركز الرياض»
SUBSLUGS = ("eg-kfs-riyad-fargh-kobra-koum", "eg-kfs-riyad-mothalath-bariya", "eg-kfs-riyad-hasafa-thabet",
            "eg-kfs-riyad-abu-mostafa", "eg-kfs-riyad-manshaat-salama", "eg-kfs-riyad-dabaa-raseef",
            "eg-kfs-riyad-wazaria", "eg-kfs-riyad-aqoula", "eg-kfs-riyad-baqloula-omran", "eg-kfs-riyad-majd-55")
CONFIG_TABLES = {"region_fees", "region_neighbors"}  # إعدادات/علاقات المنطقة نفسها: بتتحذف معاها، ومش بتوقف الترحيل
LOG_TABLES = {"error_log"}  # سجل أخطاء تشخيصي: region_id فيه للفلترة بس (مفيش FK ولا ربط عرض) — مش بيمنع الترحيل ومش بيتحذف


def _cols(c, t):
    return [r[1] for r in c.execute('PRAGMA table_info("%s")' % t)]


def _tables(c):
    return [r[0] for r in c.execute(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '%_fts%'")]


def _q(t):
    return '"%s"' % t.replace('"', '""')


def _refs(c, t, ids):
    # parent_id مش مرجع منطقة إلا في regions (مستثنى هنا ومتعالج تحته كأبناء صراحةً).
    # categories.parent_id تصنيف أب مش منطقة — لو حسبناه، أي تصنيف فرعي تحت الطبي/السوق في الإنتاج بيوقف الترحيل للأبد.
    # العمودين اللي بيشاوروا على regions: region_id في كل الجداول، وneighbor_id في region_neighbors بس.
    cols = _cols(c, t)
    parts, params = [], []
    for col in ("region_id", "neighbor_id"):
        if col in cols:
            parts.append("%s IN (%s)" % (col, ",".join("?" * len(ids))))
            params.extend(ids)
    if not parts:
        return 0
    return c.execute('SELECT COUNT(*) FROM %s WHERE ' % _q(t) + " OR ".join(parts), tuple(params)).fetchone()[0]


def _marker(c):
    try:
        r = c.execute("SELECT value FROM settings WHERE key=?", (MARKER,)).fetchone()
        return r[0] if r else None
    except Exception:
        return None


def _set_marker(c, val):
    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (MARKER, val))


def migrate(c, audit=None):
    """يرجع dict فيه نتيجة الترحيل: status = already | nothing | blocked | done."""
    rep = {"status": "already", "found": 0, "deleted": 0, "fees_deleted": 0, "neighbors_deleted": 0, "blocked": {}, "ids": [], "logs_left": {}}
    if _marker(c):
        return rep
    ph = ",".join("?" * len(SUBSLUGS))
    rows = [dict(r) for r in c.execute(
        "SELECT id,name_ar,slug,is_active FROM regions WHERE parent_id=? AND level='zone' AND slug IN (%s) ORDER BY id" % ph,
        (PARENT,) + SUBSLUGS).fetchall()]
    if not rows:
        _set_marker(c, "nothing-%d" % int(time.time()))
        rep["status"] = "nothing"
        return rep
    ids = [r["id"] for r in rows]
    rep["found"], rep["ids"] = len(rows), ids

    active = [r["id"] for r in rows if r["is_active"]]  # في الإنتاج كلهم مقفولين؛ لو حد اتفعّل بنحذفه برضه (المطلوب إزالتهم نهائي) وبنسجّل ده
    rep["active"] = active
    deps = {}
    for t in _tables(c):
        if t == "regions":
            continue
        cols = _cols(c, t)
        if "region_id" in cols or "parent_id" in cols or "neighbor_id" in cols:
            n = _refs(c, t, ids)
            if n and t in LOG_TABLES:
                rep["logs_left"][t] = n  # سجلات تشخيص بتفضل مكانها بمنطقتها القديمة — مفيش أثر وظيفي
            elif n:
                deps[t] = n
    kids = c.execute("SELECT COUNT(*) FROM regions WHERE parent_id IN (%s)" % ",".join("?" * len(ids)), ids).fetchone()[0]
    if kids:
        deps["regions.children"] = kids
    blocking = {k: v for k, v in deps.items() if k not in CONFIG_TABLES}
    if blocking:
        rep["status"], rep["blocked"] = "blocked", blocking
        print("region_cleanup: أوقفت المسح — فيه اعتماديات على مناطق الرياض الفرعية: %s" % (blocking,), flush=True)
        return rep

    sp = "region_cleanup_sp"
    c.execute("SAVEPOINT " + sp)
    ph_ids = ",".join("?" * len(ids))
    try:
        nf = c.execute("DELETE FROM region_fees WHERE region_id IN (%s)" % ph_ids, ids).rowcount
        nn = 0
        if "region_neighbors" in _tables(c):  # صفوف الجيرة اللي على أي واحدة من العشر (بالعمودين)
            nn = c.execute("DELETE FROM region_neighbors WHERE region_id IN (%s) OR neighbor_id IN (%s)" % (ph_ids, ph_ids),
                           tuple(ids) + tuple(ids)).rowcount
        nr = c.execute("DELETE FROM regions WHERE parent_id=? AND level='zone' AND id IN (%s)" % ",".join("?" * len(ids)),
                       (PARENT,) + tuple(ids)).rowcount
        if nr != len(ids):
            raise RuntimeError("عدد الصفوف المحذوفة %d مش %d" % (nr, len(ids)))
        c.execute("RELEASE " + sp)
    except Exception:
        c.execute("ROLLBACK TO " + sp)
        c.execute("RELEASE " + sp)
        raise
    for r in rows:
        if audit:
            audit(c, None, "region.cleanup.remove_subzone", str(r["id"]),
                  {"name_ar": r["name_ar"], "slug": r["slug"], "parent_id": PARENT, "fees": True})
    _set_marker(c, "%d|%d" % (int(time.time()), len(ids)))
    rep["status"], rep["deleted"], rep["fees_deleted"] = "done", nr, nf
    rep["neighbors_deleted"] = nn
    print("region_cleanup: اتحذفت %d منطقة فرعية (%s) و%d صف أجرة و%d صف جيرة%s" % (nr, ids, nf, nn, (" — كان فيهم مفعّل: %s" % active) if active else ""), flush=True)
    return rep
