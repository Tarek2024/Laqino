# لاقينو — عروض المنتجات في القسم الطبي (المرحلة 2). وحدة مستقلة بنمط notif.py/gsearch.py: لا تستورد server.py.
# صيدلية معتمدة تنشر عروض منتجات غير دوائية (تجميل، أم وطفل، عناية شخصية، مستلزمات) → تُراجَع من الإدارة → تظهر للعميل.
# المسارات:
#   عام:      GET /api/medical/product-categories?region_id=   |   GET /api/medical/products?q=&category_id=&region_id=&limit=&offset=
#   صيدلية:   GET|POST /api/provider/products  |  POST /api/provider/products/<id>/(edit|confirm|delete)
#   إدارة:    GET /api/admin/products?status=  |  POST /api/admin/products/<id>/review
# لا تُرجع أي رقم هاتف أبدًا. إضافة فقط: جدول جديد + تصنيفات فرعية للقسم الطبي؛ لا تعديل على جداول قائمة.
import re, json, time, os
import market, gsearch, notif, region_scope

_H = {}  # دوال server المحقونة (bind) — الوحدة لا تستورد server


def bind(resolve_region=None):
    """يحقن server.init حلّ المنطقة من الإحداثيات (resolve_region) لتستخدمه فلترة الصيدليات بالمنطقة."""
    if resolve_region is not None: _H["resolve_region"] = resolve_region


def related_regions(c, rid):
    """المنطقة + أسلافها حتى المحافظة + فروعها — بتفوّض للدالة الوحيدة region_scope.scope."""
    import region_scope
    return region_scope.scope(c, rid)


UP = os.environ.get("LAQINO_UPLOADS", "uploads")  # نفس مجلد server.py

MAX_LIMIT, SCAN, MAX_PER_PHARMACY, MAX_PRICE, MAX_IMAGES = 50, 1000, 200, 1_000_000, 3
FRESH_DAYS_DEFAULT = 14  # العرض الأقدم من آخر تأكيد بهذه المدة لا يظهر للعملاء (يمكن تغييره من settings.product_fresh_days)
SEED = (("med-cosmetics", "مستحضرات تجميل", 1), ("med-mother-child", "الأم والطفل", 2),
        ("med-personal-care", "عناية شخصية", 3), ("med-supplies", "مستلزمات طبية", 4))
SCHEMA = """
CREATE TABLE IF NOT EXISTS product_offers(id INTEGER PRIMARY KEY,
 provider_id INTEGER NOT NULL REFERENCES providers(user_id), category_id INTEGER NOT NULL REFERENCES categories(id),
 title TEXT NOT NULL, brand TEXT, description TEXT, price REAL NOT NULL CHECK(price>0), old_price REAL,
 available INTEGER NOT NULL DEFAULT 1, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected','deleted')),
 reject_reason TEXT, reviewed_by INTEGER, reviewed_at INTEGER, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, confirmed_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_product_offers ON product_offers(status,category_id);
CREATE INDEX IF NOT EXISTS ix_product_offers_prov ON product_offers(provider_id,status);
CREATE TABLE IF NOT EXISTS product_images(id INTEGER PRIMARY KEY, offer_id INTEGER NOT NULL REFERENCES product_offers(id) ON DELETE CASCADE,
 file_id INTEGER NOT NULL UNIQUE REFERENCES files(id), position INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_product_images ON product_images(offer_id,position);
"""


def enabled(c):
    """مفتاح إظهار المنتجات للعملاء (settings.products_enabled). الافتراضي مطفي: لا يظهر قسم المنتجات عند الإطلاق
    حتى تشغّله الإدارة. لا يمسح أي بيانات ولا يمنع الصيدليات من إضافة عروضها ومراجعة الإدارة لها."""
    r = c.execute("SELECT value FROM settings WHERE key='products_enabled'").fetchone()
    return bool(r) and str(r[0]) == "1"


def global_list_enabled(c):
    """القايمة العامة لكل منتجات الصيدليات (GET /api/medical/products). الافتراضي مطفي (قرار المالك على فرع التطبيق):
    المنتجات بتتعرض جوه صفحة كل صيدلية بس. تتشغّل من الإعدادات بدون كود: settings.products_global_list=1
    (أو POST /api/admin/features {"products_global_list": true}). مابتأثرش على صفحة الصيدلية ولا مسارات المالك/الأدمن."""
    r = c.execute("SELECT value FROM settings WHERE key='products_global_list'").fetchone()
    return bool(r) and str(r[0]) == "1"


def autoseed(c):
    """بذر تلقائي لتصنيفات المنتجات: بدونها تظهر قائمة التصنيف فارغة في لوحة الصيدلية فيفشل نشر أي منتج («تصنيف غير صالح»).
    يعمل فقط حين يكون القسم الطبي مفعّلًا (حتى لا تظهر تصنيفات قبل تفعيل الإدارة للقسم) وحين لا يوجد أي تصنيف فرعي له (فلا يعيد إنشاء ما حذفته الإدارة)."""
    root = c.execute("SELECT id FROM categories WHERE section='medical' AND parent_id IS NULL AND is_active=1 ORDER BY id LIMIT 1").fetchone()
    if root and not c.execute("SELECT 1 FROM categories WHERE section='medical' AND parent_id IS NOT NULL LIMIT 1").fetchone():
        for sl, nm, srt in SEED: c.execute("INSERT OR IGNORE INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,?,?,?,1)", (root[0], "medical", sl, nm, srt))
        c.commit()


