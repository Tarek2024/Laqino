# لاقينو: منتجات الصيدلية داخل السلة متعددة المحلات (cart.py). وحدة إضافية بنمط cart_rx.py:
# لا تلمس rx.py (توزيع الروشتات/بوابة التوصيل) ولا product_orders.py (طلب الصيدلية المباشر) ولا delivery_orders ولا كود الأجرة أو المحفظة.
# الفلاج: cart.enabled + settings.products_enabled (نفس مفتاح قسم المنتجات). بيتطبق وقت الإضافة بس
# (POST /api/cart/pharmacy-items بـqty>0 = 404): الشيل (qty=0) والقايمة والقبول/التجهيز/الاعتذار
# واستلام المندوب شغالين مهما كان الفلاج، وعرض السلّة بيوري السطور الموجودة، والـcheckout بيرفض
# بـ409 واضح بدل ما يتجاهلها ويمسح (مراجعة 8 ديسمبر 2026).
# السعر دايمًا من السيرفر (product_offers.price) والعميل يبعت provider_id + offer_id + qty فقط.
# التخزين: سطر السلة في cart_items.kind='pharmacy_product' (القيمة موجودة في CHECK من الأصل، وفيها فهرس فريد بيمنع التكرار) —
#   source_id=provider_id، item_id=offer_id، وoptions_json بيحمل لقطة {"price","title","title_en"} وقت الإضافة،
#   عشان نقدر نرفض تغيّر السعر عند الدفع (409) من غير ما نضيف عمود جديد لجدول قائم.
# المحطات في جدول جديد cart_product_stops بنفس شكل cart_rx_stops بلا prescription_id: المنتج مش روشتة،
#   وcart_rx_stops.prescription_id NOT NULL REFERENCES prescriptions(id) فمينفعش يتحمّل منتج، وتغييره كان هيحتاج إعادة بناء الجدول.
# محطة واحدة لكل صيدلية (منتجاتها كلها في نفس المحطة)، والمحطة بتتحسب ضمن cart_max_stops زي أي محل.
# المسارات:
#   عميل:   POST /api/cart/pharmacy-items {provider_id, offer_id, qty}   (qty=0 يشيل السطر)
#   صيدلية: GET /api/cart/pharmacy/stops | POST /api/cart/pharmacy/stops/<stop_id>/(accept|ready|reject)
#   مندوب:  POST /api/cart/courier/<order_id>/product-stops/<stop_id>/picked   (في cart.py)
import re, json
import products

MAX_PRODUCTS_PER_PHARMACY = 20  # أقصى عدد عروض من صيدلية واحدة في السلة (زي MAX_LINES لأصناف المحل)
SCHEMA = """
CREATE TABLE IF NOT EXISTS cart_product_stops(id INTEGER PRIMARY KEY, cart_order_id INTEGER NOT NULL REFERENCES cart_orders(id), seq INTEGER NOT NULL,
 provider_id INTEGER NOT NULL REFERENCES providers(user_id), items_json TEXT NOT NULL, items_total REAL NOT NULL, note TEXT,
 stop_status TEXT NOT NULL DEFAULT 'new' CHECK(stop_status IN('new','accepted','ready','picked','rejected')), reject_reason TEXT,
 accepted_at INTEGER, ready_at INTEGER, picked_at INTEGER, created_at INTEGER NOT NULL, UNIQUE(cart_order_id,seq));
CREATE INDEX IF NOT EXISTS ix_cart_product_stops_provider ON cart_product_stops(provider_id,stop_status);
"""


def install(c):
    """الجدول فقط (إضافة، آمنة للتكرار). لا يمس أي جدول قائم."""
    c.executescript(SCHEMA); c.commit()


def enabled(c):
    """منتجات الصيدلية في السلة: السلة شغالة والمنتجات مفعّلة. مطفي = المسارات مش موجودة."""
    import cart
    return cart.enabled(c) and products.enabled(c)


def _snap(row):
    """لقطة السعر/الاسم المحفوظة مع سطر السلة وقت الإضافة."""
    try: d = json.loads(row["options_json"] or "{}")
    except (TypeError, ValueError): d = {}
    return d if isinstance(d, dict) else {}


def rows(c, cart_id):
    """سطور منتجات الصيدليات في السلة (سطر لكل عرض، والكمية داخل السطر)."""
    return c.execute("SELECT * FROM cart_items WHERE cart_id=? AND kind='pharmacy_product' ORDER BY id", (cart_id,)).fetchall() if cart_id else []


def count_stops(c, cart_id):
    """عدد محطات الصيدليات في السلة (صيدلية واحدة = محطة واحدة مهما كان عدد منتجاتها)."""
    return c.execute("SELECT COUNT(DISTINCT source_id) FROM cart_items WHERE cart_id=? AND kind='pharmacy_product'", (cart_id,)).fetchone()[0] if cart_id else 0


