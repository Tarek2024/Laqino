# لاقينو — المرحلة 69 (م4 من خطة «محلات في منطقتك»): الدليفري للمحلات في اتجاهين. وحدة مستقلة بنمط provider_delivery.py: لا تستورد server.py (ما تحتاجه يمرّره server.bind).
# 1) المحل يطلب مندوب (origin_type='shop_pickup'): نفس زر الصيدلية بالظبط — أول مندوب متاح يستلم الأوردر من المحل وينتهي الطلب لحظة الاستلام، بلا أجرة داخل التطبيق.
#    المراحل والقبول المباشر وتحصيل العمولة عند الاستلام يعالجها server.py عبر PICKUP_KINDS (تضم provider_pickup وshop_pickup) فلا تكرار لمنطق المندوب.
# 2) العميل يطلب من المحل (origin_type='shop_order'): أصناف المحل (id + كمية) تتحوّل لطلب توصيل عادي من المحل إلى عنوان العميل، والمندوب يوصله مباشرة بدورة الطلب العادي كاملة
#    (أجرة المندوب تُقترح وتُوافق عليها، رمز التسليم، التأكيد، التقييم). أجرة المنطقة ثابتة من region_fees لمنطقة المحل مثل توصيل الصيدلية. بلا سلة: محل واحد في الطلب.
#    المحل يُشعَر بالطلب (trigger ntf_shop_) ويراه في قائمته ويقدر يرفضه قبل الاستلام. ثمن الأصناف لا يمر على النظام (لا مدفوعات في المشروع)؛ يُعرض للعميل والمحل فقط.
# جدول إضافي واحد shop_delivery_links يربط الطلب بالمحل. عمود delivery_orders.origin_type يضيفه provider_delivery.install.
# المسارات:
#   مالك المحل: POST /api/owner/shops/<id>/delivery-request | GET /api/owner/shops/<id>/delivery-requests | GET /api/owner/shops/<id>/orders | POST /api/owner/shops/<id>/orders/<oid>/reject
#   عميل:       GET /api/shops/<id>/menu (نص فقط؛ الصور في م5) | POST /api/shops/<id>/order
#   إدارة:      GET (admin/staff) | POST (admin فقط) /api/admin/shop-delivery
# م79 (phase-79): المحل يطلب مندوب صار مطابقًا للصيدلية بعد م2: 4 مراحل حتى التسليم للعميل، تفاصيل اختيارية، تأكيد التسليم يدويًا، وإحصائيات في shop_delivery_stats.py.
# المفتاح settings.shop_delivery_enabled (مطفي افتراضيًا ويشترط أيضًا shops_enabled) + settings.shop_delivery_commission (عمولة ثابتة على المندوب لطلب «المحل يطلب مندوب» فقط؛ 0 = مجانية).
import re, json, time, secrets, sqlite3
import notif, shops, provider_delivery as pd
import region_scope

PICKUP, ORDER = "shop_pickup", "shop_order"  # قيم delivery_orders.origin_type
MAX_LINES, MAX_QTY, MAX_PER_HOUR = 20, 50, 10
PRE_PICKUP = ("searching", "assigned", "heading_pickup")  # م85: المراحل اللي ينفع فيها المحل يقبل/يعلّم جاهز (قبل ما المندوب يستلم)
PRE_PICKUP_SQL = "('searching','assigned','heading_pickup')"
_H = {}
SCHEMA = """
CREATE TABLE IF NOT EXISTS shop_delivery_links(order_id INTEGER PRIMARY KEY REFERENCES delivery_orders(id), shop_id INTEGER NOT NULL REFERENCES shops(id),
 kind TEXT NOT NULL CHECK(kind IN('shop_pickup','shop_order')), items_json TEXT, items_total REAL, note TEXT, created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_sdl_shop ON shop_delivery_links(shop_id,kind,order_id);
"""


def bind(push, push_stop, audit, region, count_sql, region_fee, commission_for, cust_limit, owner_push=None, customer_push=None, wallet_free=None, courier_push=None):
    """يُستدعى من server.init: دفع الطلب للمناديب، إيقاف تكرار الدفع، سجل التدقيق، عدّ الطلبات المفتوحة، أجرة المنطقة، حساب العمولة، سقف طلبات العميل. لا منطقة افتراضية إطلاقًا (قرار المالك). wallet_free غير مستخدم: قبول القاومة بلا حاجز رصيد. courier_push لإيقاظ المندوب عند قاومة جديدة."""
    _H.update(push=push, push_stop=push_stop, audit=audit, region=region, count_sql=count_sql, region_fee=region_fee, commission_for=commission_for, cust_limit=cust_limit, owner_push=owner_push, customer_push=customer_push, wallet_free=wallet_free, courier_push=courier_push)


def _best_effort_push(key, uid, oid=None):
    """oid اختياري: رقم الطلب عشان التطبيق يفتح الطلب نفسه من الإشعار (زي باقي مسارات الطلب)."""
    try:
        callback = _H.get(key)
        if not callback: return
        if oid is not None:
            try: callback(int(uid), int(oid))
            except TypeError: callback(int(uid))  # هوك قديم بمَعامل واحد
        else: callback(int(uid))
    except Exception:
        pass  # الإشعار لا يجوز أن يفشل عملية الطلب الأصلية


def _int_setting(c, k, d, lo, hi):
    try: return max(lo, min(hi, int(float((c.execute("SELECT value FROM settings WHERE key=?", (k,)).fetchone() or [d])[0]))))
    except (TypeError, ValueError, OverflowError): return d


def counter_minutes(c): return _int_setting(c, "cart_counter_minutes", 10, 1, 60)  # قرار المالك: مهلة القاومة 10 دقائق — نفس مفتاح السلة حتى تبقى قاعدة واحدة للنوعين


def _expire_counters(c, now):
    """مهلة القاومة: pending ينتهي بعد counter_minutes. Lazy مثل cart._expire_counters — لا مجدول."""
    c.execute("UPDATE fare_counters SET status='expired' WHERE kind='delivery' AND status='pending' AND expires_at<=?", (now,))


def _note(c, uid, kind, title, body=None, link=None, oid=None):
    """إشعار داخل التطبيق (best effort: لا يفشل العملية الأصلية) — مرآة cart._note بـ ref_type الطلب العادي."""
    if not uid: return
    try: c.execute("INSERT OR IGNORE INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)", (uid, kind, title, body, link, "order", oid, int(time.time())))
    except sqlite3.Error: pass