def install(c):
    """جدول العروض فقط (إضافة؛ آمنة للتكرار). التصنيفات الفرعية تُنشأ بقرار الإدارة عبر POST /api/admin/products/seed-categories."""
    c.executescript(SCHEMA)
    autoseed(c)
    if "title_en" not in {r[1] for r in c.execute("PRAGMA table_info(product_offers)")}:
        c.execute("ALTER TABLE product_offers ADD COLUMN title_en TEXT")  # الاسم الإنجليزي الاختياري (إضافة فقط، بلا إعادة كتابة صفوف)
    if "description_en" not in {r[1] for r in c.execute("PRAGMA table_info(product_offers)")}:
        c.execute("ALTER TABLE product_offers ADD COLUMN description_en TEXT")  # الوصف الإنجليزي الاختياري (إضافة فقط)
    # إشعارات (triggers بنفس بادئة notif.py `ntf_` فتُحذف معها عند إزالة الإشعارات): للإدارة عند عرض جديد/معدَّل، وللصيدلية عند النشر/الرفض.
    for n, in c.execute("SELECT name FROM sqlite_master WHERE type='trigger' AND name LIKE 'ntf_prod_%'").fetchall(): c.execute("DROP TRIGGER IF EXISTS " + n)
    adm = lambda title: notif._ins("(users.id)", "admin.product", title, body="NEW.title", link="admin:products", ref_type="product", ref_id="NEW.id", frm="FROM users", where="WHERE users.role IN ('admin','staff')")
    T = {"adm_ins": ("AFTER INSERT ON product_offers", "WHEN NEW.status='pending'", adm("عرض منتج جديد بانتظار المراجعة")),
         "adm_upd": ("AFTER UPDATE OF status ON product_offers", "WHEN NEW.status='pending' AND OLD.status IS NOT 'pending'", adm("عرض منتج معدَّل بانتظار المراجعة")),
         "review": ("AFTER UPDATE OF status ON product_offers", "WHEN OLD.status IS NOT NEW.status AND NEW.status IN ('approved','rejected')",
                    notif._ins("NEW.provider_id", "product.review", "CASE NEW.status WHEN 'approved' THEN 'تم نشر عرض المنتج' ELSE 'تم رفض عرض المنتج' END", body="COALESCE(NEW.reject_reason, NEW.title)", link="pharmacy", ref_type="product", ref_id="NEW.id"))}
    for name, (when, cond, body) in T.items(): c.execute("CREATE TRIGGER ntf_prod_%s %s %s BEGIN %s END" % (name, when, cond, body))
    c.commit()


def _en_name(v):
    """اسم إنجليزي اختياري: null أو فاضي = مفيش، وإلا نص مشذّب بحد 60 حرفًا."""
    if v is None: return None
    t = re.sub(r"\s+", " ", str(v)).strip()
    if not t: return None
    if len(t) > 60: raise ValueError("الاسم الإنجليزي: 60 حرفًا كحد أقصى")
    return t


def _fresh_cut(c):
    try: d = float((c.execute("SELECT value FROM settings WHERE key='product_fresh_days'").fetchone() or {"value": FRESH_DAYS_DEFAULT})["value"])
    except (TypeError, ValueError): d = FRESH_DAYS_DEFAULT
    return int(time.time() - max(d, 1) * 86400)


def pickup_label(name_ar, address=""):
    """عنوان الاستلام لطلب توصيل من صيدلية: «صيدلية <الاسم>» — بلا تكرار كلمة «صيدلية» لو الاسم نفسه بيبدأ بها
    (كان بيطلع «صيدلية صيدلية الرياض»)، ومقصوص على 300 حرف زي القيد في delivery_orders.pickup_text."""
    nm = str(name_ar or "").strip()
    label = nm if nm.startswith(("صيدلية", "صيدليه", "صيدليّة")) else "صيدلية " + nm
    return (label + (" — " + str(address) if address else ""))[:300]


def _med_category(c, cid):
    """تصنيف فرعي نشط تحت القسم الطبي (وكل أسلافه نشطة)."""
    r = c.execute("SELECT 1 FROM categories WHERE id=? AND section='medical' AND parent_id IS NOT NULL", (cid,)).fetchone()
    return bool(r) and market.is_visible_category(c, cid)


def _num(v, name, req=True):
    if v in (None, ""):
        if req: raise ValueError("أدخل " + name)
        return None
    if isinstance(v, bool): raise ValueError(name + " غير صالح")
    try: n = float(v)
    except (TypeError, ValueError): raise ValueError(name + " غير صالح")
    if not (0 < n <= MAX_PRICE) or n != n: raise ValueError(name + " غير صالح")
    return round(n, 2)


def _clean(c, d, cur=None):
    """يتحقق من الحقول ويرجع dict نظيفًا. يرفع ValueError برسالة عربية. cur = الصف الحالي عند التعديل."""
    out = {}
    def pick(k): return d[k] if k in d else (cur[k] if cur is not None else None)
    t = re.sub(r"\s+", " ", str(pick("title") or "")).strip()
    if not 3 <= len(t) <= 120: raise ValueError("اسم المنتج من 3 إلى 120 حرفًا")
    out["title"] = t
    en = re.sub(r"\s+", " ", str(pick("title_en") or "")).strip()
    if len(en) > 60: raise ValueError("الاسم الإنجليزي: 60 حرفًا كحد أقصى")
    out["title_en"] = en or None
    out["brand"] = (str(pick("brand") or "").strip()[:60]) or None
    out["description"] = (str(pick("description") or "").strip()[:1000]) or None
    try: cid = int(pick("category_id"))
    except (TypeError, ValueError): raise ValueError("اختر التصنيف")
    if isinstance(pick("category_id"), bool) or not _med_category(c, cid): raise ValueError("تصنيف غير صالح")
    out["category_id"] = cid
    out["price"] = _num(pick("price"), "السعر")
    out["old_price"] = _num(pick("old_price"), "السعر القديم", False)
    if out["old_price"] is not None and out["old_price"] <= out["price"]: raise ValueError("السعر القديم يجب أن يكون أكبر من السعر الحالي")
    return out


def images_for(c, ids):
    out = {i: [] for i in ids}
    if ids:
        for r in c.execute("SELECT offer_id,file_id FROM product_images WHERE offer_id IN (%s) ORDER BY offer_id,position,id" % ",".join("?" * len(ids)), list(ids)): out[r[0]].append(r[1])
    return out


def _check_images(c, uid, raw, offer_id=None):
    if raw is None: return None
    if not isinstance(raw, list) or len(raw) > MAX_IMAGES or len(set(map(repr, raw))) != len(raw) or not all(isinstance(i, int) and not isinstance(i, bool) for i in raw):
        raise ValueError("قائمة الصور غير صالحة (حتى %d صور بلا تكرار)" % MAX_IMAGES)
    for fid in raw:
        r = c.execute("SELECT f.owner_id,(SELECT 1 FROM listing_images WHERE file_id=f.id) li,(SELECT offer_id FROM product_images WHERE file_id=f.id) po FROM files f JOIN market_files mf ON mf.file_id=f.id WHERE f.id=?", (fid,)).fetchone()
        if not r or r["owner_id"] != uid or r["li"] or (r["po"] is not None and r["po"] != offer_id): raise ValueError("صورة غير صالحة")
    return raw


