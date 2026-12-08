# لاقينو — البحث الشامل (المرحلة 1). وحدة مستقلة بنمط notif.py: لا تستورد server.py.
# المسار: GET /api/search?q=&region_id=&limit=  (عام كباقي مسارات البحث؛ لا يرجع أي رقم تواصل).
# الأقسام: الأدوية (بتطبيع عربي)، الصيدليات، أصناف المحلات والمطاعم (وباسم المحل/المطعم نفسه)، الإعلانات،
# التخصصات، الأطباء، المعامل، والمنتجات — كل قسم مفتاح مستقل في نفس الرد.
# قاعدة المطابقة: تطبيع عربي مشترك (core.helpers.norm_ar) ثم حذف الألقاب/أنواع النشاط من الاستعلام (norm_search)،
# وبعدها كل كلمة في الاستعلام لازم تلاقي مكانها في أي ترتيب — فـ«قطب» و«دكتور قطب» و«أحمد قطب» و«احمد» كلهم
# بيلاقوا «أحمد قطب». ولو الاستعلام كله لقب/نوع («دكتور» لوحده) بنرجّع القسم المقصود بدل ما نرجّع فاضي.
import re, time
import market
from core.helpers import norm_ar, norm_search, search_kinds, split_query
from core import name_en
import domains.prefs as prefs
import region_scope

MAX_LIMIT = 20
norm = norm_ar  # الاسم القديم محفوظ زي ما هو (rx.py بينادي gsearch.norm)

# «دكتور»/«صيدلية»/«مطعم»/«محل»/«معمل»/«سوق» لوحدها = المستخدم عايز القسم ده بالتحديد.
_KIND_SECTION = {"دكتور": "doctors", "دكتوره": "doctors", "د": "doctors", "طبيب": "doctors",
                 "صيدليه": "pharmacies", "معمل": "labs",
                 "مطعم": "shop_items", "محل": "shop_items", "سوق": "listings"}


def _match(toks, *fields):
    hay = " ".join(norm(f) for f in fields)
    return all(t in hay for t in toks)


def sql_match(c, toks, *exprs):
    """شرط SQL: كل كلمة لازم تلاقي مكانها في أي عمود من exprs بعد التطبيع العربي (دالة nrm مسجّلة على الاتصال).
    المطابقة جوه SQL قبل أي LIMIT، فمفيش صف بيطلع برّا المطابقة بسبب ترتيبه."""
    if not toks: return "1=1", []
    c.create_function("nrm", 1, lambda v: norm_ar(v, False), deterministic=True)
    hay = "nrm(" + " || ' ' || ".join("COALESCE(%s,'')" % e for e in exprs) + ")"
    esc = lambda t: t.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return " AND ".join("%s LIKE ? ESCAPE '\\'" % hay for _ in toks), ["%" + esc(t) + "%" for t in toks]