def install(c):
    """جدول الربط + إشعار المحل بطلب العميل. آمن للتكرار؛ يُستدعى بعد shops.install (الذي يعيد كتابة triggers ntf_shop_)."""
    c.executescript(SCHEMA)
    try: c.execute("ALTER TABLE shops ADD COLUMN delivery_enabled INTEGER NOT NULL DEFAULT 1")  # زر «اطلب مندوب» لكل محل على حدة: مفتوح افتراضيًا (سلوك الإنتاج) ويقدر الأدمن يقفله
    except sqlite3.OperationalError as e:
        if "duplicate column name" not in str(e).lower(): raise
    cols = {r[1] for r in c.execute("PRAGMA table_info(shop_delivery_links)")}  # م85 (phase-85): دورة المحل (new→accepted→ready) في أعمدة جديدة هنا فقط؛ حالات delivery_orders لا تتغيّر. ترحيل idempotent بلا حذف شيء
    for col, ddl in (("shop_status", "TEXT NOT NULL DEFAULT 'new'"), ("shop_accepted_at", "INTEGER"), ("shop_ready_at", "INTEGER")):
        if col not in cols: c.execute("ALTER TABLE shop_delivery_links ADD COLUMN %s %s" % (col, ddl))
    c.execute("DROP TRIGGER IF EXISTS ntf_shop_dl_new")
    c.execute("DROP TRIGGER IF EXISTS ntf_shop_dl_stage")
    stage = notif._ins("o.customer_id", "shop.stage", "CASE NEW.shop_status WHEN 'accepted' THEN 'المحل قبل طلبك' ELSE 'طلبك جاهز للاستلام من المحل' END", body="'طلب رقم ' || NEW.order_id", link="orders", ref_type="order", ref_id="NEW.order_id", frm="FROM delivery_orders o", where="WHERE o.id=NEW.order_id")
    c.execute("CREATE TRIGGER ntf_shop_dl_stage AFTER UPDATE OF shop_status ON shop_delivery_links WHEN NEW.kind='shop_order' AND NEW.shop_status IN ('accepted','ready') AND OLD.shop_status IS NOT NEW.shop_status BEGIN %s END" % stage)
    body = notif._ins("(shops.owner_id)", "shop.order", "طلب جديد من عميل", body="'طلب رقم ' || NEW.order_id", link="shoporders", ref_type="order", ref_id="NEW.order_id", frm="FROM shops", where="WHERE shops.id=NEW.shop_id")
    c.execute("CREATE TRIGGER ntf_shop_dl_new AFTER INSERT ON shop_delivery_links WHEN NEW.kind='shop_order' BEGIN %s END" % body)
    c.commit()


def settings(c):
    g = lambda k: (c.execute("SELECT value FROM settings WHERE key=?", (k,)).fetchone() or [None])[0]
    try: comm = max(0.0, float(g("shop_delivery_commission") or 0))
    except (TypeError, ValueError): comm = 0.0
    return str(g("shop_delivery_enabled") or "0") == "1" and shops.enabled(c), str(g("shop_delivery_enabled") or "0") == "1", comm


RC_TYPE, RC_VALUE = "restaurant_delivery_commission_type", "restaurant_delivery_commission_value"
def restaurant_commission(c):
    """(type, value) of the courier commission for customer orders from restaurant-type shops, or None when not set (restaurant orders then carry 0 commission)."""
    g = lambda k: (c.execute("SELECT value FROM settings WHERE key=?", (k,)).fetchone() or [None])[0]
    t, v = g(RC_TYPE), g(RC_VALUE)
    if t not in ("fixed", "percent") or v is None: return None
    try: v = float(v)
    except (TypeError, ValueError): return None
    return (t, v) if v >= 0 and (t != "percent" or v <= 100) else None

def is_restaurant(c, type_id):
    return bool(c.execute("SELECT 1 FROM shop_types WHERE id=? AND slug='restaurants'", (type_id,)).fetchone())

def rest_settings(c):
    rc = restaurant_commission(c); return {"restaurant_commission_type": rc[0], "restaurant_commission_value": rc[1]} if rc else {}  # keys appear only when set (default response shape unchanged)


def late_minutes(c):
    """حد تأخير مرحلة التوصيل (من الاستلام حتى التسليم للعميل) بالدقائق لطلبات المحلات؛ 0 = بلا إنذار. مفتاح مستقل عن الصيدلية، وافتراضيه نفس افتراضيها."""
    r = c.execute("SELECT value FROM settings WHERE key='shop_delivery_late_minutes'").fetchone()
    try: return max(0, int(float(r[0]))) if r else pd.DEFAULT_LATE_MIN
    except (TypeError, ValueError): return pd.DEFAULT_LATE_MIN


from core.helpers import strict_int as _int  # restructure D3