def has_provider(c, cart_id, provider_id):
    return bool(c.execute("SELECT 1 FROM cart_items WHERE cart_id=? AND kind='pharmacy_product' AND source_id=?", (cart_id, provider_id)).fetchone())


def line_count(c, cart_id, provider_id):
    return c.execute("SELECT COUNT(*) FROM cart_items WHERE cart_id=? AND kind='pharmacy_product' AND source_id=?", (cart_id, provider_id)).fetchone()[0]


def read_offer(c, provider_id, offer_id):
    """يقرأ العرض من السيرفر بنفس شروط ظهوره للعميل في products.py: منشور + متوفر + حديث التأكيد + تصنيف ظاهر.
    يرجع (dict, None) أو (None, (code, msg)). مفيش سعر من العميل في أي مكان."""
    pv = c.execute("SELECT user_id,name_ar,name_en,address,region_id,status FROM providers WHERE user_id=?", (provider_id,)).fetchone()
    if not pv or pv["status"] != "approved": return None, (404, "الصيدلية غير موجودة")
    o = c.execute("SELECT id,provider_id,title,title_en,price,available,confirmed_at,category_id,status FROM product_offers WHERE id=? AND provider_id=?", (offer_id, provider_id)).fetchone()
    if not o or o["status"] != "approved": return None, (404, "المنتج غير موجود في هذه الصيدلية")
    if not o["available"] or o["confirmed_at"] <= products._fresh_cut(c) or not products.market.is_visible_category(c, o["category_id"]):
        return None, (409, "المنتج «%s» غير متاح حاليًا" % o["title"])
    price = round(float(o["price"]), 2)
    if not 0 < price <= products.MAX_PRICE: return None, (409, "سعر المنتج غير صالح")
    return {"offer_id": int(o["id"]), "provider_id": int(provider_id), "title": o["title"], "title_en": o["title_en"], "price": price,
            "region_id": pv["region_id"], "pharmacy": pv["name_ar"], "pharmacy_en": pv["name_en"], "address": pv["address"]}, None


def snapshot(line):
    """JSON لعمود options_json: لقطة السعر والاسم (بدون أي بيانات من العميل)."""
    return json.dumps({"price": line["price"], "title": line["title"], "title_en": line["title_en"]}, ensure_ascii=False)


def cart_view(c, cart):
    """مجموعات الصيدليات في GET /api/cart: الأسعار الحالية من السيرفر + هل تغيّر السعر/بقى غير متاح بعد الإضافة."""
    groups, grand = {}, 0.0
    for row in rows(c, cart["id"] if cart else None): groups.setdefault(row["source_id"], []).append(row)
    out = []
    for pid, lines in groups.items():
        pv = c.execute("SELECT name_ar,name_en,status FROM providers WHERE user_id=?", (pid,)).fetchone()
        glines, subtotal, changed = [], 0.0, False
        for row in lines:
            snap = _snap(row); o, e = read_offer(c, pid, row["item_id"])
            if not o:
                changed = changed or e[0] == 409
                glines.append({"offer_id": row["item_id"], "title": snap.get("title"), "title_en": snap.get("title_en"), "qty": row["qty"], "price": snap.get("price"), "line_total": None, "unavailable": True, "problem": e[1]})
                continue
            line_total = round(o["price"] * row["qty"], 2); subtotal += line_total
            if abs(o["price"] - float(snap.get("price") or 0)) > 0.001: changed = True
            glines.append({"offer_id": row["item_id"], "title": o["title"], "title_en": o["title_en"], "qty": row["qty"], "price": o["price"], "line_total": line_total, "unavailable": False})
        orderable = bool(pv and pv["status"] == "approved") and bool(glines) and not any(l["unavailable"] for l in glines)
        out.append({"provider_id": pid, "pharmacy_name": (pv["name_ar"] if pv else None), "pharmacy_name_en": (pv["name_en"] if pv else None),
                    "orderable": orderable, "price_changed": changed, "lines": glines, "subtotal": round(subtotal, 2)})
        grand += subtotal
    return out, round(grand, 2)


def checkout_stops(c, uid, cart):
    """داخل معاملة checkout: يبني محطة لكل صيدلية من السيرفر ويرفض لو السعر اتغيّر أو العرض بقى غير متاح.
    يرجع (قائمة, None) أو (None, (code, msg))."""
    groups = {}
    for row in rows(c, cart["id"] if cart else None): groups.setdefault(row["source_id"], []).append(row)
    stops = []
    for pid, lines in groups.items():
        if pid == uid: return None, (403, "لا يمكنك الطلب من صيدليتك")
        items, total, pv = [], 0.0, None
        for row in lines:
            o, e = read_offer(c, pid, row["item_id"])
            if not o: return None, (409, "منتج صيدلية في السلة لم يعد متاحًا: " + e[1])
            if abs(o["price"] - float(_snap(row).get("price") or 0)) > 0.001:
                return None, (409, "سعر «%s» من صيدلية «%s» اتغيّر، راجع السلة وأضفه تاني" % (o["title"], o["pharmacy"]))
            items.append({"offer_id": o["offer_id"], "name": o["title"], "name_en": o["title_en"], "price": o["price"], "qty": row["qty"], "line_total": round(o["price"] * row["qty"], 2)})
            total += o["price"] * row["qty"]; pv = o
        stops.append({"provider_id": pid, "pharmacy": pv["pharmacy"], "pharmacy_en": pv["pharmacy_en"], "address": pv["address"], "region_id": pv["region_id"],
                      "lines": items, "total": round(total, 2)})
    return stops, None