def _set_images(c, offer_id, uid, new, now):
    """يستبدل صور العرض؛ الصور المزالة تُحذف (سجل + ملف) ما لم تكن مستخدمة في مكان آخر. يرجع مسارات الملفات للحذف من القرص بعد الـcommit."""
    old = images_for(c, [offer_id])[offer_id]; drop = []
    c.execute("DELETE FROM product_images WHERE offer_id=?", (offer_id,))
    for i, fid in enumerate(new): c.execute("INSERT INTO product_images(offer_id,file_id,position,created_at) VALUES(?,?,?,?)", (offer_id, fid, i, now))
    for fid in old:
        if fid in new or market.file_used_elsewhere(c, fid): continue
        f = c.execute("SELECT path FROM files WHERE id=? AND owner_id=?", (fid, uid)).fetchone()
        if f: c.execute("DELETE FROM files WHERE id=?", (fid,)); drop.append(f["path"])
    return drop


def _rm(paths):
    for p in paths:
        try: os.remove(os.path.join(UP, p))
        except OSError: pass


def _pub(r):
    return {k: r[k] for k in ("id", "title", "title_en", "brand", "description", "price", "old_price", "category", "category_id", "pharmacy_id", "pharmacy", "address", "region_name", "confirmed_at")}


def _public_where(c, qtext, rid, cid, pharmacy_id=0):
    """شرط WHERE المشترك للعروض العامة (بوابة المنطقة + التصنيف + البحث) + وسائطه."""
    w = ["o.status='approved'", "o.available=1", "o.confirmed_at>?", "p.status='approved'", "o.category_id IN " + market.VISIBLE_CATEGORIES]
    a = [_fresh_cut(c)]
    if rid:
        rel = gsearch._related(c, rid); w.append("p.region_id IN (%s)" % ",".join("?" * len(rel))); a += rel
    if pharmacy_id: w.append("o.provider_id=?"); a.append(pharmacy_id)
    if cid:
        sub = market.subtree_ids(c, cid); w.append("o.category_id IN (%s)" % ",".join("?" * len(sub))); a += sub
    toks = gsearch.split_query(qtext)[0] or gsearch.norm(qtext).split()  # نفس تطبيع البحث الشامل (عربي + لقب/نوع من الطرفين بس)
    m, ma = gsearch.sql_match(c, toks, "o.title", "o.title_en", "o.brand", "o.description", "k.name_ar", "k.name_en")
    w.append(m); a += ma
    return " AND ".join(w), a


_PUB_FROM = ("FROM product_offers o JOIN providers p ON p.user_id=o.provider_id "
             "JOIN categories k ON k.id=o.category_id JOIN regions g ON g.id=p.region_id ")

_PUB_SELECT = ("SELECT o.id,o.title,o.title_en,o.brand,o.description,o.price,o.old_price,o.category_id,"
               "COALESCE(NULLIF(k.name_en,''),k.name_ar) category,k.name_ar category_ar,k.name_en category_en,"
               "o.confirmed_at,p.user_id pharmacy_id,COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,p.address,"
               "COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name ")


def count_public_products(c, rid, cid=0, pharmacy_id=0):
    """عدد العروض العامة المطابقة بـCOUNT(*) — بلا جلب صفوف ولا تقطيع في بايثون."""
    if not enabled(c): return 0
    where, a = _public_where(c, "", rid, cid, pharmacy_id)
    return int(c.execute("SELECT COUNT(*) " + _PUB_FROM + "WHERE " + where, a).fetchone()[0])


def public_products(c, qtext, rid, cid, limit, offset=0, pharmacy_id=0):
    """عروض منشورة (معتمدة + متوفرة + حديثة + صيدلية معتمدة + تصنيف ظاهر) مرتبة بالأحدث تأكيدًا.

    سقف صلب على الاستعلام: الصفحة بتيجي بـLIMIT (offset+limit+1) مش كل الصفوف، والعدد الكلي
    من COUNT(*) — عشان المسارات اللي بتنادي بدالة البحث الفاضي (عدّاد التصنيفات، منتجات صيدلية،
    القايمة العامة) ما تستهلكش ذاكرة ووقت على كل طلب."""
    if not enabled(c): return [], 0  # المنتجات مخفية من العملاء (الإدارة تتحكم)
    where, a = _public_where(c, qtext, rid, cid, pharmacy_id)
    total = int(c.execute("SELECT COUNT(*) " + _PUB_FROM + "WHERE " + where, a).fetchone()[0])
    lim = max(int(limit or 0), 0); off = max(int(offset or 0), 0)
    if lim <= 0: return [], total
    # +1 عشان نعرف إن فيه صفحة زيادة من غير ما نعدّ في بايثون
    rows = c.execute(_PUB_SELECT + _PUB_FROM + "WHERE " + where + " ORDER BY o.confirmed_at DESC,o.id DESC LIMIT ? OFFSET ?",
                     (*a, lim + 1, off)).fetchall()
    page = [_pub(r) for r in rows[:lim]]
    imgs = images_for(c, [r["id"] for r in page])
    for r in page: r["images"] = imgs[r["id"]]
    return page, total


from core.helpers import clamp_int as _int  # restructure D2
from core.helpers import geo_pair, haversine_km  # صيدليات قريبة منك

# ---- صورة الصيدلية (لوجو/غلاف): نفس عقد ونفس أسماء حقول هوية المحل في shops.py — أعمدة جديدة اختيارية على providers، لا تعديل على عمود قائم.
# الصور تُرفع عبر POST /api/files ثم تُربط هنا، وتُخدم عامة من GET /api/medical/pharmacies/<id>/images/<fid> مع fallback في الواجهة.
_LINKED = ("SELECT file_id FROM listing_images UNION SELECT file_id FROM product_images UNION SELECT file_id FROM exchange_images "
           "UNION SELECT file_id FROM rx_images UNION SELECT file_id FROM courier_documents "
           "UNION SELECT file_id FROM market_files UNION SELECT file_id FROM chat_messages WHERE file_id IS NOT NULL UNION SELECT file_id FROM prescriptions WHERE file_id IS NOT NULL "
           "UNION SELECT avatar_file_id FROM couriers WHERE avatar_file_id IS NOT NULL UNION SELECT photo_file_id FROM doctors WHERE photo_file_id IS NOT NULL "
           "UNION SELECT photo_file_id FROM labs WHERE photo_file_id IS NOT NULL UNION SELECT logo_file_id FROM shops WHERE logo_file_id IS NOT NULL "
           "UNION SELECT cover_file_id FROM shops WHERE cover_file_id IS NOT NULL UNION SELECT logo_file_id FROM providers WHERE logo_file_id IS NOT NULL "
           "UNION SELECT cover_file_id FROM providers WHERE cover_file_id IS NOT NULL")