def _option_int(v):
    """Accept integer option IDs from JSON numbers or decimal strings; reject bools and malformed/oversized values."""
    if isinstance(v, str):
        if not re.fullmatch(r"[0-9]{1,19}", v):
            return None
        try:
            n = int(v)
        except (TypeError, ValueError, OverflowError):
            return None
        return n if 1 <= n <= 2**63 - 1 else None
    return _int(v)


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب. h = معالج السيرفر (send/body). الأخطاء تُرجَع مباشرة عبر h.send."""
    mo = re.fullmatch(r"/api/owner/shops/(\d{1,9})/(delivery-request|delivery-requests|orders)(?:/(\d{1,9})/(reject|accept|ready))?", path)
    mc = re.fullmatch(r"/api/shops/(\d{1,9})/(menu|order)", path)
    md = re.fullmatch(r"/api/owner/shops/(\d{1,9})/delivery-requests/(\d{1,9})/delivered", path)  # م79: «تم التسليم» يدويًا من المحل (مثل الصيدلية)
    ts = re.fullmatch(r"/api/admin/shop-delivery/(\d{1,9})/toggle", path)  # تفعيل الزر لكل محل على حدة (قرار المالك)
    mfc = re.fullmatch(r"/api/shop-delivery/orders/(\d{1,9})/(fare/counter|counter)", path)  # قاومة العميل على أجرة طلب المحل + عرض القاومة للطرفين
    mcr = re.fullmatch(r"/api/shop-delivery/courier/(\d{1,9})/counter/(accept|decline)", path)  # رد المندوب على القاومة
    if path != "/api/admin/shop-delivery" and not ts and not mo and not mc and not md and not mfc and not mcr: return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    ok = lambda obj, code=200: (h.send(code, obj), True)[1]
    audit = lambda act, tgt, det=None: _H["audit"](c, u["id"], act, tgt, det)

    # ---- الإدارة: المفتاح + العمولة
    if path == "/api/admin/shop-delivery":
        if method not in ("GET", "POST"): return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff") or (method == "POST" and u["role"] != "admin"): return err(403, "ليس لديك صلاحية")  # القراءة للموظف أيضًا (تبويب المحلات في الإدارة يفتح له)؛ الكتابة للمدير فقط
        if method == "GET":
            _, en, comm = settings(c); return ok({"enabled": en, "commission": comm, "late_minutes": late_minutes(c), **rest_settings(c)})
        d = h.body(); en = d.get("enabled")
        if not isinstance(en, bool): return err(400, "قيمة التفعيل غير صالحة")
        try: comm = round(float(d.get("commission", 0) or 0), 2)
        except (TypeError, ValueError): return err(400, "قيمة العمولة غير صالحة")
        if not (0 <= comm <= 100000): return err(400, "قيمة العمولة غير صالحة")  # يرفض NaN/inf/سالب
        kv = [("shop_delivery_enabled", "1" if en else "0"), ("shop_delivery_commission", str(comm))]
        if d.get("late_minutes") is not None:  # اختياري: غيابه يُبقي القيمة الحالية
            try: lm = int(float(str(d["late_minutes"]).translate(pd._AR)))
            except (TypeError, ValueError, OverflowError): return err(400, "حد التأخير غير صالح")
            if not (0 <= lm <= 1440): return err(400, "حد التأخير غير صالح")
            kv.append(("shop_delivery_late_minutes", str(lm)))
        rc_clear = False
        if "restaurant_commission_type" in d or "restaurant_commission_value" in d:  # optional: absent keeps the current value; empty value deletes it, so restaurant orders carry 0 commission (free) — it never falls back to the general commission (see restaurant_commission)
            rt, rv = d.get("restaurant_commission_type"), d.get("restaurant_commission_value")
            if rv is None or str(rv).strip() == "": rc_clear = True
            else:
                if rt not in ("fixed", "percent"): return err(400, "نوع العمولة غير صالح")
                try: rv = round(float(str(rv).translate(pd._AR)), 2)
                except (TypeError, ValueError): return err(400, "قيمة العمولة غير صالحة")
                if rv < 0 or (rt == "percent" and rv > 100) or rv > 100000: return err(400, "قيمة العمولة غير صالحة")  # same rule as the general commission; rejects NaN/inf/negative
                kv += [(RC_TYPE, rt), (RC_VALUE, str(rv))]
        for k, x in kv:
            c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, x))
        if rc_clear: c.execute("DELETE FROM settings WHERE key IN (?,?)", (RC_TYPE, RC_VALUE))
        audit("settings.shop_delivery", None, {"enabled": en, "commission": comm, "late_minutes": late_minutes(c), **rest_settings(c)}); c.commit()
        return ok({"enabled": en, "commission": comm, "late_minutes": late_minutes(c), **rest_settings(c)})

    # ---- الإدارة: تفعيل الزر لكل محل على حدة؛ المفتاح العام يظل سيد الموقف
    if ts:
        if method != "POST": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
        en = h.body().get("enabled")
        if not isinstance(en, bool): return err(400, "قيمة التفعيل غير صالحة")
        if not c.execute("UPDATE shops SET delivery_enabled=? WHERE id=?", (1 if en else 0, int(ts[1]))).rowcount: return err(404, "غير موجود")
        audit("shop.delivery_toggle", ts[1], {"enabled": en}); c.commit()
        return ok({"ok": True, "delivery_enabled": en})

    # ---- العميل: قائمة أصناف المحل (نص فقط) وطلب من المحل
    if mc:
        sid, what = int(mc[1]), mc[2]
        if (method, what) not in (("GET", "menu"), ("POST", "order")): return False
        if what == "menu":
            if not shops.enabled(c): return ok({"enabled": False, "shop": None, "items": []})
            s = c.execute("SELECT s.id,s.name_ar,s.name_en,s.region_id,s.is_open,t.name_ar type_name,t.name_ar type_name_ar,t.name_en type_name_en FROM shops s JOIN shop_types t ON t.id=s.type_id WHERE s.id=? AND s.status='approved'", (sid,)).fetchone()
            if not s or not shops.region_ok(c, s["region_id"]): return err(404, "المحل غير موجود")
            # نفس بوابة /profile بالظبط: الزائر لازم يبعت منطقته (region_id أو هيدر X-Region-Id) — رقم المحل ما يبقاش يفتح منيو أي منطقة.
            _g = region_scope.gate(c, u, s["region_id"], region_scope.request_region(c, q, getattr(h, "headers", None)))
            if _g: return (h.send(403, _g), True)[1]
            # تحميل تدريجي: لا نرسل كل أصناف المحل وصورها واختياراتها في أول زيارة.
            # حد الصفحة مضبوط من الخادم حتى لو أرسل العميل قيمة أكبر.
            def _query_int(key, default, minimum, maximum):
                raw = (q.get(key) or [str(default)])[0]
                try: value = int(raw)
                except (TypeError, ValueError): raise ValueError
                if value < minimum or value > maximum: raise ValueError
                return value
            try:
                limit = _query_int("limit", 40, 1, 60)
                offset = _query_int("offset", 0, 0, 1000000)
                category_id = _query_int("category_id", 0, 0, 10**9)
            except ValueError:
                return err(400, "معاملات تحميل المنيو غير صالحة")
            search = str((q.get("q") or [""])[0]).strip()[:80]
            if category_id and not c.execute("SELECT 1 FROM shop_categories WHERE id=? AND shop_id=? AND is_active=1", (category_id, sid)).fetchone():
                return err(400, "القسم المحدد غير صالح لهذا المحل")
            filters = ["shop_id=?", "status='active'", "is_available=1"]
            args = [sid]
            if category_id:
                filters.append("category_id=?"); args.append(category_id)
            if search:
                like = "%" + search.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
                filters.append("(name_ar LIKE ? ESCAPE '\\' OR COALESCE(name_en,'') LIKE ? ESCAPE '\\' OR COALESCE(description,'') LIKE ? ESCAPE '\\')")
                args.extend((like, like, like))  # الاسم الإنجليزي للصنف داخل البحث زي العربي
            where = " AND ".join(filters)
            total_items = c.execute("SELECT COUNT(*) FROM shop_items WHERE " + where, args).fetchone()[0]
            rows = c.execute(
                "SELECT id,name_ar,name_en,description,price,category_id,is_featured FROM shop_items WHERE " + where +
                " ORDER BY is_featured DESC,sort,id LIMIT ? OFFSET ?", (*args, limit, offset)).fetchall()
            item_ids = [r["id"] for r in rows]
            imgs = {}
            if item_ids:
                marks = ",".join("?" * len(item_ids))
                for r in c.execute("SELECT item_id,file_id FROM shop_item_images WHERE item_id IN (" + marks + ") ORDER BY item_id,position,id", item_ids):
                    imgs.setdefault(r["item_id"], []).append(r["file_id"])
            cats = [dict(r) for r in c.execute("SELECT id,name_ar,name_en,sort FROM shop_categories WHERE shop_id=? AND is_active=1 ORDER BY sort,id", (sid,))]
            its = [{"id": r["id"], "name_ar": r["name_ar"], "name_en": r["name_en"], "description": r["description"] or "", "price": r["price"],
                    "category_id": r["category_id"], "is_featured": bool(r["is_featured"]), "image_ids": imgs.get(r["id"], [])}
                   for r in rows]
            opts = shops._item_options(c, sid, item_ids) if item_ids else {}
            popularity = {}
            if item_ids:
                wanted = set(item_ids)
                for rec in c.execute("SELECT l.order_id,l.items_json FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id WHERE l.shop_id=? AND l.kind=? AND o.status!='cancelled'", (sid, ORDER)):
                    try:
                        for line in json.loads(rec["items_json"] or "[]"):
                            iid = line.get("id")
                            if iid in wanted:
                                popularity.setdefault(iid, set()).add(rec["order_id"])
                    except (TypeError, ValueError, AttributeError):
                        continue
            for item in its:
                item["options"] = opts.get(item["id"], [])
                item["orders_count"] = len(popularity.get(item["id"], set()))
            return ok({"enabled": True, "order_enabled": settings(c)[0],
                       # اسم المحل بنفس شكل قائمة المحلات والسلة: name_ar كما هو، name_en الخام (NULL لو مفيش)، وname المترجَم مع fallback
                       "shop": {"id": s["id"], "name_ar": s["name_ar"], "name_en": s["name_en"], "name": (s["name_en"] or s["name_ar"]), "type_name": s["type_name"], "type_name_ar": s["type_name_ar"], "type_name_en": s["type_name_en"], "region_id": s["region_id"], "is_open": bool(s["is_open"])},
                       "categories": cats, "items": its, "total_items": total_items, "limit": limit,
                       "offset": offset, "has_more": offset + len(its) < total_items})
        if not u: return err(401, "سجّل الدخول أولًا")
        on, _, _ = settings(c)
        if not on: return err(403, "الطلب من المحلات غير مفعّل حاليًا")
        d = h.body()
        s = c.execute("SELECT * FROM shops WHERE id=? AND status='approved'", (sid,)).fetchone()
        if not s: return err(404, "المحل غير موجود")
        if not shops.region_ok(c, s["region_id"]): return err(404, "المحل غير موجود")
        # قرار 8 ديسمبر 2026: الطلب من محل واحد بقى عليه حارس المنطقة (كان المنيو مقفول والطلب مفتوح —
        # عميل منطقة 3 كان يطلب من محل في 13 ويتعمل الطلب على منطقة المحل).
        _g = region_scope.order_region_gate(c, u, s["region_id"], "المحل")
        if _g: return (h.send(403, _g), True)[1]
        if s["owner_id"] == u["id"]: return err(403, "لا يمكنك الطلب من محلك")
        if not s["is_open"]: return err(409, "المحل مغلق حاليًا")
        # قرار 5 ديسمبر (مراجعة A/B): لو السلة فيها منتجات صيدلية والطلب جاي على مسار المحل الواحد،
        # الطلب هيطلع بأصناف المحل بس والمنتجات تفضل في السلة — جزء من السلة يضيع في صمت. نرفض برسالة واضحة.
        import cart_products as _cp  # استيراد متأخر: تفادي أي دورة استيراد مع server/cart
        if _cp.enabled(c) and c.execute("SELECT 1 FROM cart_items i JOIN carts ct ON ct.id=i.cart_id WHERE ct.customer_id=? AND i.kind='pharmacy_product' LIMIT 1", (u["id"],)).fetchone():
            return err(409, "سلتك فيها منتجات صيدلية — اطلب من السلة عشان المحل والصيدلية يروحوا في نفس الطلب بتوصيلة واحدة")
        raw = d.get("items")
        if not isinstance(raw, list) or not 1 <= len(raw) <= MAX_LINES: return err(400, "اختر من 1 إلى %d أصناف" % MAX_LINES)
        want, seen_lines = [], set()
        for x in raw:
            iid, qty = (_int(x.get("item_id")), _int(x.get("qty"))) if isinstance(x, dict) else (None, None)
            option_ids = x.get("option_ids", []) if isinstance(x, dict) else None
            if iid is None or qty is None or not 1 <= iid <= 10 ** 12 or not 1 <= qty <= MAX_QTY or not isinstance(option_ids, list) or len(option_ids) > 40:
                return err(400, "بيانات الأصناف والاختيارات غير صالحة")
            normalized_options = [_option_int(v) for v in option_ids]
            if any(v is None or v < 1 for v in normalized_options) or len(set(normalized_options)) != len(normalized_options):
                return err(400, "بيانات الأصناف والاختيارات غير صالحة")
            option_ids = normalized_options
            line_key = (iid, tuple(sorted(option_ids)))
            if line_key in seen_lines: return err(400, "يوجد سطر مكرر بنفس اختيارات الصنف")
            seen_lines.add(line_key)
            want.append({"item_id": iid, "qty": qty, "option_ids": option_ids})
        item_ids = sorted({x["item_id"] for x in want})
        rows = {r["id"]: r for r in c.execute("SELECT id,name_ar,price,is_available FROM shop_items WHERE shop_id=? AND status='active' AND id IN (%s)" % ",".join("?" * len(item_ids)), (sid, *item_ids))}
        if len(rows) != len(item_ids): return err(400, "صنف غير موجود في هذا المحل")
        lines = []
        for requested in want:
            iid, qty = requested["item_id"], requested["qty"]
            item = rows[iid]
            if not item["is_available"]: return err(409, "الصنف «%s» غير متاح حاليًا" % item["name_ar"])
            option_ids = requested["option_ids"]
            selected = []
            if option_ids:
                selected = c.execute("SELECT id,group_name,group_kind,option_name,price_delta FROM shop_item_options WHERE shop_id=? AND item_id=? AND is_active=1 AND id IN (%s)" % ",".join("?" * len(option_ids)), (sid, iid, *option_ids)).fetchall()
                if len(selected) != len(option_ids): return err(400, "اختيار غير صالح لهذا الصنف")
            selected_groups = {}
            for opt in selected:
                if opt["group_kind"] == "variant":
                    if selected_groups.get(opt["group_name"], 0): return err(400, "اختر قيمة واحدة فقط من كل مجموعة أحجام")
                selected_groups[opt["group_name"]] = selected_groups.get(opt["group_name"], 0) + 1
            required_groups = [r["group_name"] for r in c.execute("SELECT group_name FROM shop_item_options WHERE shop_id=? AND item_id=? AND is_active=1 AND group_kind='variant' AND is_required=1 GROUP BY group_name", (sid, iid))]
            if any(not selected_groups.get(group) for group in required_groups): return err(400, "اختر الحجم أو النوع المطلوب للصنف «%s»" % item["name_ar"])
            unit_price = round(float(item["price"]) + sum(float(opt["price_delta"]) for opt in selected), 2)
            if not 0 < unit_price <= 1000000: return err(400, "سعر الصنف بعد الاختيارات غير صالح")
            options_snapshot = [{"id": opt["id"], "group_name": opt["group_name"], "kind": opt["group_kind"], "name": opt["option_name"], "price_delta": opt["price_delta"]} for opt in selected]
            line = {"id": iid, "name": item["name_ar"], "price": unit_price, "qty": qty}
            if options_snapshot:
                line["base_price"] = item["price"]
                line["options"] = options_snapshot
            lines.append(line)
        total = round(sum(x["price"] * x["qty"] for x in lines), 2)
        note = re.sub(r"\s+", " ", str(d.get("note") or "")).strip()[:300]
        dr = str(d.get("dropoff_text", "")).strip()
        if len(dr) < 3: return err(400, "عنوان التسليم مطلوب")
        try: dla, dln = shops._geo({"lat": d.get("dropoff_lat"), "lng": d.get("dropoff_lng")})
        except ValueError as e: return err(400, str(e))
        # قرار 6:02: التوصيل متاح بلا أجرة منطقة افتراضية — المندوب يقترح والعميل يوافق
        _hk = (h.headers.get("Idempotency-Key") or "").strip()
        if _hk and len(_hk) < 8: return err(400, "Idempotency-Key لازم 8 حروف على الأقل")
        rk = str(d.get("request_key") or _hk or "").strip()[:64] or None
        if rk:
            dup = c.execute("SELECT id,status,delivery_code FROM delivery_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
            if dup: return ok({"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
        if c.execute("SELECT COUNT(*) FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id WHERE o.customer_id=? AND l.kind=? AND l.created_at>?", (u["id"], ORDER, int(time.time()) - 3600)).fetchone()[0] >= MAX_PER_HOUR: return err(429, "طلبات كثيرة من المحلات في ساعة، حاول لاحقًا")  # م6: سقف إساءة الاستخدام
        if c.execute(_H["count_sql"], (u["id"],)).fetchone()[0] >= _H["cust_limit"]: return err(429, "لديك طلبات توصيل مفتوحة كثيرة، أكمل أو ألغِ بعضها أولًا")
        cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; ct, cv = cm.get("commission_type", "fixed"), float(cm.get("commission_value", 0))
        if is_restaurant(c, s["type_id"]):  # restaurant orders: own commission (type+value) when the owner set one; snapshotted on the order below as comm_type/comm_value
            ct, cv = restaurant_commission(c) or ("fixed", 0.0)  # owner decision: unset = no commission for restaurants (not the general commission)
        comm = _H["commission_for"](c, 0, ct, cv); now = int(time.time()); code = "%06d" % secrets.randbelow(10 ** 6)  # قرار 6:02: بلا أجرة افتراضية — الثابتة تُحتسب من الآن والنسبية عند اقتراح الأجرة
        vt = str(d.get("vehicle_type") or "motorcycle").strip()
        if not c.execute("SELECT 1 FROM vehicle_types WHERE key=? AND is_active=1", (vt,)).fetchone(): return err(400, "نوع المركبة غير صالح أو غير مفعّل")
        pk = ("محل " + s["name_ar"] + (" — " + s["address"] if s["address"] else ""))[:300]
        det = "\n".join("%d× %s%s" % (x["qty"], x["name"], (" (" + "، ".join(o["name"] for o in x.get("options", [])) + ")") if x.get("options") else "") for x in lines) + ("\nملاحظة: " + note if note else "")
        try:
            cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,commission,created_at,updated_at,search_started_at,delivery_code,request_key,dropoff_lat,dropoff_lng,fare_status,origin_type,comm_type,comm_value,vehicle_type) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,'none',?,?,?,?)",
                            (u["id"], s["region_id"], pk, dr[:300], "", 0, round(comm, 2), now, now, now, code, rk, dla, dln, ORDER, ct, cv, vt))
        except sqlite3.IntegrityError:  # م6: سباق مفتاح الطلب المكرر (طلبان متزامنان) ← نُرجع الأول
            c.rollback(); dup = c.execute("SELECT id,status,delivery_code FROM delivery_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
            if dup: return ok({"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
            raise
        oid = cur.lastrowid
        c.execute("UPDATE delivery_orders SET details=? WHERE id=?", ("طلب من محل %s — رقم الطلب %d\n%s" % (s["name_ar"], oid, det[:900]), oid))
        c.execute("INSERT INTO shop_delivery_links(order_id,shop_id,kind,items_json,items_total,note,created_at) VALUES(?,?,?,?,?,?,?)", (oid, sid, ORDER, json.dumps(lines, ensure_ascii=False), total, note or None, now))
        c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,?,?,?)", (oid, u["id"], None, "searching", now))
        audit("shop.order", str(oid), {"shop": sid, "total": total}); c.commit(); _H["push"](oid)
        _best_effort_push("owner_push", s["owner_id"])
        return ok({"id": oid, "status": "searching", "delivery_code": code, "items_total": total}, 201)

    # ---- م79: تأكيد التسليم يدويًا من المحل (لو المندوب لم يضغطها) — صاحب الطلب فقط، بعد الاستلام فقط؛ لا يتطلب المفتاح العام كي لا يعلق أوردر شغّال
    if md:
        if method != "POST": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        sid, oid = int(md[1]), int(md[2])
        s, e = shops.need_shop_owner(c, u, sid)
        if e: return err(*e)
        o = c.execute("SELECT o.status FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id WHERE l.order_id=? AND l.shop_id=? AND l.kind=?", (oid, sid, PICKUP)).fetchone()
        if not o: return err(404, "غير موجود")
        now = int(time.time())
        if not c.execute("UPDATE delivery_orders SET status='completed',updated_at=? WHERE id=? AND status IN ('picked_up','heading_customer')", (now, oid)).rowcount: return err(409, "لا يمكن تأكيد التسليم في الحالة الحالية")
        c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,?,?,?)", (oid, u["id"], o["status"], "completed", now))
        audit("shop.delivery_confirm", str(oid), {"shop": sid}); c.commit()
        return ok({"id": oid, "status": "completed"})

    # ---- قاومة العميل على أجرة طلب المحل (قرار المالك 14:14): مرآة منطق cart.py بـ kind='delivery' على نفس جدول fare_counters
    if mfc:
        oid, what = int(mfc[1]), mfc[2]
        if (method, what) not in (("POST", "fare/counter"), ("GET", "counter")): return False
        if not u: return err(401, "سجّل الدخول أولًا")
        now = int(time.time()); c.commit(); _expire_counters(c, now); c.commit()
        o = c.execute("SELECT o.* FROM delivery_orders o JOIN shop_delivery_links l ON l.order_id=o.id AND l.kind=? WHERE o.id=?", (ORDER, oid)).fetchone()
        if not o: return err(404, "غير موجود")
        if u["id"] not in (o["customer_id"], o["courier_id"]): return err(404, "غير موجود")  # إخفاء الوجود عن الغرباء مثل cart
        if what == "counter":  # عرض القاومة المفتوحة للطرفين (العميل في شاشة الطلب والمندوب في شاشته)
            ctr = c.execute("SELECT amount,expires_at FROM fare_counters WHERE kind='delivery' AND order_id=? AND status='pending'", (oid,)).fetchone()
            return ok({"counter": {"amount": ctr["amount"], "expires_at": ctr["expires_at"]} if ctr else None,
                       "fare_status": o["fare_status"], "fee": o["fee"] if o["fare_status"] in ("proposed", "approved") else None})
        if u["id"] != o["customer_id"]: return err(403, "القاومة للعميل صاحب الطلب فقط")
        d = h.body(); c.execute("BEGIN IMMEDIATE")
        try: amt = round(float(d.get("amount")), 2)
        except (TypeError, ValueError): c.rollback(); return err(400, "مبلغ غير صالح")
        if not 0 < amt <= 100000: c.rollback(); return err(400, "مبلغ غير صالح")  # يرفض NaN/inf/صفر/سالب
        if o["status"] != "assigned" or o["fare_status"] != "proposed": c.rollback(); return err(409, "القاومة متاحة فقط على أجرة مقترحة بانتظار ردّك")
        exp = now + counter_minutes(c) * 60
        try:
            c.execute("INSERT INTO fare_counters(kind,order_id,customer_id,courier_id,amount,created_at,expires_at) VALUES('delivery',?,?,?,?,?,?)", (oid, u["id"], o["courier_id"], amt, now, exp))
        except sqlite3.IntegrityError: c.rollback(); return err(409, "لديك قاومة مفتوحة على هذا الطلب بالفعل")
        audit("shop.fare_counter", str(oid), {"amount": amt, "courier_id": o["courier_id"]})
        _note(c, o["courier_id"], "shop.fare_counter", "العميل قاوم على أجرة التوصيل", "راجع المبلغ واقبل أو اعتذر", "courier", oid); c.commit()
        _best_effort_push("courier_push", o["courier_id"], oid)
        return ok({"ok": True, "counter": {"amount": amt, "expires_at": exp}}, 201)

    if mcr:
        if method != "POST": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        oid, act = int(mcr[1]), mcr[2]; now = int(time.time()); c.commit(); _expire_counters(c, now); c.commit(); c.execute("BEGIN IMMEDIATE")
        o = c.execute("SELECT o.* FROM delivery_orders o JOIN shop_delivery_links l ON l.order_id=o.id AND l.kind=? WHERE o.id=?", (ORDER, oid)).fetchone()
        if not o or o["courier_id"] != u["id"]: c.rollback(); return err(404, "غير موجود")
        ctr = c.execute("SELECT * FROM fare_counters WHERE kind='delivery' AND order_id=? AND courier_id=? AND status='pending'", (oid, u["id"])).fetchone()
        if not ctr:
            c.rollback()
            if o["fare_status"] == "approved": return err(409, "العميل وافق على الأجرة الأصلية (%s ج)، فالقاومة اتقفلت؛ حدّث الصفحة" % (("%.2f" % float(o["fee"] or 0)).rstrip("0").rstrip(".")))  # بلاغ QA: الرسالة القديمة «لا توجد قاومة مفتوحة» ما كانتش بتقول السبب
            return err(404, "لا توجد قاومة مفتوحة")
        if o["status"] != "assigned": c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
        if act == "accept":
            comm = _H["commission_for"](c, ctr["amount"], o["comm_type"], o["comm_value"])
            if not c.execute("UPDATE delivery_orders SET fee=?,commission=?,fare_status='approved',updated_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status='proposed'", (ctr["amount"], comm, now, oid, u["id"])).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
            c.execute("UPDATE fare_counters SET status='accepted' WHERE id=?", (ctr["id"],))
            audit("shop.fare_counter_accept", str(oid), {"fee": ctr["amount"]})
            _note(c, o["customer_id"], "shop.fare_counter_accepted", "المندوب قبل قاومتك على الأجرة", None, "orders", oid); c.commit()
            _best_effort_push("customer_push", o["customer_id"])
            return ok({"fare_status": "approved", "fee": ctr["amount"]})
        # اعتذار المندوب = نفس منطق رفض العميل للأجرة في server.py: يعود الطلب بحثًا ويُستبعد هذا المندوب من العروض
        cid = o["courier_id"]
        if not c.execute("UPDATE delivery_orders SET status='searching',courier_id=NULL,fare_status='none',updated_at=?,search_started_at=? WHERE id=? AND status='assigned' AND fare_status='proposed'", (now, now, oid)).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
        c.execute("UPDATE fare_counters SET status='declined' WHERE id=?", (ctr["id"],))
        c.execute("UPDATE order_offers SET status='rejected',responded_at=? WHERE order_id=? AND courier_id=?", (now, oid, cid))
        c.execute("DELETE FROM order_offers WHERE order_id=? AND courier_id!=? AND status IN('lost','offered','expired')", (oid, cid))
        c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,'assigned','searching',?)", (oid, u["id"], now))
        audit("shop.fare_counter_decline", str(oid), {"amount": ctr["amount"], "courier_id": cid})
        _note(c, o["customer_id"], "shop.fare_counter_declined", "المندوب اعتذر عن القاومة", "نجهز لك مندوبًا آخر", "orders", oid); c.commit()
        _H["push"](oid); _best_effort_push("customer_push", o["customer_id"])
        return ok({"status": "searching"})

    # ---- مالك المحل (محله المعتمد فقط)
    sid, what = int(mo[1]), mo[2]
    if (method, what, bool(mo[4])) not in (("POST", "delivery-request", False), ("GET", "delivery-requests", False), ("GET", "orders", False), ("POST", "orders", True)): return False
    if not u: return err(401, "سجّل الدخول أولًا")
    s, e = shops.need_shop_owner(c, u, sid)
    if e: return err(*e)
    on, _, comm = settings(c)
    if what == "delivery-requests":
        now = int(time.time()); lm = late_minutes(c); rows = []
        for r in c.execute(
                "SELECT o.id,o.status,o.dropoff_text,o.pd_cust_phone,o.pd_price,o.pd_note,o.created_at,o.updated_at,CASE WHEN o.status IN " + pd.ACTIVE + " THEN cu.name END courier_name,"
                "CASE WHEN o.status IN " + pd.ACTIVE + " THEN cu.phone END courier_phone," + pd.EVSQL +
                " FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id LEFT JOIN users cu ON cu.id=o.courier_id WHERE l.shop_id=? AND l.kind=? ORDER BY o.id DESC LIMIT 20", (sid, PICKUP)):
            r = pd.timing(dict(r), now, lm, s["owner_id"])
            if r.get("delivered_by") == "pharmacy": r["delivered_by"] = "shop"
            rows.append(r)
        return ok({"enabled": on and bool(s["delivery_enabled"]), "late_minutes": lm, "items": rows})  # الزر يظهر فقط لو المفتاح العام وعلم المحل مفعّلان معًا
    if what == "orders" and not mo[4]:
        rows = []  # م84: اسم/رقم المندوب يظهران للمحل فور القبول (قبل موافقة العميل على الأجرة)
        for r in c.execute(
                "SELECT o.id,o.status,o.fare_status,o.created_at,l.shop_status,l.shop_accepted_at,l.shop_ready_at,l.items_json,l.items_total,l.note,CASE WHEN o.status IN " + pd.ACTIVE + " THEN cu.name END courier_name,"
                "CASE WHEN o.status IN " + pd.ACTIVE + " THEN cu.phone END courier_phone "
                "FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id LEFT JOIN users cu ON cu.id=o.courier_id WHERE l.shop_id=? AND l.kind=? ORDER BY o.id DESC LIMIT 50", (sid, ORDER)):
            rows.append({"id": r["id"], "status": r["status"], "created_at": r["created_at"], "items": json.loads(r["items_json"] or "[]"), "items_total": r["items_total"], "note": r["note"] or "",
                         "courier_name": r["courier_name"], "courier_phone": r["courier_phone"], "can_reject": r["status"] in ("searching", "assigned", "heading_pickup"),
                         "shop_status": r["shop_status"], "shop_accepted_at": r["shop_accepted_at"], "shop_ready_at": r["shop_ready_at"], "can_progress": r["status"] in PRE_PICKUP})
        return ok({"enabled": on, "items": rows})
    if what == "orders" and mo[4] in ("accept", "ready"):  # م85: دورة المحل — «قبلت الطلب» ثم «جاهز للاستلام»؛ تُكتب في shop_delivery_links فقط (delivery_orders لا تُمس)
        oid = int(mo[3]); acc = mo[4] == "accept"; now = int(time.time())
        l = c.execute("SELECT l.shop_status,o.status,o.customer_id FROM shop_delivery_links l JOIN delivery_orders o ON o.id=l.order_id WHERE l.order_id=? AND l.shop_id=? AND l.kind=?", (oid, sid, ORDER)).fetchone()
        if not l: return err(404, "الطلب غير موجود")
        if l["status"] not in PRE_PICKUP: return err(409, "لا يمكن تغيير حالة الطلب بعد استلام المندوب له أو إغلاقه")
        if acc and l["shop_status"] != "new": return err(409, "تم قبول هذا الطلب بالفعل")
        if not acc and l["shop_status"] == "new": return err(409, "اقبل الطلب أولًا")
        if not acc and l["shop_status"] == "ready": return err(409, "الطلب مُعلَّم جاهزًا بالفعل")
        new, frm_ = ("accepted", "new") if acc else ("ready", "accepted")
        if not c.execute("UPDATE shop_delivery_links SET shop_status=?,%s=? WHERE order_id=? AND shop_id=? AND kind=? AND shop_status=? AND EXISTS(SELECT 1 FROM delivery_orders WHERE id=? AND status IN %s)" % ("shop_accepted_at" if acc else "shop_ready_at", PRE_PICKUP_SQL), (new, now, oid, sid, ORDER, frm_, oid)).rowcount: return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
        audit("shop.order_" + new, str(oid), {"shop": sid}); c.commit()
        _best_effort_push("customer_push", l["customer_id"])
        return ok({"id": oid, "shop_status": new})
    if what == "orders":  # رفض المحل لطلب عميل قبل أن يستلمه المندوب
        oid = int(mo[3])
        l = c.execute("SELECT 1 FROM shop_delivery_links WHERE order_id=? AND shop_id=? AND kind=?", (oid, sid, ORDER)).fetchone()
        if not l: return err(404, "الطلب غير موجود")
        o = c.execute("SELECT status,customer_id,courier_id FROM delivery_orders WHERE id=?", (oid,)).fetchone(); now = int(time.time())
        if not c.execute("UPDATE delivery_orders SET status='cancelled',courier_id=NULL,updated_at=? WHERE id=? AND status IN ('searching','assigned','heading_pickup')", (now, oid)).rowcount: return err(409, "لا يمكن رفض الطلب في حالته الحالية")
        c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,?,?,?)", (oid, u["id"], o["status"], "cancelled", now))
        if o["courier_id"]:  # سباق: المحل رفض بعد ما مندوب قبل ← المندوب يتحرر فورًا وبلا عمولة ويوصله تنبيه
            c.execute("UPDATE order_offers SET status='lost',responded_at=? WHERE order_id=? AND status IN('offered','expired')", (now, oid))
            _note(c, o["courier_id"], "order.cancelled_by_shop", "طلب المحل اتلغى", "المحل رفض الطلب — مش محتاج توصله", "courier", oid)
        audit("shop.order_reject", str(oid), {"shop": sid, "released_courier": o["courier_id"]}); c.commit(); _H["push_stop"](oid)
        _best_effort_push("customer_push", o["customer_id"])
        if o["courier_id"]: _best_effort_push("courier_push", o["courier_id"], oid)
        return ok({"status": "cancelled"})
    # POST delivery-request: ضغطة واحدة — بلا أجرة ولا تفاصيل؛ عنوان العميل اختياري (نفس منطق الصيدلية)
    if not on: return err(403, "طلب المندوب من المحل غير مفعّل حاليًا")
    if not s["delivery_enabled"]: return err(403, "طلب المندوب غير مفعّل لهذا المحل — راجع الإدارة لتفعيله")  # الأدمن يقدر يقفل الزر لكل محل على حدة (الافتراضي مفتوح)
    d = h.body(); rid = s["region_id"]
    # إصلاح 11 ديسمبر 2026 (تنفيذ قرار المالك 8 ديسمبر: مفيش تحويل صامت لمنطقة تانية):
    # كان الطلب بيتحوّل بصمت لمنطقة افتراضية (الرياض) لو منطقة المحل مقفولة.
    if not rid or not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (rid,)).fetchone():
        return err(409, "خدمة المندوب مش متاحة في منطقة المحل دلوقتي — المحل نفسه شغال، والتوصيل بيتفعّل لما تفتح المنطقة")
    _hk = (h.headers.get("Idempotency-Key") or "").strip()
    if _hk and len(_hk) < 8: return err(400, "Idempotency-Key لازم 8 حروف على الأقل")
    rk = str(d.get("request_key") or _hk or "").strip()[:64] or None
    if rk:
        dup = c.execute("SELECT id,status FROM delivery_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
        if dup: return ok({"id": dup["id"], "status": dup["status"], "duplicate": True})
    if c.execute(_H["count_sql"], (u["id"],)).fetchone()[0] >= pd.MAX_OPEN: return err(429, "لديك طلبات مندوب مفتوحة كثيرة، انتظر أو ألغِ بعضها أولًا")
    dr = str(d.get("dropoff_text", "")).strip()[:300]; now = int(time.time())
    cph = str(d.get("customer_phone", "") or "").strip(); cn = None  # م79: تفاصيل اختيارية مثل الصيدلية (رقم العميل/السعر/ملاحظة)
    if cph:
        cn = pd.norm_phone(cph)
        if not cn: return err(400, "رقم العميل غير صالح")
    pr = d.get("price"); pnote = str(d.get("note", "") or "").strip()[:500]
    if pr is not None and str(pr).strip() != "":
        try: pr = round(float(str(pr).translate(pd._AR)), 2)
        except (TypeError, ValueError): return err(400, "السعر غير صالح")
        if not (0 <= pr <= 1000000): return err(400, "السعر غير صالح")  # يرفض NaN/inf/سالب
    else: pr = None
    vt = str(d.get("vehicle_type") or "motorcycle").strip()
    if not c.execute("SELECT 1 FROM vehicle_types WHERE key=? AND is_active=1", (vt,)).fetchone(): return err(400, "نوع المركبة غير صالح أو غير مفعّل")
    pk = ("محل " + s["name_ar"] + (" — " + s["address"] if s["address"] else ""))[:300]
    cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,commission,created_at,updated_at,search_started_at,delivery_code,request_key,fare_status,origin_type,comm_type,comm_value,vehicle_type) VALUES(?,?,?,?,?,0,?,?,?,?,?,?,'approved',?,'fixed',?,?)",
                    (u["id"], rid, pk, dr, "طلب استلام من محل", comm, now, now, now, "%06d" % secrets.randbelow(10 ** 6), rk, PICKUP, comm, vt))
    oid = cur.lastrowid
    if cn or pr is not None or pnote: c.execute("UPDATE delivery_orders SET pd_cust_phone=?,pd_cust_norm=?,pd_price=?,pd_note=? WHERE id=?", (cn, cn, pr, pnote or None, oid))
    c.execute("INSERT INTO shop_delivery_links(order_id,shop_id,kind,created_at) VALUES(?,?,?,?)", (oid, sid, PICKUP, now))
    c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,?,?,?)", (oid, u["id"], None, "searching", now))
    audit("shop.delivery_request", str(oid), {"shop": sid}); c.commit(); _H["push"](oid)
    return ok({"id": oid, "status": "searching"}, 201)