def _first(toks, expr):
    """ترتيب: الاسم اللي بيبدأ بأول كلمة الأول."""
    if not toks: return "(SELECT 0)", []
    c_ = "CASE WHEN nrm(%s) LIKE ? ESCAPE '\\' THEN 0 ELSE 1 END" % expr
    return c_, [toks[0].replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"]


def _g(r, k):
    """عمود اختياري (بيتضاف بترحيل في قواعد قديمة): None بدل استثناء."""
    try: return r[k] if k in r.keys() else None
    except (AttributeError, IndexError): return None


def _related(c, rid):
    """النطاق الجغرافي الوحيد — بتفوّض لـregion_scope.scope (المنطقة + فروعها + أسلافها حتى المحافظة، بلا صف الدولة).

    قبل كده كانت نسخة مكرّرة بتضم صف الدولة (الجذر) فكانت بتسرّب صيدليات «مصر» للبحث الشامل ولمرشحي توزيع الروشتة.
    """
    import region_scope
    return region_scope.scope(c, rid)


def search(c, qtext, rid, limit, en=False):
    """حصر القسم بكلمة نوع في طرف الاستعلام، مع رجوع آمن: لو القسم المحصور رجع
    فاضي بالكامل، نعيد البحث مرة واحدة بلا حصر — «سوق الخضار» محل اسمه كده،
    و«دكتور شاورما» مطعم، لازم يلاقوا نتايجهم زي قبل البحث الذكي."""
    toks, kinds = split_query(str(qtext or ""))
    only = {_KIND_SECTION[k] for k in kinds if k in _KIND_SECTION}
    out = _search_once(c, qtext, rid, limit, only, en)
    if only and _empty_result(out):
        out = _search_once(c, qtext, rid, limit, set(), en)
    return out


def _empty_result(out):
    """مفيش نتيجة في أي قسم؟ (بيتحسب من غير المفاتيح الإدارية زي q وneeds_region)"""
    return not any(out.get(k) for k in ("medicines", "pharmacies", "shop_items", "listings",
                                        "specialties", "products", "doctors", "labs"))


def _search_once(c, qtext, rid, limit, only, en=False):
    raw = str(qtext or "")
    toks, kinds = split_query(raw)
    out = {"q": qtext, "region_id": rid or None, "needs_region": not rid, "scope": "region" if rid else "none",
           "medicines": [], "pharmacies": [], "shop_items": [], "listings": [], "specialties": [], "products": [],
           "doctors": [], "labs": []}
    if not rid:  # بلا منطقة معروفة: مفيش نتائج من كل الدولة — الواجهة تطلب اختيار المنطقة (needs_region=True)
        out["note"] = "مفيش منطقة محددة للبحث — اختار منطقتك الأول"
        return out
    on = lambda sec: (not only) or sec in only  # قسم مفعّل للاستعلام ده
    ph = lambda ids: ",".join("?" * len(ids))
    rel = _related(c, rid)  # المنطقة بتتفلتر في SQL قبل التحميل، والمطابقة كمان في SQL قبل LIMIT
    if on("medicines"):
        try: hrs = float((c.execute("SELECT value FROM settings WHERE key='stock_fresh_hours'").fetchone() or {"value": 24})["value"])
        except (TypeError, ValueError): hrs = 24.0
        m, ma = sql_match(c, toks, "s.medicine_name")
        rows = c.execute("SELECT s.medicine_name,s.price,s.confirmed_at,p.name_ar pharmacy,p.address FROM provider_stock s JOIN providers p ON p.user_id=s.provider_id "
                         "WHERE s.available=1 AND p.status='approved' AND p.region_id IN (%s) AND s.confirmed_at>? AND %s ORDER BY s.price LIMIT ?" % (ph(rel), m),
                         (*rel, int(time.time() - hrs * 3600), *ma, limit)).fetchall()
        out["medicines"] = [dict(r) for r in rows]
    if on("pharmacies"):
        m, ma = sql_match(c, toks, "p.name_ar", "p.name_en", "p.address")
        o, oa = _first(toks, "p.name_ar")
        prow = c.execute("SELECT p.user_id id,p.name_ar,p.name_en,p.address," + name_en.name_sql("rg", en) + " region_name,p.region_id FROM providers p JOIN regions rg ON rg.id=p.region_id "
                         "WHERE p.status='approved' AND p.kind='pharmacy' AND p.region_id IN (%s) AND %s ORDER BY %s,p.name_ar,p.user_id LIMIT ?" % (ph(rel), m, o),
                         (*rel, *ma, *oa, limit)).fetchall()
        out["pharmacies"] = [dict(r) for r in prow]
        for _p in out["pharmacies"]:  # وسم «برّا المنطقة» للصيدليات الظاهرة من الشجرة
            _p["out_of_region"] = bool(_p.get("region_id") and int(_p["region_id"]) != int(rid))
    # أصناف المحلات والمطاعم: نفس فلترة المنطقة وشروط الظهور (محل معتمد + صنف نشط ومتاح) — عربي وإنجليزي + اسم المحل/المطعم نفسه.
    if on("shop_items"):
        try:
            import shops as _shops
            _shops_on = _shops.enabled(c)
        except Exception:
            _shops_on = False
        if _shops_on:
            _w = ["i.status='active'", "i.is_available=1", "s.status='approved'", "s.region_id IN (%s)" % ph(rel)]
            _a = list(rel)
            if "مطعم" in kinds and "محل" not in kinds:  # «مطعم …»: أصناف محلات من نوع مطعم بس
                _tids = [t["id"] for t in c.execute("SELECT id,name_ar FROM shop_types WHERE is_active=1").fetchall() if "مطعم" in norm(t["name_ar"])]
                if _tids: _w.append("s.type_id IN (%s)" % ph(_tids)); _a += _tids
            m, ma = sql_match(c, toks, "i.name_ar", "i.name_en", "s.name_ar", "s.name_en")
            _irows = c.execute("SELECT i.id,i.name_ar,i.name_en,i.price,i.category_id,i.shop_id,s.name_ar shop_name,s.name_en shop_name_en,s.type_id,s.region_id,s.address,s.is_open "
                               "FROM shop_items i JOIN shops s ON s.id=i.shop_id WHERE " + " AND ".join(_w) + " AND " + m + " ORDER BY i.is_featured DESC,i.sort,i.id LIMIT ?", (*_a, *ma, limit)).fetchall()
            out["shop_items"] = [dict(r) for r in _irows]
    if on("listings"):
        w, a = ["l.status='approved'", "l.category_id IN " + market.VISIBLE_CATEGORIES], []
        rel_l = _related(c, rid); w.append("l.region_id IN (%s)" % ph(rel_l)); a += rel_l  # نفس منطق السوق /api/listings: المنطقة + أسلافها + فروعها
        m, ma = sql_match(c, toks, "l.title", "l.title_en", "l.description", "k.name_ar")
        lrows = c.execute("SELECT l.id,l.title,l.title_en,l.description,l.price,l.created_at,l.region_id,rg.name_ar region_name,u.name seller,k.name_ar category FROM listings l JOIN users u ON u.id=l.user_id "
                          "JOIN categories k ON k.id=l.category_id LEFT JOIN regions rg ON rg.id=l.region_id WHERE " + " AND ".join(w) + " AND " + m + " ORDER BY l.created_at DESC,l.id DESC LIMIT ?", (*a, *ma, limit)).fetchall()
        hit = [dict(r) for r in lrows]
        imgs = market.images_for(c, [r["id"] for r in hit]) if hit else {}
        for r in hit:
            r["images"] = imgs.get(r["id"], [])
            r["out_of_region"] = bool(r.get("region_id") and int(r["region_id"]) != int(rid))
        out["listings"] = hit
    if on("products"):
        try:
            import products
            out["products"] = products.public_products(c, raw, rid, 0, limit)[0]  # نفس التطبيع/الحصر جوه public_products
        except ImportError: pass
    if on("specialties"):
        m, ma = sql_match(c, toks, "s.name_ar", "s.name_en")
        out["specialties"] = [dict(r) for r in c.execute("SELECT s.id,s.name_ar,s.name_en,(SELECT COUNT(*) FROM doctors d JOIN regions g ON g.id=d.region_id WHERE d.specialty_id=s.id AND d.is_published=1 AND g.is_active=1) doctors FROM specialties s WHERE s.is_active=1 AND " + m + " LIMIT ?", (*ma, limit))]
    # ---- الأطباء: نفس شروط الظهور والفلترة الجغرافية بتاعة /api/doctors (منشور + تخصص نشط + منطقة مفعّلة)، بلا أي رقم تواصل.
    if on("doctors"):
        m, ma = sql_match(c, toks, "d.name_norm", "d.name_en", "COALESCE(NULLIF(s.name_en,''),s.name_ar)", "d.clinic_name", "d.clinic_name_en")
        o, oa = _first(toks, "d.name_norm")
        dh = c.execute("SELECT d.*," + name_en.name_sql("s", en) + " specialty," + name_en.name_sql("rg", en) + " region_name "
                       "FROM doctors d JOIN specialties s ON s.id=d.specialty_id JOIN regions rg ON rg.id=d.region_id "
                       "WHERE d.is_published=1 AND s.is_active=1 AND rg.is_active=1 AND d.region_id IN (%s) AND %s ORDER BY %s,d.name_norm,d.id LIMIT ?" % (ph(rel), m, o),
                       (*rel, *ma, *oa, limit)).fetchall()
        out["doctors"] = [{"id": r["id"], "name_ar": r["name_ar"], "name_en": _g(r, "name_en"), "specialty_id": r["specialty_id"],
                           "specialty": r["specialty"], "region_id": r["region_id"], "region_name": r["region_name"],
                           "clinic_name": r["clinic_name"], "clinic_name_en": _g(r, "clinic_name_en"),
                           "address": r["address"], "address_en": _g(r, "address_en"), "schedule": r["schedule"],
                           "photo_url": ("/api/doctors/%d/photo?v=%d" % (r["id"], _g(r, "photo_file_id"))) if _g(r, "photo_file_id") else None,
                           "out_of_region": bool(int(r["region_id"]) != int(rid))} for r in dh]
    # ---- المعامل: نفس شروط /api/labs (منشور + منطقة مفعّلة) وبنفس شكل الصف العام بلا أرقام.
    if on("labs"):
        m, ma = sql_match(c, toks, "l.name_norm", "l.name_en", "l.tests")
        o, oa = _first(toks, "l.name_norm")
        lh = c.execute("SELECT l.*," + name_en.name_sql("rg", en) + " region_name FROM labs l JOIN regions rg ON rg.id=l.region_id "
                       "WHERE l.is_published=1 AND rg.is_active=1 AND l.region_id IN (%s) AND %s ORDER BY %s,l.name_norm,l.id LIMIT ?" % (ph(rel), m, o),
                       (*rel, *ma, *oa, limit)).fetchall()
        out["labs"] = [{"id": r["id"], "name_ar": r["name_ar"], "name_en": _g(r, "name_en"), "region_id": r["region_id"], "region_name": r["region_name"],
                        "address": r["address"], "address_en": _g(r, "address_en"), "hours": r["hours"], "hours_en": _g(r, "hours_en"),
                        "tests": r["tests"], "home_visit": bool(r["home_visit"]),
                        "photo_url": ("/api/labs/%d/photo?v=%d" % (r["id"], _g(r, "photo_file_id"))) if _g(r, "photo_file_id") else None,
                        "out_of_region": bool(int(r["region_id"]) != int(rid))} for r in lh]
    return out


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب. h = معالج السيرفر (send)."""
    if method != "GET" or path != "/api/search": return False
    qt = (q.get("q", [""])[0] or "").strip()[:80]
    if len(norm(qt)) < 2: h.send(400, {"error": "اكتب حرفين على الأقل"}); return True
    # نطاق البحث من نفس مصدر كل القوايم (region_scope.list_region): منطقة الحساب للعميل المسجّل،
    # والهيدر/region_id للزائر والأدمن. قبل كده كان بياخد region_id من الكويري مباشرة،
    # فأي عميل يقدر يبصّ على محلات وصيدليات منطقة تانية بمجرد ما يحط الرقم في اللينك.
    # عقد ثابت: region_id غير رقمي = 400 (تست phase1 بيثبته). التحقق قبل أي نطاق.
    _raw = str((q.get("region_id", [0])[0] if q.get("region_id") else 0) or 0).strip()
    if _raw and _raw not in ("0",) and not _raw.isdigit():
        h.send(400, {"error": "قيمة رقمية غير صحيحة"}); return True
    try: rid = int(region_scope.list_region(c, u, q, getattr(h, "headers", None)) or 0)
    except (TypeError, ValueError): rid = 0
    try: lim = max(1, min(int(q.get("limit", [10])[0]), MAX_LIMIT))
    except (TypeError, ValueError): lim = 10
    h.send(200, search(c, qt, rid, lim, prefs.wants_en(getattr(h, "headers", None) or {}))); return True