def handle(h, c, u, method, path, err, ok, audit, now):
    """مسارات الصيدلية على محطات منتجاتها في السلة. يرجع None لو المسار مش بتاعها."""
    import cart
    if not (path == "/api/cart/pharmacy/stops" or path.startswith("/api/cart/pharmacy/stops/")): return None
    # مراجعة 8 ديسمبر 2026: فلاج المنتجات بيتطبق وقت الإضافة بس (POST /api/cart/pharmacy-items).
    # القايمة والقبول/التجهيز/الاعتذار على محطة موجودة شغالين مهما كان الفلاج — وإلا
    # محطة على طلب مفتوح تبقى مستحيلة وتعلّق الطلب للأبد.
    pv = c.execute("SELECT * FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()
    if not pv: return err(403, "حساب الصيدلية غير معتمد")
    if path == "/api/cart/pharmacy/stops":
        if method != "GET": return False
        # مراجعة 8 ديسمبر 2026 (ثقب محاسبي): محطة منتجات استلمها المندوب (picked) تفضل ظاهرة
        # على الطلب الملغي زي محطة الروشتة والمحل — السجل مايتمسحش.
        rows_ = c.execute("SELECT s.*,o.status order_status FROM cart_product_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.provider_id=? AND (o.status!='cancelled' OR s.stop_status='picked') ORDER BY s.id DESC LIMIT 50", (u["id"],)).fetchall()
        return ok([{"stop_id": r["id"], "order_id": r["cart_order_id"], "status": r["stop_status"], "order_status": r["order_status"], "items": json.loads(r["items_json"]),
                    "items_total": r["items_total"], "created_at": r["created_at"],
                    "multi": c.execute("SELECT (SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_rx_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=?)",
                                       (r["cart_order_id"], r["cart_order_id"], r["cart_order_id"])).fetchone()[0] > 1} for r in rows_])
    m = re.fullmatch(r"/api/cart/pharmacy/stops/(\d+)/(accept|ready|reject)", path)
    if not m or method != "POST": return False
    stid, act = int(m[1]), m[2]
    row = c.execute("SELECT s.*,o.customer_id,o.status order_status FROM cart_product_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.id=? AND s.provider_id=?", (stid, u["id"])).fetchone()
    if not row: return err(404, "غير موجود")
    if row["order_status"] not in ("searching", "assigned", "collecting"): return err(409, "الطلب لم يعد جاريًا")
    oid = row["cart_order_id"]; c.commit(); c.execute("BEGIN IMMEDIATE")
    try:
        if act == "reject":
            reason = str(h.body().get("reason", "")).strip()[:200] or "الصيدلية اعتذرت"
            if not cart._reject_stop(c, oid, stid, u["id"], reason, ("new", "accepted", "ready"), "cart_product_stops"): c.rollback(); return err(409, "لا يمكن الاعتذار في الحالة الحالية (ربما استلمه المندوب)")
        elif act == "accept":
            if not c.execute("UPDATE cart_product_stops SET stop_status='accepted',accepted_at=? WHERE id=? AND stop_status='new'", (now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن القبول في الحالة الحالية")
            cart._ev(c, oid, u["id"], "stop_accepted", {"stop_id": stid, "stop_type": "pharmacy_product"}); cart._note(c, row["customer_id"], "cart.stop_accepted", "صيدلية قبلت طلبك", None, "orders", oid)
        else:
            if not c.execute("UPDATE cart_product_stops SET stop_status='ready',ready_at=?,accepted_at=COALESCE(accepted_at,?) WHERE id=? AND stop_status IN ('new','accepted')", (now, now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن التعليم جاهز في الحالة الحالية")
            cart._ev(c, oid, u["id"], "stop_ready", {"stop_id": stid, "stop_type": "pharmacy_product"}); cart._note(c, row["customer_id"], "cart.stop_ready", "منتجات من صيدلية جاهزة للاستلام", None, "orders", oid)
        audit("cart.product_stop_" + act, str(stid), {"order": oid}); c.commit()
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    return ok({"stop_status": c.execute("SELECT stop_status FROM cart_product_stops WHERE id=?", (stid,)).fetchone()[0]})