def _identity_file(c, fid, current):
    """ملف لوجو/غلاف الصيدلية: صورة موجودة ولم تُربط بأي شيء آخر (إلا نفس خانتها الحالية)."""
    if isinstance(fid, bool) or not isinstance(fid, int): raise ValueError("صورة غير صالحة")
    r = c.execute("SELECT mime,(SELECT 1 WHERE f.id IN (%s)) lk FROM files f WHERE f.id=?" % _LINKED, (fid,)).fetchone()
    if not r or not str(r["mime"]).startswith("image/"): raise ValueError("صورة غير صالحة")
    if r["lk"] and current != fid: raise ValueError("صورة غير صالحة")
    return fid


def set_pharmacy_identity(c, provider_id, d):
    """لوجو/غلاف الصيدلية (اختياريان): المفتاح الغائب لا يتغير، وnull يمسح. تُستدعى من /api/admin/providers/<id>/identity."""
    if not isinstance(d, dict) or not any(k in d for k in ("logo_file_id", "cover_file_id")): raise ValueError("حدّد اللوجو أو الغلاف")
    row = c.execute("SELECT logo_file_id,cover_file_id FROM providers WHERE user_id=?", (provider_id,)).fetchone()
    if not row: raise ValueError("الصيدلية غير موجودة")
    new = {}
    for k in ("logo_file_id", "cover_file_id"):
        if k in d: new[k] = None if d[k] is None else _identity_file(c, d[k], row[k])
    lg, cv = new.get("logo_file_id", row["logo_file_id"]), new.get("cover_file_id", row["cover_file_id"])
    if lg is not None and lg == cv: raise ValueError("اللوجو والغلاف لازم يكونوا صورتين مختلفتين")
    c.execute("UPDATE providers SET logo_file_id=?,cover_file_id=? WHERE user_id=?", (lg, cv, provider_id))
    return {"id": provider_id, "logo_file_id": lg, "cover_file_id": cv}


def pharmacy_image_file(c, provider_id, file_id):
    """صورة (لوجو/غلاف) لصيدلية معتمدة بعينها → (path, mime) وإلا None. تخدم GET /api/medical/pharmacies/<id>/images/<fid>."""
    r = c.execute("SELECT f.path,f.mime FROM providers p JOIN files f ON f.id IN (p.logo_file_id,p.cover_file_id) WHERE p.user_id=? AND p.status='approved' AND f.id=?", (provider_id, file_id)).fetchone()
    return (r["path"], r["mime"]) if r else None


def pharmacy_public_image(c, file_id):
    """هل الملف لوجو/غلاف صيدلية معتمدة؟ (للعرض العام عبر /api/files/<id>، نفس نمط shops.public_image)."""
    return bool(c.execute("SELECT 1 FROM providers WHERE status='approved' AND (logo_file_id=? OR cover_file_id=?)", (file_id, file_id)).fetchone())


def pharmacy_region_block(c, u, provider_region_id, req_rid=None):
    """بوابة منطقة صفحة الصيدلية. ترجع dict رد 403 جاهز لو الطالب برّه نطاق
    الصيدلية، أو None لو مسموح.

    - الإدارة/الموظفين بلا فحص.
    - المسجّل: نطاقه من حسابه (region_scope.scope: منطقته + أسلافها + فروعها)؛ وبلا منطقة = مسموح.
    - الزائر: نطاقه اللي بعته مع الطلب (region_id أو هيدر X-Region-Id)، ولو مفيش = 403 يختار منطقته
      (نفس بوابة _region_gate في server.py — التعريف واحد في region_scope.gate).
    الاستخدام واحد في صفحة الصيدلية وعدّاد الأقسام — عشان ما يبقاش فيه تعريفين.
    """
    return region_scope.gate(c, u, provider_region_id, req_rid, out_msg="الصيدلية دي مش في منطقتك")

def offer_counts_in_category(c, cid):
    """(كل العروض، غير المحذوفة) في التصنيف — حارس حذف الأقسام.
    العروض المحذوفة منطقيًا بتتحسب كمان لأن صفها لسه موجود وبيشاور على التصنيف (FK)، فحذف التصنيف بيكسرها."""
    r = c.execute("SELECT COUNT(*), COALESCE(SUM(CASE WHEN status!='deleted' THEN 1 ELSE 0 END),0) FROM product_offers WHERE category_id=?", (cid,)).fetchone()
    return (r[0] or 0), (r[1] or 0)


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب. h = معالج السيرفر (send/body). الأخطاء تُرجَع مباشرة عبر h.send."""
    if not path.startswith(("/api/medical/product", "/api/medical/pharmacies", "/api/provider/products", "/api/provider/open", "/api/provider/name", "/api/provider/identity", "/api/admin/products")): return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    if method == "GET" and path == "/api/medical/product-categories":
        if not enabled(c): h.send(200, []); return True
        autoseed(c)
        rid = _int(q.get("region_id", [0])[0], 0, 0, 2 ** 62)
        if not rid and u and u["region_id"]: rid = u["region_id"]  # a7 groundwork: استنتاج منطقة العميل من حسابه عند غياب الفلتر
        cats = c.execute("SELECT k.id,k.name_ar,k.name_en,k.icon,k.image_file_id FROM categories k WHERE k.section='medical' AND k.parent_id IS NOT NULL AND k.is_active=1 AND k.id IN " + market.VISIBLE_CATEGORIES + " ORDER BY k.sort,k.id").fetchall()
        # بلا منطقة معروفة: التصنيفات تظهر بعدد صفر (بلا أي أعداد من مناطق تانية)، والواجهة تطلب اختيار المنطقة
        h.send(200, [{"id": k["id"], "name_ar": k["name_ar"], "name_en": k["name_en"], "name": k["name_en"] or k["name_ar"], "icon": k["icon"], "image_file_id": k["image_file_id"], "image_url": ("/api/medical/categories/%d/image/%d" % (k["id"], k["image_file_id"])) if k["image_file_id"] else None, "count": count_public_products(c, rid, k["id"]) if rid else 0} for k in cats],
               extra={"X-Laqino-Scope": "region" if rid else "none", "X-Laqino-Region": str(rid or "none")}); return True
    if method == "GET" and path == "/api/medical/pharmacies":  # «صيدليات قريبة منك»: المعتمدة + distance_km عند تمرير lat/lng (عام، بلا هاتف)
        la, ln = geo_pair(q.get("lat", [None])[0], q.get("lng", [None])[0])
        # فلترة بالمنطقة: region_id صريح، وإلا من الإحداثيات؛ وبلا أي منهما تُرجَع كل الصيدليات مع scope='all'
        _rs = (q.get("region_id") or [""])[0]
        if _rs not in (None, ""):
            if not str(_rs).strip().isdigit() or len(str(_rs).strip()) > 9: return err(400, "قيمة الفلتر غير صالحة")
        # نطاق الطالب: منطقة حسابه المحفوظة، أو هيدر X-Region-Id المُتحقَّق منه، أو منطقته كزائر — مش بارام حر.
        rid = region_scope.list_region(c, u, q, getattr(h, "headers", None)) or 0
        if not rid and la is not None and callable(_H.get("resolve_region")):
            try:
                _r, _d, _st = _H["resolve_region"](c, la, ln)
                if _r: rid = region_scope.usable(c, int(_r["id"])) or 0
            except Exception: rid = 0
        if not rid:  # بلا منطقة معروفة: ما نرجّعش كل الدولة — العميل يختار منطقته
            if str((q.get("with_meta", ["0"])[0] or "0")) == "1":
                h.send(200, {"items": [], "scope": "none", "region_id": None, "region_name": None, "needs_region": True}); return True
            h.send(200, [], extra={"X-Laqino-Scope": "none", "X-Laqino-Region": "none"}); return True
        w, args = ["p.status='approved'"], []
        rname = None
        if rid:
            rel = related_regions(c, rid)
            w.append("p.region_id IN (%s)" % ",".join("?" * len(rel))); args += rel
            rr = c.execute("SELECT name_ar FROM regions WHERE id=?", (rid,)).fetchone()
            rname = rr[0] if rr else None
        rows = c.execute("SELECT p.user_id id,p.name_ar,p.name_en,p.address,p.region_id,p.lat,p.lng,p.distribution_enabled,p.is_open,p.logo_file_id,p.cover_file_id,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name FROM providers p JOIN regions g ON g.id=p.region_id WHERE " + " AND ".join(w) + " ORDER BY p.user_id", args).fetchall()
        out = []
        for r in rows:
            dk = round(haversine_km(la, ln, r["lat"], r["lng"]), 2) if la is not None and r["lat"] is not None and r["lng"] is not None else None
            out.append({"id": r["id"], "name_ar": r["name_ar"], "name_en": r["name_en"], "name": r["name_en"] or r["name_ar"], "address": r["address"], "region_id": r["region_id"], "region_name": r["region_name"],
                        "lat": r["lat"], "lng": r["lng"], "distribution_enabled": bool(r["distribution_enabled"]), "is_open": bool(r["is_open"]),
                        "logo_file_id": r["logo_file_id"], "cover_file_id": r["cover_file_id"], "distance_km": dk})
        out.sort(key=(lambda x: (x["distance_km"] is None, x["distance_km"] or 0, x["name_ar"])) if la is not None else (lambda x: x["name_ar"]))  # المسافة ترتيب داخل النتيجة المفلترة
        if str((q.get("with_meta", ["0"])[0] or "0")) == "1":  # الشكل الموسّع الاختياري: القايمة + نطاق الفلترة
            h.send(200, {"items": out, "scope": "region" if rid else "all", "region_id": rid or None, "region_name": rname, "needs_region": not rid}); return True
        h.send(200, out, extra={"X-Laqino-Scope": "region" if rid else "all", "X-Laqino-Region": str(rid or "none")}); return True
    m = re.fullmatch(r"/api/medical/pharmacies/(\d{1,9})/images/(\d{1,9})", path)
    if method == "GET" and m:  # صورة صيدلية معتمدة (لوجو/غلاف): عامة ومخزَّنة في المتصفح، مثل /api/shops/<id>/images/<fid>
        pid, fid = int(m[1]), int(m[2]); r = pharmacy_image_file(c, pid, fid); public = bool(r)
        if not r:  # غير معتمدة بعد: الصيدلية صاحبة الصورة والإدارة فقط (معاينة قبل الاعتماد) — بلا تخزين في المتصفح
            if not (u and (u["id"] == pid or u["role"] in ("admin", "staff"))): return err(404, "غير موجود")
            r = c.execute("SELECT f.path,f.mime FROM providers p JOIN files f ON f.id IN (p.logo_file_id,p.cover_file_id) WHERE p.user_id=? AND f.id=?", (pid, fid)).fetchone()
            if not r: return err(404, "غير موجود")
        try:
            with open(os.path.join(UP, r[0]), "rb") as fh: raw = fh.read()
        except OSError: return err(404, "غير موجود")
        h.send(200, None, r[1], raw, {"Cache-Control": "public, max-age=3600" if public else "private, no-store"}); return True
    if method == "POST" and path == "/api/provider/open":  # الصيدلية تفتح/تقفل نفسها (نفس نمط صاحب المحل في shops.py)
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب صيدلية معتمد مطلوب")
        v = 1 if (h.body() or {}).get("is_open") else 0
        c.execute("UPDATE providers SET is_open=? WHERE user_id=?", (v, u["id"])); c.commit()
        h.send(200, {"id": u["id"], "is_open": bool(v)}); return True
    if method == "POST" and path == "/api/provider/name":  # الصيدلية تعدّل اسمها الإنجليزي الاختياري بنفسها؛ الاسم العربي يفضل قرار الإدارة
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=?", (u["id"],)).fetchone(): return err(403, "حساب صيدلية مطلوب")
        try: en = _en_name((h.body() or {}).get("name_en"))
        except ValueError as e: return err(400, str(e))
        c.execute("UPDATE providers SET name_en=? WHERE user_id=?", (en, u["id"])); c.commit()
        h.send(200, {"name_en": en}); return True
    mcc = re.fullmatch(r"/api/medical/pharmacies/(\d+)/category-counts", path)
    if method == "GET" and mcc:  # إحصاء أقسام الصيدلية على كل المنشور، مش على الصفحة المحمّلة
        pid = int(mcc[1])
        _pv = c.execute("SELECT region_id FROM providers WHERE user_id=? AND status='approved'", (pid,)).fetchone()
        if not _pv: return err(404, "غير موجود")
        if not enabled(c): h.send(200, {"items": [], "total": 0}); return True
        _blk = pharmacy_region_block(c, u, _pv["region_id"], region_scope.request_region(c, q, getattr(h, "headers", None)))  # نفس بوابة صفحة الصيدلية — العدّاد بيكشف وجود أقسام
        if _blk: h.send(403, _blk); return True
        rows = c.execute(
            "SELECT o.category_id id,COALESCE(NULLIF(k.name_en,''),k.name_ar) name,k.name_ar name_ar,k.name_en name_en,COUNT(*) n "
            "FROM product_offers o JOIN providers p ON p.user_id=o.provider_id JOIN categories k ON k.id=o.category_id "
            "WHERE o.provider_id=? AND o.status='approved' AND o.available=1 AND o.confirmed_at>? AND p.status='approved' AND o.category_id IN "
            + market.VISIBLE_CATEGORIES + " GROUP BY o.category_id ORDER BY n DESC,id", (pid, _fresh_cut(c))).fetchall()
        h.send(200, {"items": [{"category_id": r["id"], "name": r["name"], "name_ar": r["name_ar"], "name_en": r["name_en"], "count": r["n"]} for r in rows],
                      "total": sum(r["n"] for r in rows)}); return True
    m = re.fullmatch(r"/api/medical/pharmacies/(\d+)", path)
    if method == "GET" and m:  # صفحة عامة للصيدلية: بيانات الصيدلية المعتمدة + عروضها المنشورة. لا هاتف.
        p = c.execute("SELECT p.user_id id,p.name_ar,p.name_en,p.address,p.logo_file_id,p.cover_file_id,p.region_id,COALESCE(NULLIF(g.name_en,''),g.name_ar) region_name FROM providers p JOIN regions g ON g.id=p.region_id WHERE p.user_id=? AND p.status='approved'", (int(m[1]),)).fetchone()
        if not p: return err(404, "غير موجود")
        _blk = pharmacy_region_block(c, u, p["region_id"], region_scope.request_region(c, q, getattr(h, "headers", None)))
        if _blk: h.send(403, _blk); return True
        lim, off = _int(q.get("limit", [20])[0], 20, 1, MAX_LIMIT), _int(q.get("offset", [0])[0], 0, 0, 10 ** 6)
        _cid = _int(q.get("category_id", [0])[0], 0, 0, 10 ** 9)  # قسم واحد: الشاشة بتعيد الجلب بيه
        items, total = public_products(c, "", 0, _cid, lim, off, p["id"])
        # أقسام الصيدلية (عقد فلاتر): الأقسام اللي عندها منتجات ظاهرة عندها — معتمدة ومتاحة — مرتبة بـsort
        cats = c.execute("SELECT k.id,k.name_ar,k.name_en,k.icon,k.image_file_id FROM categories k WHERE k.id IN (SELECT DISTINCT o.category_id FROM product_offers o WHERE o.provider_id=? AND o.status='approved' AND o.available=1) ORDER BY k.sort,k.id", (p["id"],)).fetchall()
        pcats = [{"id": k["id"], "name": k["name_en"] or k["name_ar"], "name_ar": k["name_ar"], "name_en": k["name_en"], "icon": k["icon"], "image_file_id": k["image_file_id"],
                  "image_url": ("/api/medical/categories/%d/image/%d" % (k["id"], k["image_file_id"])) if k["image_file_id"] else None} for k in cats]
        h.send(200, {**dict(p), "items": items, "total": total, "categories": pcats}); return True
    m = re.fullmatch(r"/api/medical/products/(\d+)/images/(\d+)", path)
    if method == "GET" and m:  # عام للعرض المنشور؛ غير المنشور لصاحبه والإدارة فقط (404 لغيرهم)
        if not enabled(c) and not (u and u["role"] in ("admin", "staff")): return err(404, "غير موجود")
        r = c.execute("SELECT o.status,o.provider_id,o.category_id,p.status pst,f.path,f.mime FROM product_images i JOIN product_offers o ON o.id=i.offer_id JOIN providers p ON p.user_id=o.provider_id JOIN files f ON f.id=i.file_id WHERE i.offer_id=? AND i.file_id=?", (int(m[1]), int(m[2]))).fetchone()
        if not r or r["status"] == "deleted": return err(404, "غير موجود")
        public = r["status"] == "approved" and r["pst"] == "approved" and market.is_visible_category(c, r["category_id"])
        if not public and not (u and (u["id"] == r["provider_id"] or u["role"] in ("admin", "staff"))): return err(404, "غير موجود")
        try: raw = open(os.path.join(UP, r["path"]), "rb").read()
        except OSError: return err(404, "غير موجود")
        h.send(200, None, r["mime"], raw, {"Cache-Control": "public, max-age=3600" if public else "private, no-store"}); return True
    if method == "GET" and path == "/api/medical/products":
        if not global_list_enabled(c): h.send(200, {"items": [], "total": 0}); return True
        qt = (q.get("q", [""])[0] or "").strip()[:80]
        rid, cid = _int(q.get("region_id", [0])[0], 0, 0, 2 ** 62), _int(q.get("category_id", [0])[0], 0, 0, 2 ** 62)
        if not rid and u and u["region_id"]: rid = u["region_id"]  # a7 groundwork: استنتاج منطقة العميل من حسابه عند غياب الفلتر
        if not rid: h.send(200, {"items": [], "total": 0, "needs_region": True}); return True  # بلا منطقة: ما نعرضش منتجات كل الدولة
        lim, off = _int(q.get("limit", [20])[0], 20, 1, MAX_LIMIT), _int(q.get("offset", [0])[0], 0, 0, 10 ** 6)
        items, total = public_products(c, qt, rid, cid, lim, off)
        h.send(200, {"items": items, "total": total}); return True

    if path.startswith("/api/admin/products"):
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff"): return err(403, "ليس لديك صلاحية")
        if method == "GET" and path == "/api/admin/products":
            st = q.get("status", ["pending"])[0]
            if st not in ("pending", "approved", "rejected", "all"): return err(400, "حالة غير صالحة")  # all = كل الحالات (فلتر التبويب، ١٢ ديسمبر ٢٠٢٦)
            _sel = ("SELECT o.id,o.title,o.title_en,o.description,o.description_en,o.brand,o.price,o.old_price,o.available,o.status,o.reject_reason,o.created_at,o.category_id,k.name_ar category,k.name_en category_en,p.name_ar pharmacy,p.name_en pharmacy_en,p.status pharmacy_status "
                    "FROM product_offers o JOIN providers p ON p.user_id=o.provider_id JOIN categories k ON k.id=o.category_id ")
            rows = [dict(r) for r in (c.execute(_sel + "ORDER BY o.id LIMIT 200") if st == "all" else c.execute(_sel + "WHERE o.status=? ORDER BY o.id LIMIT 200", (st,)))]
            imgs = images_for(c, [r["id"] for r in rows])
            for r in rows: r["images"] = imgs[r["id"]]
            h.send(200, rows); return True
        if method == "POST" and path == "/api/admin/products/seed-categories":  # يُنشئ الناقص فقط (بالـ slug)؛ لا يعدّل ولا يعيد تفعيل ما عطّلته الإدارة
            root = c.execute("SELECT id FROM categories WHERE section='medical' AND parent_id IS NULL ORDER BY id LIMIT 1").fetchone()
            if not root: return err(409, "لا يوجد جذر للقسم الطبي")
            n = sum(c.execute("INSERT OR IGNORE INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,?,?,?,1)", (root["id"], "medical", sl, nm, srt)).rowcount for sl, nm, srt in SEED)
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "product.seed_categories", None, json.dumps({"created": n}), int(time.time())))
            c.commit(); h.send(200, {"ok": True, "created": n}); return True
        m = re.fullmatch(r"/api/admin/products/(\d+)/review", path)
        if method == "POST" and m:
            d = h.body(); st = d.get("status"); reason = str(d.get("reason") or "").strip()[:300]
            if st not in ("approved", "rejected"): return err(400, "حالة غير صالحة")
            if st == "rejected" and not reason: return err(400, "اكتب سبب الرفض")
            n = c.execute("UPDATE product_offers SET status=?,reject_reason=?,reviewed_by=?,reviewed_at=?,confirmed_at=CASE WHEN ?='approved' THEN ? ELSE confirmed_at END WHERE id=? AND status='pending'",
                          (st, reason or None, u["id"], int(time.time()), st, int(time.time()), int(m[1]))).rowcount
            if not n: return err(409, "الطلب غير موجود أو سبقت مراجعته")
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "product." + st, m[1], json.dumps(d, ensure_ascii=False), int(time.time())))
            c.commit(); h.send(200, {"ok": True}); return True
        m = re.fullmatch(r"/api/admin/products/(\d+)/en", path)
        if method == "POST" and m:  # الحقول الإنجليزية للمنتج: أدمن فقط، بلا تغيير status (النص الإنجليزي ثانوي)، مع audit
            d = h.body()
            if "title_en" not in d and "description_en" not in d: return err(400, "لا يوجد ما يُحفظ")
            sets, vals = [], []
            if "title_en" in d:
                t = re.sub(r"\s+", " ", str(d.get("title_en") or "")).strip()
                if len(t) > 160: return err(400, "الاسم الإنجليزي: 160 حرفًا كحد أقصى")
                sets.append("title_en=?"); vals.append(t or None)  # نص فاضي = مسح (NULL)
            if "description_en" in d:
                s = str(d.get("description_en") or "").strip()
                if len(s) > 1000: return err(400, "الوصف الإنجليزي: 1000 حرف كحد أقصى")
                sets.append("description_en=?"); vals.append(s or None)
            if not c.execute("SELECT 1 FROM product_offers WHERE id=?", (int(m[1]),)).fetchone(): return err(404, "غير موجود")
            c.execute("UPDATE product_offers SET " + ",".join(sets) + ",updated_at=? WHERE id=?", tuple(vals) + (int(time.time()), int(m[1])))
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "product.en_fields", m[1], json.dumps({k: d.get(k) for k in ("title_en", "description_en") if k in d}, ensure_ascii=False), int(time.time())))
            c.commit(); h.send(200, {"ok": True}); return True
        m = re.fullmatch(r"/api/admin/products/(\d+)/category", path)
        if method == "POST" and m:  # تغيير قسم منتج قائم (١٢ ديسمبر ٢٠٢٦): الحقل الوحيد اللي بيتكتب هو category_id، بلا لمس الاسم/السعر/الحالة
            d = h.body()
            raw = d.get("category_id") if isinstance(d, dict) else None
            # صارم: عدد صحيح أو نص رقمي صحيح بس. int(3.9) كان بيقصّها لـ3 بصمت فيحوّل المنتج لقسم غلط (مراجعة هالة ١٢ ديسمبر).
            if isinstance(raw, bool): return err(400, "اختر القسم الجديد")
            if isinstance(raw, int): cid = raw
            elif isinstance(raw, str) and re.fullmatch(r"\s*\d{1,18}\s*", raw): cid = int(raw.strip())
            else: return err(400, "اختر القسم الجديد")
            if not _med_category(c, cid): return err(400, "القسم غير موجود أو غير متاح")  # قسم فرعي طبي فعلي وسلسلة أسلافه نشطة
            pid = int(m[1])
            cur = c.execute("SELECT category_id FROM product_offers WHERE id=?", (pid,)).fetchone()
            if not cur: return err(404, "المنتج غير موجود")
            old_cid = int(cur["category_id"] or 0)
            if old_cid == cid: h.send(200, {"ok": True, "category_id": cid, "changed": False}); return True  # نفس القسم: مفيش كتابة ولا سطر في السجل
            c.execute("UPDATE product_offers SET category_id=?,updated_at=? WHERE id=?", (cid, int(time.time()), pid))
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "product.category", m[1], json.dumps({"from": old_cid, "to": cid}, ensure_ascii=False), int(time.time())))
            c.commit(); h.send(200, {"ok": True, "category_id": cid, "changed": True}); return True
        return err(404, "غير موجود")

    m = re.fullmatch(r"/api/provider/identity/images/(\d{1,9})", path)
    if method == "GET" and m:  # معاينة الصيدلية لصورتها هي قبل الاعتماد — المسار العام يشترط approved
        if not u: return err(401, "سجّل الدخول أولًا")
        r = c.execute("SELECT f.path,f.mime FROM providers p JOIN files f ON f.id IN (p.logo_file_id,p.cover_file_id) WHERE p.user_id=? AND f.id=?", (u["id"], int(m[1]))).fetchone()
        if not r: return err(404, "غير موجود")
        try:
            with open(os.path.join(UP, r[0]), "rb") as fh: raw = fh.read()
        except OSError: return err(404, "غير موجود")
        h.send(200, None, r[1], raw, {"Cache-Control": "private, no-store"}); return True
    if path == "/api/provider/identity":  # هوية الصيدلية من الصيدلية نفسها: لوجو/غلاف (نفس عقد هوية المحل في shops.py:363)
        if not u: return err(401, "سجّل الدخول أولًا")
        pv = c.execute("SELECT status,logo_file_id,cover_file_id FROM providers WHERE user_id=?", (u["id"],)).fetchone()
        if not pv: return err(403, "حساب صيدلية مطلوب")  # الصيدلية ترفع هويتها وهي بانتظار الاعتماد؛ الظهور العام يظل للمعتمدة فقط
        if method == "GET":
            h.send(200, {"id": u["id"], "logo_file_id": pv["logo_file_id"], "cover_file_id": pv["cover_file_id"]}); return True
        if method == "POST":
            d = h.body()
            if not isinstance(d, dict): return err(400, "حدّد اللوجو أو الغلاف")
            for k in ("logo_file_id", "cover_file_id"):  # الصيدلية تربط صورًا تملكها هي فقط (الأدمن يربط أي صورة غير مستخدمة عبر مساره)
                fid = d.get(k)
                if fid is not None and (not isinstance(fid, int) or isinstance(fid, bool) or not c.execute("SELECT 1 FROM files WHERE id=? AND owner_id=?", (fid, u["id"])).fetchone()):
                    return err(400, "صورة غير صالحة")
            try: res = set_pharmacy_identity(c, u["id"], d)
            except ValueError as e: return err(400, str(e))
            c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "provider.identity", str(u["id"]), json.dumps(res), int(time.time())))
            c.commit(); h.send(200, res); return True
        return err(404, "غير موجود")
    if path.startswith("/api/provider/products"):
        if not u: return err(401, "سجّل الدخول أولًا")
        pv = c.execute("SELECT * FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()
        if not pv: return err(403, "حساب الصيدلية غير معتمد")
        pid, now = u["id"], int(time.time())
        if method == "GET" and path == "/api/provider/products":
            autoseed(c)
            rows = [dict(r) for r in c.execute("SELECT o.id,o.title,o.title_en,o.brand,o.description,o.price,o.old_price,o.available,o.status,o.reject_reason,o.category_id,k.name_ar category,k.name_en category_en,o.confirmed_at "
                                               "FROM product_offers o JOIN categories k ON k.id=o.category_id WHERE o.provider_id=? AND o.status!='deleted' ORDER BY o.id DESC LIMIT ?", (pid, MAX_PER_PHARMACY + 50))]
            imgs = images_for(c, [r["id"] for r in rows])
            for r in rows: r["images"] = imgs[r["id"]]
            h.send(200, rows); return True
        if method == "POST" and path == "/api/provider/products":
            if c.execute("SELECT COUNT(*) FROM product_offers WHERE provider_id=? AND status!='deleted'", (pid,)).fetchone()[0] >= MAX_PER_PHARMACY: return err(429, "وصلت للحد الأقصى من العروض (%d)" % MAX_PER_PHARMACY)
            d = h.body()
            try: f = _clean(c, d); imgs = _check_images(c, pid, d.get("image_file_ids"))
            except ValueError as e: return err(400, str(e))
            cur = c.execute("INSERT INTO product_offers(provider_id,category_id,title,title_en,brand,description,price,old_price,available,created_at,updated_at,confirmed_at) VALUES(?,?,?,?,?,?,?,?,1,?,?,?)",
                            (pid, f["category_id"], f["title"], f["title_en"], f["brand"], f["description"], f["price"], f["old_price"], now, now, now))
            if imgs: _set_images(c, cur.lastrowid, pid, imgs, now)
            c.commit(); h.send(200, {"ok": True, "id": cur.lastrowid, "status": "pending"}); return True
        m = re.fullmatch(r"/api/provider/products/(\d+)/(edit|confirm|delete)", path)
        if method == "POST" and m:
            cur = c.execute("SELECT * FROM product_offers WHERE id=? AND provider_id=? AND status!='deleted'", (int(m[1]), pid)).fetchone()
            if not cur: return err(404, "غير موجود")
            act = m[2]
            if act == "delete":
                c.execute("UPDATE product_offers SET status='deleted',updated_at=? WHERE id=?", (now, cur["id"])); drop = _set_images(c, cur["id"], pid, [], now)
                c.commit(); _rm(drop); h.send(200, {"ok": True}); return True
            d = h.body()
            if act == "confirm":  # تأكيد حديث للسعر/التوفر؛ لا يعيد المراجعة ولا يغيّر المحتوى
                try:
                    price = _num(d["price"], "السعر") if "price" in d else cur["price"]
                    old = _num(d["old_price"], "السعر القديم", False) if "old_price" in d else cur["old_price"]
                    if old is not None and old <= price: raise ValueError("السعر القديم يجب أن يكون أكبر من السعر الحالي")
                except ValueError as e: return err(400, str(e))
                # 11 ديسمبر 2026 (بند ٢٣): bool("false") = True، فكان العميل اللي بيبعت "false" نصًا
                # بيسيب المنتج متاح. بقى النص بيتفهم زي ما هو متوقع: false/0/no/off/"" = غير متاح.
                def _av(v):
                    if isinstance(v, str):
                        return 0 if v.strip().lower() in ("", "0", "false", "no", "off", "none") else 1
                    return int(bool(v))
                av = _av(d["available"]) if "available" in d else cur["available"]
                c.execute("UPDATE product_offers SET price=?,old_price=?,available=?,confirmed_at=?,updated_at=? WHERE id=?", (price, old, av, now, now, cur["id"]))
                c.commit(); h.send(200, {"ok": True}); return True
            try: f = _clean(c, d, cur); new_imgs = _check_images(c, pid, d.get("image_file_ids") if "image_file_ids" in d else None, cur["id"])
            except ValueError as e: return err(400, str(e))
            old_imgs = images_for(c, [cur["id"]])[cur["id"]]
            if (f["title"], f["title_en"], f["brand"], f["description"], f["category_id"]) != (cur["title"], cur["title_en"], cur["brand"], cur["description"], cur["category_id"]) or (new_imgs is not None and new_imgs != old_imgs):
                c.execute("UPDATE product_offers SET title=?,title_en=?,brand=?,description=?,category_id=?,price=?,old_price=?,status='pending',reject_reason=NULL,reviewed_by=NULL,reviewed_at=NULL,confirmed_at=?,updated_at=? WHERE id=?",
                          (f["title"], f["title_en"], f["brand"], f["description"], f["category_id"], f["price"], f["old_price"], now, now, cur["id"])); st = "pending"
            else:
                c.execute("UPDATE product_offers SET price=?,old_price=?,confirmed_at=?,updated_at=? WHERE id=?", (f["price"], f["old_price"], now, now, cur["id"])); st = cur["status"]
            drop = _set_images(c, cur["id"], pid, new_imgs, now) if new_imgs is not None and new_imgs != old_imgs else []
            c.commit(); _rm(drop); h.send(200, {"ok": True, "status": st}); return True
        return err(404, "غير موجود")
    return err(404, "غير موجود")
