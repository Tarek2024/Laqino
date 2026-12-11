# لاقينو: السلة متعددة المحلات (مندوب واحد لعدة محطات). وحدة مستقلة بنمط shop_delivery.py: لا تستورد server.py ولا تلمس delivery_orders ولا كود الأجرة أو المحفظة الموجود.
# عالم منفصل بجداوله (cart_*) وحالاته ودورته وكود تسليمه. التفعيل مربوط بمحلات shops_enabled: السلة شغالة طول ما المحلات شغالة (قرار المالك 5 ديسمبر 2026). settings.cart_enabled يفضل في اللوحة لكنه مش بيقفل المسارات.
# الاستخدام الوحيد لما هو موجود: commission_for (قراءة الإعداد نفسه) والكتابة في wallet_entries بنفس الشكل بـ ref_type='cart_order' عند التسليم بالكود.
# المسارات:
#   عميل:   GET /api/cart | POST /api/cart/items | POST /api/cart/pharmacy-items | POST /api/cart/clear | POST /api/cart/checkout | GET /api/cart/orders | GET /api/cart/orders/<id>
#           (pharmacy-items = منتج صيدلية بعرض offer_id في نفس السلة — وحدة cart_products.py)
#           POST /api/cart/orders/<id>/fare/(approve|reject) | POST /api/cart/orders/<id>/cancel | POST /api/cart/orders/<id>/rate
#   محل:    GET /api/cart/shop/<shop_id>/stops | POST /api/cart/shop/<shop_id>/stops/<stop_id>/(accept|ready|reject)
#   مندوب:  GET /api/cart/courier/available | GET /api/cart/courier/mine | POST /api/cart/courier/<id>/(accept|fare|release|advance|handover)
#           POST /api/cart/courier/<id>/stops/<stop_id>/picked | POST /api/cart/courier/<id>/product-stops/<stop_id>/picked
#   إدارة:  GET|POST /api/admin/cart | POST /api/admin/cart/orders/<id>/reverse-commission
#           GET /api/admin/cart-orders (كل طلبات السلة بتفاصيلها) | GET /api/admin/cart-couriers (اختيار مندوب للتعيين اليدوي)
#           POST /api/admin/cart/orders/<id>/(cancel|assign|complete|shop-delivery) — أكشنات إدارية (أدمن فقط، مسجّلة في التدقيق)
import math
import re, json, time, secrets, sqlite3, threading, sys
import shops, cart_rx, cart_products, region_scope

MAX_LINES, MAX_QTY, MAX_OPEN, MAX_PER_HOUR = 20, 50, 5, 10
STALE_SEARCH = 6 * 3600  # طلب «searching» بلا مندوب أقدم من كده ما بيتحسبش على سقف الطلبات المفتوحة (بند ١٦)
OPEN_ST = ("searching", "assigned", "collecting", "heading_customer", "arrived")
RELEASE_COOLDOWN = 120  # ثانية: نفس المندوب ما يقبلش نفس الطلب تاني بعد ما يتخلى عنه فورًا (حلقة accept/release كانت بتغرق العميل بإشعارات)
_H = {}
SCHEMA = """
CREATE TABLE IF NOT EXISTS carts(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL UNIQUE REFERENCES users(id), region_id INTEGER, updated_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS cart_items(id INTEGER PRIMARY KEY, cart_id INTEGER NOT NULL REFERENCES carts(id) ON DELETE CASCADE, kind TEXT NOT NULL DEFAULT 'shop' CHECK(kind IN('shop','pharmacy_product')),
 source_id INTEGER NOT NULL, item_id INTEGER NOT NULL, qty INTEGER NOT NULL CHECK(qty>0), option_key TEXT NOT NULL DEFAULT '', options_json TEXT NOT NULL DEFAULT '[]', created_at INTEGER NOT NULL,
 UNIQUE(cart_id,kind,source_id,item_id,option_key));
CREATE TABLE IF NOT EXISTS cart_orders(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id), region_id INTEGER NOT NULL, dropoff_text TEXT NOT NULL, dropoff_lat REAL, dropoff_lng REAL, note TEXT,
 items_total REAL NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'searching' CHECK(status IN('searching','assigned','collecting','heading_customer','arrived','completed','cancelled')),
 courier_id INTEGER REFERENCES users(id), fee REAL NOT NULL DEFAULT 0, fare_status TEXT NOT NULL DEFAULT 'none' CHECK(fare_status IN('none','draft','proposed','approved')),
 commission REAL NOT NULL DEFAULT 0, comm_type TEXT, comm_value REAL, delivery_code TEXT NOT NULL, request_key TEXT, search_started_at INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS ux_cart_orders_key ON cart_orders(customer_id,request_key) WHERE request_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_cart_orders_search ON cart_orders(status,region_id);
CREATE TABLE IF NOT EXISTS cart_stops(id INTEGER PRIMARY KEY, cart_order_id INTEGER NOT NULL REFERENCES cart_orders(id), seq INTEGER NOT NULL, kind TEXT NOT NULL DEFAULT 'shop', shop_id INTEGER NOT NULL REFERENCES shops(id),
 items_json TEXT NOT NULL, items_total REAL NOT NULL, note TEXT, stop_status TEXT NOT NULL DEFAULT 'new' CHECK(stop_status IN('new','accepted','ready','picked','rejected')),
 reject_reason TEXT, accepted_at INTEGER, ready_at INTEGER, picked_at INTEGER, created_at INTEGER NOT NULL, UNIQUE(cart_order_id,seq));
CREATE INDEX IF NOT EXISTS ix_cart_stops_shop ON cart_stops(shop_id,stop_status);
-- تنبيه (8 ديسمبر 2026): reject_reason بقى بيتسجّل فيه كمان نص إلغاء الطلب لما الطلب يتلغي
-- (مش رفض محل بس)، ومينفعش يبقى مصدر تقارير الاعتذار/الرفض: التقارير بتقرا cart_events.
CREATE TABLE IF NOT EXISTS cart_offers(cart_order_id INTEGER NOT NULL, courier_id INTEGER NOT NULL, status TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(cart_order_id,courier_id));
-- تقييم العميل للمندوب على طلب السلة (نفس تقييم الطلب العادي). جدول منفصل لأن أرقام الطلبات مشتركة بين الجدولين.
CREATE TABLE IF NOT EXISTS cart_ratings(cart_order_id INTEGER NOT NULL REFERENCES cart_orders(id), customer_id INTEGER NOT NULL REFERENCES users(id), courier_id INTEGER, stars INTEGER NOT NULL CHECK(stars BETWEEN 1 AND 5), comment TEXT, created_at INTEGER NOT NULL, PRIMARY KEY(cart_order_id,customer_id));
CREATE TABLE IF NOT EXISTS cart_events(id INTEGER PRIMARY KEY, cart_order_id INTEGER NOT NULL, actor_id INTEGER, event TEXT NOT NULL, detail TEXT, at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_cart_events ON cart_events(cart_order_id,id);
-- قاومة العميل على الأجرة (قرار المالك 14:14): جدول مشترك بين السلة (kind='cart') وطلبات المحلات (kind='delivery').
-- حجز متزامن واحد لكل طلب: الفهرس الجزئي الفريد يمنع قاومتين pending لنفس الطلب.
CREATE TABLE IF NOT EXISTS fare_counters(id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN('cart','delivery')), order_id INTEGER NOT NULL,
 customer_id INTEGER NOT NULL REFERENCES users(id), courier_id INTEGER NOT NULL REFERENCES users(id), amount REAL NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','accepted','declined','expired')), created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS ux_fare_counters_pending ON fare_counters(kind,order_id) WHERE status='pending';
CREATE INDEX IF NOT EXISTS ix_fare_counters_courier ON fare_counters(courier_id,status);
"""


def bind(db, audit, commission_for, region_fee, push_to_users, has_push, throttled, note_fail, cover, cover_rev, is_online, wallet_free=None):
    """يُستدعى من server.init: كل ما تحتاجه الوحدة من server.py يصلها هنا (لا import). wallet_free غير مستخدم: قبول القاومة بلا حاجز رصيد."""
    _H.update(db=db, audit=audit, commission_for=commission_for, region_fee=region_fee, push_to_users=push_to_users, has_push=has_push, throttled=throttled, note_fail=note_fail, cover=cover, cover_rev=cover_rev, is_online=is_online, wallet_free=wallet_free)


def install(c):
    c.executescript(SCHEMA); c.commit()
    # ترقية قاعدة قديمة: CREATE TABLE IF NOT EXISTS ما بيضيفش أعمدة لجدول موجود، فلازم ALTER صريح (idempotent: بيتنفذ مرة واحدة).
    # comm_type/comm_value = لقطة إعداد العمولة وقت إنشاء الطلب (لازمة لحساب العمولة على الأجرة المقترحة/القاومة).
    have = {r[1] for r in c.execute("PRAGMA table_info(cart_orders)")}
    for col, ddl in (("comm_type", "TEXT"), ("comm_value", "REAL")):
        if col not in have: c.execute("ALTER TABLE cart_orders ADD COLUMN %s %s" % (col, ddl))
    c.commit(); cart_rx.install(c); cart_products.install(c)


def _g(c, k, d=None):
    r = c.execute("SELECT value FROM settings WHERE key=?", (k,)).fetchone()
    return r[0] if r else d


def _int_setting(c, k, d, lo, hi):
    try: return max(lo, min(hi, int(float(_g(c, k, d)))))
    except (TypeError, ValueError, OverflowError): return d


def enabled(c):  # قرار المالك (5 ديسمبر 2026): السلة شغالة طول ما المحلات شغالة.
    # settings.cart_enabled يفضل موجود ويتقرأ ويتكتب من اللوحة زي ما هو، لكنه مش بيقفل الخدمة.
    return shops.enabled(c)
def max_stops(c): return _int_setting(c, "cart_max_stops", 3, 1, 20)
def reply_minutes(c): return _int_setting(c, "cart_stop_reply_minutes", 30, 1, 1440)
def counter_minutes(c): return _int_setting(c, "cart_counter_minutes", 10, 1, 60)  # قرار المالك: مهلة القاومة 10 دقائق


def _items_with_arabic(c, sid, items):
    """بيكمّل name_ar لسطور السلة القديمة اللي اتخزنت قبل 10 ديسمبر 2026.

    الطلبات الجديدة بقى فيها name_ar وقت الإضافة. القديمة مفيهاش، فبنجيبه من صنف المحل
    بالمعرّف. قراءة فقط: مفيش أي كتابة على items_json، والسعر والكمية ما بيتلمسوش.
    """
    need = [i for i in items if isinstance(i, dict) and not i.get("name_ar") and i.get("id")]
    if not need:
        return items
    ids = sorted({int(i["id"]) for i in need})
    found = {
        r["id"]: r["name_ar"]
        for r in c.execute(
            "SELECT id,name_ar FROM shop_items WHERE shop_id=? AND id IN (%s)" % ",".join("?" * len(ids)),
            (sid, *ids),
        )
    }
    for i in need:
        nm = found.get(int(i["id"]))
        if nm:
            i["name_ar"] = nm
    return items



def _expire_counters(c, now):
    """مهلة القاومة: pending ينتهي بعد counter_minutes (افتراضي 10). Lazy مثل expire_inquiries — لا مجدول."""
    c.execute("UPDATE fare_counters SET status='expired' WHERE kind='cart' AND status='pending' AND expires_at<=?", (now,))


def _int(v):
    if isinstance(v, bool): return None
    try:
        f = float(v)
        return int(f) if f == int(f) else None
    except (TypeError, ValueError, OverflowError): return None


def _ev(c, oid, actor, event, detail=None):
    c.execute("INSERT INTO cart_events(cart_order_id,actor_id,event,detail,at) VALUES(?,?,?,?,?)", (oid, actor, event, json.dumps(detail, ensure_ascii=False) if detail is not None else None, int(time.time())))


def _note(c, uid, kind, title, body=None, link=None, oid=None):
    """إشعار داخل التطبيق (best effort: لا يفشل العملية الأصلية)."""
    if not uid: return
    try: c.execute("INSERT OR IGNORE INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)", (uid, kind, title, body, link, "cart_order", oid, int(time.time())))
    except sqlite3.Error: pass


def _cancel_courier_notes(c, oid, title, courier_id, watching):
    """إشعار إلغاء لكل مندوب له علاقة بالطلب: المسند لو موجود + المناديب اللي الطلب كان معروض عليهم.
    قبل كده الإشعار كان بيتنده بـcourier_id بس؛ ولما يكون NULL (طلب اتلغى وهو مش مسند)
    مفيش حد بياخده والطلب يفضل في قايمة المناديب. بيرجّع قايمة المستلمين للـpush."""
    ids = [x for x in dict.fromkeys([courier_id] + list(watching)) if x]
    for cid in ids: _note(c, cid, "cart.cancelled", title, None, "courier", oid)
    return ids


def _cancel_owner_notes(c, oid, title):
    """إشعار أصحاب المحطات الحية (محل/صيدلية) إن العميل لغى الطلب — نفس مستقبلي cart.stop_new عند الإنشاء.
    قبل كده إلغاء العميل كان بيبلّغ المندوب بس، فالمحل يفضل مستني طلب العميل لغاه.
    المحطة المرفوضة صاحبها مش محتاج يعرف. بيرجّع قايمة المستلمين للـpush."""
    body = "طلب رقم %d" % oid; owners = []
    for r in c.execute("SELECT DISTINCT sh.owner_id FROM cart_stops s JOIN shops sh ON sh.id=s.shop_id WHERE s.cart_order_id=? AND s.stop_status!='rejected'", (oid,)):
        if r[0] and r[0] not in owners: _note(c, r[0], "cart.cancelled", title, body, "shoporders", oid); owners.append(r[0])
    for r in c.execute("SELECT DISTINCT provider_id FROM cart_rx_stops WHERE cart_order_id=? AND stop_status!='rejected' UNION SELECT DISTINCT provider_id FROM cart_product_stops WHERE cart_order_id=? AND stop_status!='rejected'", (oid, oid)):
        if r[0] and r[0] not in owners: _note(c, r[0], "cart.cancelled", title, body, "pharmacy", oid); owners.append(r[0])
    return owners


def _close_stops_on_cancel(c, oid, reason="الطلب اتلغى"):
    """عيب مؤكد بالدليل (7 ديسمبر 2026): الإلغاء كان بيغيّر حالة الطلب بس، فمحطة
    الطلب تفضل stop_status='new' — قايمة المحل تعرضها «New» مع زرار «Accept stop»
    لطلب ملغي. الإلغاء بيقفل المحطات الحية في الجداول الثلاثة (حالة متسقة في
    القاعدة)، وreject_reason بيقول إن السبب إلغاء مش اعتذار محل.
    لازم يتنده بعد _cancel_owner_notes: دي بتختار المحطات بـstop_status!='rejected'."""
    for table in ("cart_stops", "cart_rx_stops", "cart_product_stops"):
        c.execute("UPDATE " + table + " SET stop_status='rejected',reject_reason=? WHERE cart_order_id=? AND stop_status IN ('new','accepted','ready')", (reason[:200], oid))


def _push(uids, kind, target, ttl=3600, oid=None):
    """إيقاظ خارجي best effort في خيط منفصل (يفتح اتصاله بنفسه)؛ لا يحمل بيانات."""
    uids = [x for x in uids if x]
    if not uids: return
    def run():
        try:
            time.sleep(0.25); cc = _H["db"]()
            try:
                live = [x for x in uids if _H["has_push"](cc, x)]
                if live: _H["push_to_users"](cc, live, ttl, kind=kind, target=target, oid=oid, oid_kind="cart")
            finally: cc.close()
        except Exception as e: print("cart push failed:", e, file=sys.stderr)
    try: threading.Thread(target=run, daemon=True).start()
    except Exception: pass


_PUSH_LOCK = threading.Lock(); _PUSH_LOOPS = {}


def _push_stop(oid):
    """إيقاف حلقة تنبيه طلب السلة (اتقبل/اتقفل): نفس فكرة push_stop_order في التوصيل."""
    with _PUSH_LOCK:
        st = _PUSH_LOOPS.get(oid)
        if st: st["stop"] = True; st["evt"].set()


def _push_new(oid):
    """إيقاظ مناديب المنطقة على طلب سلة + حلقة تكرار كل push_repeat_secs لحد القبول/الإقفال/انتهاء نافذة البحث.
    نفس حلقة push_new_order في server.py بنفس المفاتيح (push_repeat_secs, search_timeout) ونفس شرط التوقف."""
    def run():
        try:
            time.sleep(0.25); cc = _H["db"]()  # بعد الـcommit: ما نتنافسش مع معالج الطلب نفسه
            try:
                targets = _courier_targets(cc, oid)
                if not targets: return
                try: gap = float(_g(cc, "push_repeat_secs", 25) or 0)
                except (TypeError, ValueError): gap = 25.0
                win = int(_g(cc, "search_timeout", 300) or 300)
                live = [x for x in targets if _H["has_push"](cc, x)]
                if live: _H["push_to_users"](cc, live, win, kind="order", target="/", oid=oid, oid_kind="cart")
            finally: cc.close()
            if gap <= 0: return
            gap = max(gap, 20)
            with _PUSH_LOCK:
                st = _PUSH_LOOPS.get(oid)
                if st: st["gen"] += 1; st["evt"].set(); st["evt"] = threading.Event(); st["stop"] = False
                else: st = _PUSH_LOOPS[oid] = {"gen": 0, "evt": threading.Event(), "stop": False}
                gen, evt = st["gen"], st["evt"]
            for _ in range(120):
                evt.wait(gap)
                with _PUSH_LOCK:
                    if _PUSH_LOOPS.get(oid) is not st or st["gen"] != gen or st["stop"]: return
                cc = _H["db"]()
                try:
                    o = cc.execute("SELECT status,search_started_at,created_at FROM cart_orders WHERE id=?", (oid,)).fetchone()
                    if not o or o["status"] != "searching": return
                    if (o["search_started_at"] or o["created_at"]) + win - int(time.time()) <= 0: return
                    tg = [x for x in _courier_targets(cc, oid) if _H["has_push"](cc, x)]
                    if tg: _H["push_to_users"](cc, tg, win, kind="order", target="/", oid=oid, oid_kind="cart")
                finally: cc.close()
        except Exception as e: print("cart push loop failed:", e, file=sys.stderr)
    try: threading.Thread(target=run, daemon=True).start()
    except Exception: pass


def _courier_targets(c, oid):
    """مناديب المنطقة المعتمدون والمتاحون ورصيدهم يغطي عمولة الطلب (زي push_targets في الطلب العادي)."""
    o = c.execute("SELECT customer_id,region_id,commission FROM cart_orders WHERE id=? AND status='searching'", (oid,)).fetchone()
    if not o: return []
    q = ("SELECT cr.user_id FROM couriers cr JOIN users u ON u.id=cr.user_id AND u.role='courier' WHERE cr.status='approved' AND cr.is_available=1 AND cr.user_id!=? AND (cr.region_id IN " + _H["cover_rev"] + " OR cr.region_id IN " + _H["cover"] + ")"
         " AND NOT EXISTS(SELECT 1 FROM cart_offers f WHERE f.cart_order_id=? AND f.courier_id=cr.user_id AND f.status='rejected')")
    wf = _H.get("wallet_free")
    return [r[0] for r in c.execute(q, (o["customer_id"], o["region_id"], o["region_id"], oid)) if not wf or wf(c, r[0])[1] >= o["commission"]]


# ---------- بناء سطور محل من (صنف + كمية + اختيارات): نفس قواعد shop_delivery لكن بدون كتابة ----------
def _price_lines(c, sid, raw, strict):
    """raw: [{item_id, qty, option_ids}]. strict=True: أي مشكلة ترجع (None, رسالة). strict=False: السطر غير الصالح يُعلَّم unavailable بدل الخطأ."""
    ids = sorted({x["item_id"] for x in raw})
    rows = {r["id"]: r for r in c.execute("SELECT id,name_ar,name_en,price,is_available FROM shop_items WHERE shop_id=? AND status='active' AND id IN (%s)" % ",".join("?" * len(ids)), (sid, *ids))} if ids else {}
    lines, total = [], 0.0
    for x in raw:
        it = rows.get(x["item_id"])
        problem = None
        if not it: problem = "صنف غير موجود في هذا المحل"
        elif not it["is_available"]: problem = "الصنف «%s» غير متاح حاليًا" % (it["name_en"] or it["name_ar"])
        selected = []
        if not problem and x["option_ids"]:
            selected = c.execute("SELECT id,group_name,group_kind,option_name,price_delta FROM shop_item_options WHERE shop_id=? AND item_id=? AND is_active=1 AND id IN (%s)" % ",".join("?" * len(x["option_ids"])), (sid, x["item_id"], *x["option_ids"])).fetchall()
            if len(selected) != len(x["option_ids"]): problem = "اختيار غير صالح لهذا الصنف"
        if not problem:
            groups = {}
            for o in selected:
                if o["group_kind"] == "variant":
                    groups[o["group_name"]] = groups.get(o["group_name"], 0) + 1
                    if groups[o["group_name"]] > 1: problem = "اختر قيمة واحدة فقط من كل مجموعة أحجام"
            for r in c.execute("SELECT group_name FROM shop_item_options WHERE shop_id=? AND item_id=? AND is_active=1 AND group_kind='variant' AND is_required=1 GROUP BY group_name", (sid, x["item_id"])):
                if not groups.get(r["group_name"]): problem = "اختر الحجم أو النوع المطلوب للصنف «%s»" % (it["name_en"] or it["name_ar"])
        if problem:
            if strict: return None, problem
            lines.append({"id": x["item_id"], "name": (it["name_en"] or it["name_ar"]) if it else None, "name_en": (it["name_en"] if it else None), "name_ar": (it["name_ar"] if it else None), "qty": x["qty"], "option_ids": x["option_ids"], "unavailable": True, "problem": problem}); continue
        unit = round(float(it["price"]) + sum(float(o["price_delta"]) for o in selected), 2)
        if not 0 < unit <= 1000000:
            if strict: return None, "سعر الصنف بعد الاختيارات غير صالح"
            lines.append({"id": x["item_id"], "name": (it["name_en"] or it["name_ar"]), "name_en": it["name_en"], "name_ar": it["name_ar"], "qty": x["qty"], "unavailable": True, "problem": "سعر غير صالح"}); continue
        line = {"id": x["item_id"], "name": (it["name_en"] or it["name_ar"]), "name_en": it["name_en"], "name_ar": it["name_ar"], "price": unit, "qty": x["qty"]}  # name_ar خام (10 ديسمبر 2026): المحل/المندوب/الصيدلية لازم يشوفوا الاسم العربي مهما كانت لغة العميل. name نفسه ما اتغيرش عشان شاشة العميل تفضل زي ما هي
        if selected: line["base_price"] = it["price"]; line["options"] = [{"id": o["id"], "group_name": o["group_name"], "kind": o["group_kind"], "name": o["option_name"], "price_delta": o["price_delta"]} for o in selected]
        lines.append(line); total += unit * x["qty"]
    return (lines, round(total, 2)) if strict else (lines, round(total, 2))


def _cart_rows(c, uid):
    cart = c.execute("SELECT * FROM carts WHERE customer_id=?", (uid,)).fetchone()
    if not cart: return None, {}
    by = {}
    for r in c.execute("SELECT * FROM cart_items WHERE cart_id=? AND kind='shop' ORDER BY id", (cart["id"],)):
        by.setdefault(r["source_id"], []).append({"item_id": r["item_id"], "qty": r["qty"], "option_ids": json.loads(r["options_json"])})
    return cart, by


def _route_km(stops, drop_lat, drop_lng):
    """طول رحلة السلة بالكيلومتر: محطات الطلب بترتيبها ثم عنوان التسليم، خط مستقيم بنفس haversine المستخدم في ترتيب المحلات. أي محطة بلا إحداثيات = None (ما نخترعش رقم)."""
    pts = [(s.get("shop_lat"), s.get("shop_lng")) for s in stops if s.get("stop_status") != "rejected"] + [(drop_lat, drop_lng)]
    if not pts or any(a is None or b is None for a, b in pts): return None
    return round(sum(shops.haversine_km(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]) for i in range(len(pts) - 1)), 1)



def _order_view(c, o, for_role, uid=None):
    stops = [dict(s) for s in c.execute("SELECT s.id,s.seq,s.shop_id,s.items_json,s.items_total,s.note,s.stop_status,s.reject_reason,s.accepted_at,s.ready_at,s.picked_at,sh.name_ar shop_name,sh.name_en shop_name_en,sh.address shop_address,sh.phone shop_phone,sh.lat shop_lat,sh.lng shop_lng FROM cart_stops s JOIN shops sh ON sh.id=s.shop_id WHERE s.cart_order_id=? ORDER BY s.seq", (o["id"],))]
    for s in stops: s["items"] = _items_with_arabic(c, s["shop_id"], json.loads(s.pop("items_json"))); s["stop_type"] = "shop"
    for s in c.execute("SELECT s.id,s.seq,s.provider_id,s.prescription_id,s.parent_prescription_id,s.items_json,s.items_total,s.note,s.stop_status,s.reject_reason,s.accepted_at,s.ready_at,s.picked_at,p.name_ar shop_name,p.name_en shop_name_en,p.address shop_address,pu.phone shop_phone,p.lat shop_lat,p.lng shop_lng FROM cart_rx_stops s JOIN providers p ON p.user_id=s.provider_id LEFT JOIN users pu ON pu.id=s.provider_id WHERE s.cart_order_id=? ORDER BY s.seq", (o["id"],)):
        s = dict(s); s["items"] = json.loads(s.pop("items_json")); s["stop_type"] = "pharmacy"; s["pharmacy_name"] = s["shop_name"]; s["pharmacy_name_en"] = s["shop_name_en"]; stops.append(s)
    # محطة منتجات صيدلية (cart_products.py): نفس حقول محطة الصيدلية بلا prescription_id، ونوعها pharmacy_product عشان التطبيق يوجّه استلامها للمسار الصح
    for s in c.execute("SELECT s.id,s.seq,s.provider_id,s.items_json,s.items_total,s.note,s.stop_status,s.reject_reason,s.accepted_at,s.ready_at,s.picked_at,p.name_ar shop_name,p.name_en shop_name_en,p.address shop_address,pu.phone shop_phone,p.lat shop_lat,p.lng shop_lng FROM cart_product_stops s JOIN providers p ON p.user_id=s.provider_id LEFT JOIN users pu ON pu.id=s.provider_id WHERE s.cart_order_id=? ORDER BY s.seq", (o["id"],)):
        s = dict(s); s["items"] = json.loads(s.pop("items_json")); s["stop_type"] = "pharmacy_product"; s["pharmacy_name"] = s["shop_name"]; s["pharmacy_name_en"] = s["shop_name_en"]; s["prescription_id"] = None; stops.append(s)
    stops.sort(key=lambda s: s["seq"])
    dist = _route_km(stops, o["dropoff_lat"], o["dropoff_lng"])  # مسافة الرحلة (خط مستقيم): محطة ← محطة ← عنوان التسليم
    for s in stops: s.pop("shop_lat", None); s.pop("shop_lng", None)  # الإحداثيات للفحص الداخلي فقط، ما تتسرّبش في الرد
    # رقم المحل/الصيدلية للمندوب بس (قرار المالك 7 ديسمبر 2026: المندوب بيرن على المحل ويجهّز الطلب) — مش للعميل.
    if for_role not in ("courier", "admin"):
        for s in stops: s.pop("shop_phone", None)
    out = {"id": o["id"], "status": o["status"], "fare_status": o["fare_status"], "fee": o["fee"] if o["fare_status"] in ("proposed", "approved") else None, "reference_fee": o["fee"] if o["fare_status"] in ("none", "draft") else None,
           "items_total": o["items_total"], "created_at": o["created_at"], "updated_at": o["updated_at"], "stops": stops, "dropoff_text": o["dropoff_text"] if for_role != "public" else None, "distance_km": dist}
    if for_role in ("courier", "public"): out["commission"] = o["commission"]  # عمولة المندوب على الطلب — نفس الرقم اللي بيحسبه حاجز الرصيد عند القبول
    if for_role == "customer":
        out["delivery_code"] = o["delivery_code"]; out["note"] = o["note"]
        out["courier_id"] = o["courier_id"]
        out["rated"] = bool(c.execute("SELECT 1 FROM cart_ratings WHERE cart_order_id=?", (o["id"],)).fetchone())  # نفس rated في الطلب العادي
        if out["fee"] is not None: out["grand_total"] = round(float(o["items_total"] or 0) + float(out["fee"] or 0), 2)
        out["events"] = [dict(e) for e in c.execute("SELECT event,detail,at FROM cart_events WHERE cart_order_id=? ORDER BY id", (o["id"],))]
        if o["courier_id"]:
            cu = c.execute("SELECT name,phone FROM users WHERE id=?", (o["courier_id"],)).fetchone()
            out["courier"] = {"name": cu["name"], "phone": cu["phone"]} if cu else None
            out["courier_name"] = cu["name"] if cu else None  # إضافة آمنة: العميل يشوف اسم المندوب مباشرة من غير ما يفتح courier
    ctr = c.execute("SELECT amount,expires_at FROM fare_counters WHERE kind='cart' AND order_id=? AND status='pending'", (o["id"],)).fetchone()
    if ctr: out["counter"] = {"amount": ctr["amount"], "expires_at": ctr["expires_at"]}  # قاومة مفتوحة — الطرفان يشوفانها
    return out


# ---------- الإدارة: قراءة وأكشنات طلبات السلة (قرار المالك 7 ديسمبر 2026) ----------
# دورة الحالات المعتمدة: searching -> assigned -> collecting -> heading_customer -> arrived -> completed، وcancelled من أي حالة غير منتهية.
# من الحالات دي: التعيين اليدوي من searching فقط، الإغلاق «تم التسليم يدوي» من collecting/heading_customer/arrived (مندوب موجود)،
# و«توصيل من المحل» من searching بدون مندوب. مفيش أي تعديل على حساب الأجرة/العمولة/الرصيد — نفس الدوال المستخدمة في المسار العادي.
CART_ADMIN_OPEN = ("searching", "assigned", "collecting", "heading_customer", "arrived")
CART_ADMIN_COMPLETE_FROM = ("collecting", "heading_customer", "arrived")


def _admin_view(c, o):
    """تفاصيل طلب السلة للوحة الإدارة: بيانات العميل والمندوب والمحطات + الأجرة والعمولة + الأكشنات المسموحة في الحالة الحالية."""
    v = _order_view(c, o, "admin")
    cu = c.execute("SELECT name,phone FROM users WHERE id=?", (o["customer_id"],)).fetchone()
    co = c.execute("SELECT name,phone FROM users WHERE id=?", (o["courier_id"],)).fetchone() if o["courier_id"] else None
    rg = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (o["region_id"],)).fetchone()
    for st in v["stops"]: st["name"] = st.get("shop_name") or st.get("pharmacy_name")
    st = o["status"]
    v.update({"customer": {"id": o["customer_id"], "name": cu["name"] if cu else None, "phone": cu["phone"] if cu else None},
              "courier": ({"id": o["courier_id"], "name": co["name"], "phone": co["phone"]} if co else None),
              "region_id": o["region_id"], "region_name": rg[0] if rg else None, "region_name_en": rg[1] if rg else None,
              "dropoff_text": o["dropoff_text"], "note": o["note"], "commission": o["commission"],
              "waiting_minutes": (max(0, int((time.time() - (o["search_started_at"] or o["created_at"])) // 60)) if st in ("searching", "assigned") else None),
              "open": st in CART_ADMIN_OPEN,
              "can": {"cancel": st in CART_ADMIN_OPEN, "assign": st == "searching", "complete": st in CART_ADMIN_COMPLETE_FROM,
                      "shop_delivery": st == "searching" and not o["courier_id"]}})
    return v


def _release_stale_assignments(c):
    """طلب سلة مسند لمندوب ما اقترحش أجرة يتعلّق على اسمه للأبد (ملاحظة المراجعة 7 ديسمبر 2026).
    مهلة تحرير بنفس مفتاح التوصيل stuck_release_secs (افتراضي 600 ثانية = 10 دقائق): يرجع searching ويتعرض على الكل،
    والمندوب اللي سابه ما يتعرضش عليه تاني (زي مسار التخلّي). الأجرة المقترحة بانتظار العميل ما تتحررش — المندوب عمل اللي عليه."""
    now = int(time.time()); released = []
    try: rel = max(60, int(float(_g(c, "stuck_release_secs", 600) or 600)))
    except (TypeError, ValueError): rel = 600
    for r in c.execute("SELECT * FROM cart_orders WHERE status='assigned' AND courier_id IS NOT NULL AND fare_status IN ('none','draft') AND updated_at<=?", (now - rel,)).fetchall():
        ref = _H["region_fee"](c, r["region_id"])
        if not c.execute("UPDATE cart_orders SET status='searching',courier_id=NULL,fare_status='none',fee=?,updated_at=?,search_started_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status IN ('none','draft')",
                         (ref["fee"] if ref else r["fee"], now, now, r["id"], r["courier_id"])).rowcount: continue
        c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?,'rejected',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='rejected',at=excluded.at", (r["id"], r["courier_id"], now))
        _ev(c, r["id"], None, "assignment_timeout", {"courier_id": r["courier_id"], "seconds": rel}); _H["audit"](c, None, "cart.assignment_timeout", str(r["id"]), {"courier_id": r["courier_id"]})  # إجراء نظام بلا فاعل (audit المحلي في handle بياخد مستخدم)
        _note(c, r["customer_id"], "cart.fare_released", "المندوب ما اقترحش أجرة — نجهز لك مندوبًا آخر", None, "orders", r["id"])
        released.append(r["id"])
    return released


def _sweep(c):
    """مهلة رد المحل: المحطة new بعد cart_stop_reply_minutes ترفض تلقائيًا (ما لم تُستلم).
    قرار المالك (6 ديسمبر 2026): المهلة تقف أول ما مندوب يقبل الطلب أو يقترح أجرة — الطلب اللي عليه مندوب ما يتلغيش بالمهلة."""
    cut = int(time.time()) - reply_minutes(c) * 60
    hold = " AND o.courier_id IS NULL AND o.fare_status NOT IN ('proposed','approved')"  # عليه مندوب (قبل/اقترح أجرة) = المهلة واقفة
    for s in c.execute("SELECT s.id,s.cart_order_id FROM cart_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.stop_status='new' AND s.created_at<=? AND o.status IN ('searching','assigned','collecting')" + hold, (cut,)).fetchall():
        _reject_stop(c, s["cart_order_id"], s["id"], None, "انتهت مهلة رد المحل", ("new",))
    for s in c.execute("SELECT s.id,s.cart_order_id FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.stop_status='new' AND s.created_at<=? AND o.status IN ('searching','assigned','collecting')" + hold, (cut,)).fetchall():
        _reject_stop(c, s["cart_order_id"], s["id"], None, "انتهت مهلة رد الصيدلية", ("new",), "cart_rx_stops")
    for s in c.execute("SELECT s.id,s.cart_order_id FROM cart_product_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.stop_status='new' AND s.created_at<=? AND o.status IN ('searching','assigned','collecting')" + hold, (cut,)).fetchall():
        _reject_stop(c, s["cart_order_id"], s["id"], None, "انتهت مهلة رد الصيدلية", ("new",), "cart_product_stops")


def _live_stops(c, oid):
    a = c.execute("SELECT COUNT(*),COALESCE(SUM(items_total),0) FROM cart_stops WHERE cart_order_id=? AND stop_status!='rejected'", (oid,)).fetchone()
    b = c.execute("SELECT COUNT(*),COALESCE(SUM(items_total),0) FROM cart_rx_stops WHERE cart_order_id=? AND stop_status!='rejected'", (oid,)).fetchone()
    p = c.execute("SELECT COUNT(*),COALESCE(SUM(items_total),0) FROM cart_product_stops WHERE cart_order_id=? AND stop_status!='rejected'", (oid,)).fetchone()
    return a[0] + b[0] + p[0], a[1] + b[1] + p[1]


def _picked_any(c, oid):
    return bool(c.execute("SELECT 1 FROM cart_stops WHERE cart_order_id=? AND stop_status='picked' UNION ALL SELECT 1 FROM cart_rx_stops WHERE cart_order_id=? AND stop_status='picked' UNION ALL SELECT 1 FROM cart_product_stops WHERE cart_order_id=? AND stop_status='picked'", (oid, oid, oid)).fetchone())


def _reject_stop(c, oid, sid, actor, reason, from_states, table="cart_stops"):
    """يرفض محطة؛ الأجرة تفضل ثابتة (قرار المالك) والعميل يُنبَّه؛ لو ما بقيت محطة حية يُلغى الطلب. يرجع True لو اتغيرت."""
    now = int(time.time())
    assert table in ("cart_stops", "cart_rx_stops", "cart_product_stops")
    stop_type = {"cart_stops": "shop", "cart_rx_stops": "pharmacy", "cart_product_stops": "pharmacy_product"}[table]
    if not c.execute("UPDATE " + table + " SET stop_status='rejected',reject_reason=? WHERE id=? AND cart_order_id=? AND stop_status IN (%s)" % ",".join("?" * len(from_states)), (reason[:200], sid, oid, *from_states)).rowcount: return False
    live = _live_stops(c, oid)
    o = c.execute("SELECT customer_id,courier_id,status FROM cart_orders WHERE id=?", (oid,)).fetchone()
    _ev(c, oid, actor, "stop_rejected", {"stop_id": sid, "reason": reason[:200], "stop_type": stop_type})
    if live[0] == 0:
        watching = _courier_targets(c, oid) if o["status"] == "searching" else []  # قبل الإلغاء: الطلب كان لسه معروض عليهم
        c.execute("UPDATE cart_orders SET status='cancelled',items_total=0,updated_at=? WHERE id=?", (now, oid)); _ev(c, oid, actor, "cancelled", {"why": "all_stops_rejected"})
        _note(c, o["customer_id"], "cart.cancelled", "اتلغى طلبك لأن كل المحلات اعتذرت", None, "orders", oid)
        couriers = _cancel_courier_notes(c, oid, "اتلغت رحلة السلة", o["courier_id"], watching)
        _push([o["customer_id"]] + couriers, "cart_update", "/", oid=oid)
    else:
        c.execute("UPDATE cart_orders SET items_total=?,updated_at=? WHERE id=?", (round(live[1], 2), now, oid))
        _note(c, o["customer_id"], "cart.stop_rejected", "محل اعتذر عن جزء من طلبك", "الأجرة زي ما هي وباقي المحلات كمّلت", "orders", oid); _push([o["customer_id"]], "cart_update", "/", oid=oid)
    return True


def _auto_complete(c, o):
    """لو كل المحطات اترفضت/اتستلمت ... (محجوز لتوسعة لاحقة)."""
    return


def handle(h, c, u, method, path, q):
    if not (path == "/api/cart" or path.startswith("/api/cart/") or path == "/api/admin/cart" or path.startswith("/api/admin/cart/") or path.startswith("/api/admin/cart-")): return False  # cart-orders/cart-couriers
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    ok = lambda obj, code=200: (h.send(code, obj), True)[1]
    def region_err(code, msg, ec, **extra):  # خطأ بكود ثابت للعميل (نفس عقد h.send: الرسالة العربية + code)
        return (h.send(code, {**{"error": msg, "code": ec}, **extra}), True)[1]
    # نصوص الرسالة حسب نوع الكيان: مسار الروشتة بيعرض «الصيدلية» مش «المحل» (قرار 8 ديسمبر 2026).
    _LBL = {
        "المحل": ("منطقة المحل ده مقفولة دلوقتي — جرّب محل تاني في منطقتك",
                  "المحل ده في منطقة تانية غير منطقتك — تقدر تضيف من محلات منطقتك بس، أو تغيّر منطقتك من حسابك"),
        "الصيدلية": ("منطقة الصيدلية دي مقفولة دلوقتي — جرّب صيدلية تانية في منطقتك",
                     "الصيدلية دي في منطقة تانية غير منطقتك — تقدر تضيف من صيدليات منطقتك بس، أو تغيّر منطقتك من حسابك"),
    }
    def region_guard(shop_region, label="المحل"):
        """قرار المالك 8 ديسمبر 2026: مفيش إضافة للسلة بلا منطقة عميل، ولا من محل برّه نطاق منطقته.
        None لو الإضافة مسموحة، وإلا نتيجة err جاهزة (الرسالة عربية ومترجمة بالإنجليزي في domains/i18n).
        label = اسم الكيان في الرسالة: «المحل» للسلة/المنتجات و«الصيدلية» لمسار رد الروشتة."""
        _closed_msg, _other_msg = _LBL.get(label, _LBL["المحل"])
        rid = u["region_id"] if u else None
        try: rid = int(rid) if rid is not None else None
        except (TypeError, ValueError): rid = None
        if rid is None: return region_err(400, "مفيش منطقة محددة لحسابك — اختار منطقتك الأول وبعدها ضيف للسلة", "CART_NO_REGION")
        row = c.execute("SELECT is_active FROM regions WHERE id=?", (rid,)).fetchone()
        if not row or not row[0]: return region_err(400, "منطقتك مقفولة أو مش موجودة دلوقتي — اختار منطقتك من حسابك الأول", "CART_REGION_CLOSED")
        try: sr = int(shop_region)
        except (TypeError, ValueError): sr = None
        if sr is None or sr not in set(region_scope.scope(c, rid)):
            # المحل ابن لمنطقة العميل بس منطقته مقفولة دلوقتي؟ scope() بيستثني الفروع المقفولة،
            # فكان بيرجع «برّه نطاقك» ورسالة «المحل في منطقة تانية» — رسالة كاذبة (عيب المراجع 8 ديسمبر).
            if sr is not None:
                _desc = {int(x[0]) for x in c.execute(
                    "WITH RECURSIVE t(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN t ON g.parent_id=t.id) SELECT id FROM t", (rid,))}
                if sr in _desc:
                    _a = c.execute("SELECT is_active FROM regions WHERE id=?", (sr,)).fetchone()
                    if not _a or not _a[0]:
                        return region_err(403, _closed_msg, "CART_SHOP_REGION_CLOSED")
            _srn = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (sr,)).fetchone() if sr is not None else None
            return region_err(403, _other_msg,
                              "CART_SHOP_OUT_OF_REGION", shop_region_id=sr, shop_region_name=(_srn[1] if _srn else None), can_change_region=True)
        return None
    def old_cart_region(cart, has_items):
        """سلة فيها أصناف من منطقة برّه نطاق العميل (غيّر منطقته بعد ما ضاف): منفضّيهاش، بنرفض الإضافة بس."""
        if not cart or not cart["region_id"] or not has_items: return None
        if int(cart["region_id"]) in set(region_scope.scope(c, u["region_id"])): return None
        return region_err(409, "سلتك فيها أصناف من منطقة تانية (منطقتك اتغيرت) — مش هنفضّي السلة. امسح السلة (POST /api/cart/clear) وابدأ من منطقتك الجديدة، أو ارجع لمنطقتك القديمة",
                          "CART_OLD_REGION", can_clear=True, can_change_region=True)
    def _rel_ok(active, target):  # هل المنطقة target داخل شجرة المنطقة الحاكمة active (هي + الأب + الأبناء)؟
        return bool(c.execute("SELECT 1 FROM regions r WHERE r.id=? AND (r.id IN " + _H["cover"] + " OR r.id IN " + _H["cover_rev"] + ")", (target, active, active)).fetchone())
    def ooreg(target, active):  # عقد OUT_OF_REGION الموحد (التطبيق بيمسك الكود ده)
        tn = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (target,)).fetchone()
        an = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (active,)).fetchone()
        t_name, a_name = (tn[0] if tn else None), (an[0] if an else None)
        t_en, a_en = (tn[1] if tn else None), (an[1] if an else None)
        return (h.send(403, {"code": "OUT_OF_REGION", "error": "المحل ده في منطقة %s، وانت شغال على %s. حوّل منطقتك الأول" % (t_name or "—", a_name or "—"), "shop_region_id": int(target), "shop_region_name": t_name, "region_name_en": t_en, "active_region_id": int(active), "active_region_name": a_name, "active_region_name_en": a_en}), True)[1]
    audit = lambda act, tgt, det=None: _H["audit"](c, u["id"] if u else None, act, tgt, det)
    now = int(time.time())

    # ---- الإدارة
    if path == "/api/admin/cart":
        if method not in ("GET", "POST"): return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff") or (method == "POST" and u["role"] != "admin"): return err(403, "ليس لديك صلاحية")
        if method == "POST":
            d = h.body(); kv = []
            if "enabled" in d:
                if not isinstance(d["enabled"], bool): return err(400, "قيمة التفعيل غير صالحة")
                kv.append(("cart_enabled", "1" if d["enabled"] else "0"))
            for key, lo, hi in (("max_stops", 1, 20), ("stop_reply_minutes", 1, 1440)):
                if key in d:
                    v = _int(d[key])
                    if v is None or not lo <= v <= hi: return err(400, "قيمة %s غير صالحة" % key)
                    kv.append(("cart_" + key, str(v)))
            for k, x in kv: c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, x))
            audit("settings.cart", None, dict(kv)); c.commit()
        return ok({"enabled": str(_g(c, "cart_enabled", "0")) == "1", "max_stops": max_stops(c), "stop_reply_minutes": reply_minutes(c), "shops_enabled": shops.enabled(c)})
    # ---- الإدارة: عرض طلبات السلة وأكشناتها (قرار المالك 7 ديسمبر 2026) — قبل بوابة enabled عشان الطلبات القديمة تفضل ظاهرة
    if path == "/api/admin/cart-orders":
        if method != "GET": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff"): return err(403, "ليس لديك صلاحية")
        st = (q.get("status", [""])[0] or "").strip()
        if st in ("", "all"): rows = c.execute("SELECT * FROM cart_orders ORDER BY id DESC LIMIT 100").fetchall()
        elif st == "open":
            rows = c.execute("SELECT * FROM cart_orders WHERE status IN (%s) ORDER BY id DESC LIMIT 100" % ",".join("?" * len(CART_ADMIN_OPEN)), CART_ADMIN_OPEN).fetchall()
        else: rows = c.execute("SELECT * FROM cart_orders WHERE status=? ORDER BY id DESC LIMIT 100", (st,)).fetchall()
        return ok([_admin_view(c, o) for o in rows])
    if path == "/api/admin/cart-couriers":  # قائمة المناديب المعتمدين لاختيار مندوب في التعيين اليدوي
        if method != "GET": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] not in ("admin", "staff"): return err(403, "ليس لديك صلاحية")
        t = "%" + (q.get("q", [""])[0] or "").strip() + "%"
        oid = _int(q.get("order_id", [""])[0]); oreg = None
        if oid:
            ro = c.execute("SELECT region_id FROM cart_orders WHERE id=?", (oid,)).fetchone(); oreg = ro["region_id"] if ro else None
        rows = c.execute("SELECT cr.user_id id,u.name,u.phone,cr.region_id,r.name_ar region_name,cr.is_available FROM couriers cr JOIN users u ON u.id=cr.user_id LEFT JOIN regions r ON r.id=cr.region_id WHERE cr.status='approved' AND (u.name LIKE ? OR u.phone LIKE ?) ORDER BY cr.is_available DESC,u.name LIMIT 200", (t, t)).fetchall()
        wf = _H.get("wallet_free"); out = []
        for r in rows:  # مراجعة 7 ديسمبر: الإدارة تشوف منطقة المندوب ورصيده المتاح وهل بيغطي منطقة الطلب
            d = dict(r)
            try: d["available"] = round(float(wf(c, r["id"])[1]), 2) if wf else None
            except Exception: d["available"] = None
            d["covers_order"] = (bool(c.execute("SELECT 1 FROM regions rr WHERE rr.id=? AND (rr.id IN " + _H["cover"] + " OR rr.id IN " + _H["cover_rev"] + ")", (r["region_id"], oreg, oreg)).fetchone()) if (oreg and r["region_id"]) else None)
            out.append(d)
        return ok(out)
    m = re.fullmatch(r"/api/admin/cart/orders/(\d+)/(cancel|assign|complete|shop-delivery)", path)
    if m:
        if method != "POST": return False
        if not u: return err(401, "سجّل الدخول أولًا")
        if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
        oid, act, d = int(m[1]), m[2], (h.body() or {})
        why = re.sub(r"\s+", " ", str(d.get("reason") or "")).strip()[:500]
        o = c.execute("SELECT * FROM cart_orders WHERE id=?", (oid,)).fetchone()
        if not o: return err(404, "الطلب غير موجود")
        if act == "cancel":
            if len(why) < 3: return err(400, "اكتب سبب الإلغاء")
            if o["status"] not in CART_ADMIN_OPEN: return err(409, "لا يمكن إلغاء الطلب في الحالة الحالية (%s)" % o["status"])
            if not c.execute("UPDATE cart_orders SET status='cancelled',updated_at=? WHERE id=? AND status=?", (now, oid, o["status"])).rowcount: return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
            _ev(c, oid, u["id"], "cancelled", {"by": "admin", "reason": why[:200], "from": o["status"]})
            audit("cart.admin_cancel", str(oid), {"reason": why, "from": o["status"]})
            _note(c, o["customer_id"], "cart.cancelled", "اتلغى طلبك من الإدارة", why[:200], "orders", oid)
            if o["courier_id"]: _note(c, o["courier_id"], "cart.cancelled", "اتلغت رحلة السلة من الإدارة", why[:200], "courier", oid)
            # مراجعة 8 ديسمبر 2026: إلغاء الإدارة كان بيبلّغ العميل والمندوب بس، فبعد ما الإلغاء
            # بقى يقفل المحطات، المحطة تختفي من قايمة المحل من غير أي إشعار — أسوأ من إنها تفضل ظاهرة.
            # نفس شكل إلغاء العميل: إشعار لكل صاحب محطة حية قبل ما المحطات تتقفل.
            owners = _cancel_owner_notes(c, oid, "الإدارة لغت طلب السلة")
            _close_stops_on_cancel(c, oid, "الإدارة لغت الطلب")  # المحطات الحية تتقفل مع الإلغاء (عيب 7 ديسمبر)
            c.commit(); _push([o["customer_id"], o["courier_id"]], "cart_update", "/", oid=oid)
            if owners: _push(owners, "shop", "/shop.html#o")
            return ok({"status": "cancelled"})
        if act == "assign":
            cid, ph = _int(d.get("courier_id")), re.sub(r"\D", "", str(d.get("courier_phone") or ""))
            cr = None
            if cid: cr = c.execute("SELECT cr.user_id,cr.region_id,cr.is_available,u.name,u.phone FROM couriers cr JOIN users u ON u.id=cr.user_id WHERE cr.user_id=? AND cr.status='approved' AND u.role='courier'", (cid,)).fetchone()
            elif ph: cr = c.execute("SELECT cr.user_id,cr.region_id,cr.is_available,u.name,u.phone FROM couriers cr JOIN users u ON u.id=cr.user_id WHERE u.phone=? AND cr.status='approved' AND u.role='courier'", (ph,)).fetchone()
            if not cr: return err(404, "المندوب غير موجود أو غير معتمد")
            if o["status"] != "searching" or o["courier_id"]: return err(409, "التعيين اليدوي متاح للطلب اللي لسه بيتحث عن مندوب فقط")
            fare = None
            if d.get("fee") not in (None, ""):
                try: fare = round(float(d.get("fee")), 2)
                except (TypeError, ValueError): return err(400, "أجرة غير صالحة")
                if not math.isfinite(fare) or not 0 < fare <= 100000: return err(400, "أجرة غير صالحة")
            if fare is None:  # بدون أجرة: المندوب يقترحها زي المسار العادي؛ والعمولة تفضل لقطة الطلب
                ref = _H["region_fee"](c, o["region_id"]); base_fee, fs, comm = (ref["fee"] if ref else o["fee"]), "draft", o["commission"]
            else:  # بأجرة من الإدارة: تروح للعميل كأجرة مقترحة (يوافق أو يقاوم أو يرفض) — نفس قاعدة العمولة المستخدمة في مسار المندوب
                base_fee, fs, comm = fare, "proposed", _H["commission_for"](c, fare, o["comm_type"], o["comm_value"])
            # حاجز المنطقة وحاجز الرصيد (مراجعة 7 ديسمبر): الأدمن له حق التدخل، لكن مش فوق قواعد التشغيل — مندوب من برّه المنطقة أو رصيده ما يغطيش عمولة الطلب = 409 برسالة واضحة + تسجيل المحاولة
            if not c.execute("SELECT 1 FROM regions rr WHERE rr.id=? AND (rr.id IN " + _H["cover"] + " OR rr.id IN " + _H["cover_rev"] + ")", (cr["region_id"], o["region_id"], o["region_id"])).fetchone():
                audit("cart.admin_assign_denied", str(oid), {"courier_id": cr["user_id"], "why": "out_of_region", "courier_region": cr["region_id"], "order_region": o["region_id"]}); c.commit()
                return err(409, "المندوب «%s» مش بيغطي منطقة الطلب — اختار مندوب من نفس المنطقة أو منطقة مجاورة" % (cr["name"] or ""))
            wf = _H.get("wallet_free")
            if wf:
                bal, free = wf(c, cr["user_id"])
                if free < comm:
                    audit("cart.admin_assign_denied", str(oid), {"courier_id": cr["user_id"], "why": "insufficient_balance", "available": free, "commission": comm}); c.commit()
                    return err(409, "رصيد المندوب المتاح %s ج ما يغطيش عمولة الطلب %s ج — اشحن محفظته الأول أو اختار مندوب تاني" % (("%.2f" % float(free)).rstrip("0").rstrip("."), ("%.2f" % float(comm)).rstrip("0").rstrip(".")))
            if not c.execute("UPDATE cart_orders SET status='assigned',courier_id=?,fare_status=?,fee=?,commission=?,updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL", (cr["user_id"], fs, base_fee, comm, now, oid)).rowcount: return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
            c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?,'accepted',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='accepted',at=excluded.at", (oid, cr["user_id"], now))
            _ev(c, oid, u["id"], "admin_assigned", {"courier_id": cr["user_id"], "fee": base_fee, "fare_status": fs})
            audit("cart.admin_assign", str(oid), {"courier_id": cr["user_id"], "fee": base_fee, "fare_status": fs, "courier_region": cr["region_id"], "order_region": o["region_id"]})
            _note(c, o["customer_id"], "cart.accepted", "تم تعيين مندوب لطلبك", None, "orders", oid)
            _note(c, cr["user_id"], "cart.assigned", "تم تعيينك لطلب سلة", "طلب رقم %d" % oid, "courier", oid)
            c.commit(); _push([o["customer_id"], cr["user_id"]], "cart_update", "/", oid=oid)
            return ok({"status": "assigned", "courier_id": cr["user_id"], "fare_status": fs, "fee": base_fee})
        if act == "complete":  # «تم التسليم يدوي»: العميل استلم والكود ما اتسجلش — إغلاق إداري بعمولة التسليم المعتادة
            if len(why) < 3: return err(400, "اكتب سبب الإغلاق اليدوي")
            if o["status"] not in CART_ADMIN_COMPLETE_FROM: return err(409, "لا يمكن الإغلاق كـ«تم التسليم يدوي» في الحالة الحالية (%s)" % o["status"])
            if not o["courier_id"]: return err(409, "الطلب مالوش مندوب — استخدم «توصيل من المحل»")
            debt = 0.0
            if o["commission"] > 0:
                wf = _H.get("wallet_free")
                if wf:
                    bal, free = wf(c, o["courier_id"])
                    if free + o["commission"] < o["commission"]: debt = round(o["commission"] - (free + o["commission"]), 2)  # نفس حساب الدين في handover
            if not c.execute("UPDATE cart_orders SET status='completed',updated_at=? WHERE id=? AND status=?", (now, oid, o["status"])).rowcount: return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
            if o["commission"] > 0:
                c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (o["courier_id"], "commission", -o["commission"], "cart_order", oid, now))
                if debt > 0:
                    _f = lambda v: ("%.2f" % v).rstrip("0").rstrip(".")
                    _ev(c, oid, u["id"], "commission_debt", {"commission": o["commission"], "shortfall": debt})
                    audit("cart.commission_debt", str(oid), {"commission": o["commission"], "shortfall": debt})
                    _note(c, o["courier_id"], "cart.commission_debt", "عمولة الطلب مش مغطاة برصيدك", "تم خصم %s ج عمولة وناقص %s ج. اشحن المحفظة قبل طلبات جديدة." % (_f(o["commission"]), _f(debt)), "courier", oid)
            _ev(c, oid, u["id"], "completed", {"by": "admin", "reason": why[:200], "from": o["status"]})
            audit("cart.admin_complete", str(oid), {"reason": why, "from": o["status"], "commission": o["commission"]})
            _note(c, o["customer_id"], "cart.completed", "اكتمل طلبك (إغلاق إداري)", None, "orders", oid)
            c.commit(); _push([o["customer_id"], o["courier_id"]], "cart_update", "/", oid=oid)
            return ok({"status": "completed", "debt": debt})
        # توصيل من المحل: المحل سلّم الطلب بنفسه (بدون مندوب) — إغلاق إداري بدون عمولة لأن مفيش مندوب
        if len(why) < 3: return err(400, "اكتب سبب/ملاحظة التسليم من المحل")
        if o["status"] != "searching" or o["courier_id"]: return err(409, "«توصيل من المحل» متاح للطلب اللي لسه بيتحث عن مندوب فقط")
        if not c.execute("UPDATE cart_orders SET status='completed',updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL", (now, oid)).rowcount: return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
        # 11 ديسمبر 2026 (بند ٢١): الطلب كان بيقفل completed والمحطات تفضل new، فلوحة المحل بترسم
        # «قبلت الطلب» وبترجع 409 على طلب خلص. المحطات اللي لسه new بتتسجل «مقبولة» مع التسليم من المحل.
        for _t in ("cart_stops", "cart_rx_stops", "cart_product_stops"):
            c.execute("UPDATE " + _t + " SET stop_status='accepted' WHERE cart_order_id=? AND stop_status='new'", (oid,))
        _ev(c, oid, u["id"], "shop_delivery", {"by": "admin", "reason": why[:200]})
        audit("cart.admin_shop_delivery", str(oid), {"reason": why, "commission": 0})
        _note(c, o["customer_id"], "cart.completed", "طلبك اتسلّم من المحل", None, "orders", oid)
        c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid)
        return ok({"status": "completed", "shop_delivery": True})

    r = cart_rx.admin(h, c, u, method, path, err, ok, audit)
    if r is not None: return r
    if not enabled(c): return err(404, "غير موجود")
    if not u: return err(401, "سجّل الدخول أولًا")
    _sweep(c); released_ = _release_stale_assignments(c); c.commit()
    for _oid in released_: _push_new(_oid)  # بعد الـcommit: إيقاظ مناديب المنطقة على الطلب المتحرر
    r = cart_rx.handle(h, c, u, method, path, err, ok, audit, now, region_guard=region_guard)
    if r is not None: return r
    r = cart_products.handle(h, c, u, method, path, err, ok, audit, now)
    if r is not None: return r

    m = re.fullmatch(r"/api/admin/cart/orders/(\d+)/reverse-commission", path)
    if m:
        if method != "POST": return False
        if u["role"] != "admin": return err(403, "ليس لديك صلاحية")
        oid = int(m[1]); why = str(h.body().get("reason", "")).strip()
        if len(why) < 3: return err(400, "اكتب سبب العكس")
        ent = c.execute("SELECT user_id,amount FROM wallet_entries WHERE kind='commission' AND ref_type='cart_order' AND ref_id=?", (oid,)).fetchone()
        if not ent: return err(409, "لا توجد عمولة مخصومة لهذا الطلب")
        try: c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (ent["user_id"], "reversal", -ent["amount"], "cart_order", oid, now))
        except sqlite3.IntegrityError: c.rollback(); return err(409, "سبق عكس هذه العمولة")
        audit("cart.reverse_commission", str(oid), {"reason": why[:500], "amount": -ent["amount"]}); c.commit(); return ok({"reversed": -ent["amount"]})

    # ---- السلة
    if path == "/api/cart" and method == "GET":
        cart, by = _cart_rows(c, u["id"]); groups, grand = [], 0.0
        for sid, raw in by.items():
            s = c.execute("SELECT id,name_ar,name_en,region_id,is_open,status FROM shops WHERE id=?", (sid,)).fetchone()
            lines, total = _price_lines(c, sid, raw, False)
            ok_shop = bool(s and s["status"] == "approved" and s["is_open"])
            groups.append({"shop_id": sid, "shop_name": ((s["name_en"] or s["name_ar"]) if s else None), "shop_name_en": (s["name_en"] if s else None), "is_open": bool(s and s["is_open"]), "orderable": bool(ok_shop and not any(l.get("unavailable") for l in lines)), "lines": lines, "subtotal": total}); grand += total
        rid = cart["region_id"] if cart else None; f = _H["region_fee"](c, rid) if rid else None
        out = {"enabled": True, "max_stops": max_stops(c), "shops": groups, "items_total": round(grand, 2), "reference_fee": f["fee"] if f else None}
        # القراءة دايمًا (مراجعة 8 ديسمبر 2026): لو الفلاج اتقفل بعد ما العميل ضاف،
        # الأصناف تفضل ظاهرة في السلّة عشان يقدر يشيلها بنفسه. الحجب وقت الإضافة بس.
        rxg, rxt = cart_rx.cart_view(c, u["id"], cart)
        if rxg or cart_rx.enabled(c): out["rx_replies"] = rxg; grand += rxt
        prg, prt = cart_products.cart_view(c, cart)
        if prg or cart_products.enabled(c): out["pharmacy_products"] = prg; grand += prt
        out["items_total"] = round(grand, 2)
        return ok(out)
    if path == "/api/cart/clear" and method == "POST":
        c.execute("DELETE FROM cart_items WHERE cart_id IN (SELECT id FROM carts WHERE customer_id=?)", (u["id"],)); c.execute("DELETE FROM cart_rx_items WHERE cart_id IN (SELECT id FROM carts WHERE customer_id=?)", (u["id"],)); c.execute("UPDATE carts SET region_id=NULL,updated_at=? WHERE customer_id=?", (now, u["id"])); c.commit(); return ok({"cleared": True})
    if path == "/api/cart/items" and method == "POST":
        d = h.body(); sid, iid, qty = _int(d.get("shop_id")), _int(d.get("item_id")), _int(d.get("qty"))
        opts = d.get("option_ids", [])
        if None in (sid, iid, qty) or not 1 <= sid <= 10 ** 9 or not 1 <= iid <= 10 ** 12 or not 0 <= qty <= MAX_QTY or not isinstance(opts, list) or len(opts) > 40: return err(400, "بيانات الصنف غير صالحة")
        opts = [_int(x) for x in opts]
        if any(x is None or x < 1 for x in opts) or len(set(opts)) != len(opts): return err(400, "بيانات الاختيارات غير صالحة")
        okey = ",".join(str(x) for x in sorted(opts))
        # 11 ديسمبر 2026 (بند ١٨): الشيل (qty=0) قبل فحص المحل — نفس اللي اتعمل لمسار الصيدلية
        # في 8 ديسمبر. محل اتوقف أو اتحذف كان بيرجّع 404، والعميل عالق مع 409 عند الدفع
        # («شيلها») ومش قادر يشيلها. الشيل مش محتاج المحل يكون شغال.
        if qty == 0:
            cart0 = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
            if cart0:
                c.execute("DELETE FROM cart_items WHERE cart_id=? AND kind='shop' AND source_id=? AND item_id=? AND option_key=?", (cart0["id"], sid, iid, okey))
                if not c.execute("SELECT 1 FROM cart_items WHERE cart_id=?", (cart0["id"],)).fetchone() and not cart_rx.count_stops(c, cart0["id"]): c.execute("UPDATE carts SET region_id=NULL WHERE id=?", (cart0["id"],))
                c.execute("UPDATE carts SET updated_at=? WHERE id=?", (now, cart0["id"])); c.commit()
            return ok({"ok": True})
        s = c.execute("SELECT * FROM shops WHERE id=? AND status='approved'", (sid,)).fetchone()
        # المنطقة الحاكمة = اللي التطبيق بيبعتها مع الطلب، وإلا منطقة الحساب. محل برّا شجرتها = 403 OUT_OF_REGION (بدل 404 مبهم).
        # قرار المالك (6 ديسمبر): منطقة الطلب = منطقة المحل نفسه؛ region_id في الجسم متجاهَل.
        if not s: return err(404, "المحل غير موجود")
        if not shops.region_ok(c, s["region_id"]): return err(404, "المحل غير موجود")
        gr = region_guard(s["region_id"])
        if gr: return gr
        if s["owner_id"] == u["id"]: return err(403, "لا يمكنك الطلب من محلك")
        c.execute("INSERT OR IGNORE INTO carts(customer_id,region_id,updated_at) VALUES(?,?,?)", (u["id"], s["region_id"], now))
        cart = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
        have = {r[0] for r in c.execute("SELECT DISTINCT source_id FROM cart_items WHERE cart_id=? AND kind='shop'", (cart["id"],))}
        oc = old_cart_region(cart, bool(have or cart_rx.count_stops(c, cart["id"]) or cart_products.count_stops(c, cart["id"])))
        if oc: return oc
        if cart["region_id"] and (have or cart_rx.count_stops(c, cart["id"]) or cart_products.count_stops(c, cart["id"])) and cart["region_id"] != s["region_id"]: return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
        if sid not in have and len(have) + cart_rx.count_stops(c, cart["id"]) + cart_products.count_stops(c, cart["id"]) >= max_stops(c): return err(409, "الحد الأقصى %d محلات في السلة" % max_stops(c))
        if c.execute("SELECT COUNT(*) FROM cart_items WHERE cart_id=? AND kind='shop' AND source_id=?", (cart["id"], sid)).fetchone()[0] >= MAX_LINES and not c.execute("SELECT 1 FROM cart_items WHERE cart_id=? AND source_id=? AND item_id=? AND option_key=?", (cart["id"], sid, iid, okey)).fetchone(): return err(400, "أقصى عدد أصناف من المحل الواحد %d" % MAX_LINES)
        lines, _t = _price_lines(c, sid, [{"item_id": iid, "qty": qty, "option_ids": opts}], True)
        if lines is None: return err(400 if "غير" in _t and "متاح" not in _t else 409, _t)
        c.execute("INSERT INTO cart_items(cart_id,kind,source_id,item_id,qty,option_key,options_json,created_at) VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(cart_id,kind,source_id,item_id,option_key) DO UPDATE SET qty=excluded.qty",
                  (cart["id"], "shop", sid, iid, qty, okey, json.dumps(sorted(opts)), now))
        if not cart["region_id"]: c.execute("UPDATE carts SET region_id=? WHERE id=?", (s["region_id"], cart["id"]))
        if not c.execute("SELECT 1 FROM cart_items WHERE cart_id=?", (cart["id"],)).fetchone() and not cart_rx.count_stops(c, cart["id"]): c.execute("UPDATE carts SET region_id=NULL WHERE id=?", (cart["id"],))
        c.execute("UPDATE carts SET updated_at=? WHERE id=?", (now, cart["id"])); c.commit(); return ok({"ok": True})

    # ---- منتج صيدلية في نفس السلة (cart_products.py): provider_id + offer_id + qty، والسعر من العرض على السيرفر
    if path == "/api/cart/pharmacy-items" and method == "POST":
        d = h.body(); pid, ofid, qty = _int(d.get("provider_id")), _int(d.get("offer_id")), _int(d.get("qty"))
        # الفلاج بيتطبق على الإضافة بس (مراجعة 8 ديسمبر 2026): الشيل (qty=0) لازم
        # يعدّي دايماً — وإلا رسالة الـ409 بتقول للعميل «شيلها» وهو مش قادر (404).
        if not cart_products.enabled(c) and qty != 0: return err(404, "غير موجود")
        if None in (pid, ofid, qty) or not 1 <= pid <= 10 ** 9 or not 1 <= ofid <= 10 ** 12 or not 0 <= qty <= MAX_QTY: return err(400, "بيانات المنتج غير صالحة")
        # الشيل (qty=0) قبل قراءة العرض — نفس ترتيب مسار المحلات (فوق): الشيل مش
        # محتاج قراءة العرض أصلًا، وread_offer بيرفض 409 لو العرض بقى غير متاح أو
        # تأكيده قديم (stock_fresh_hours) أو تصنيفه اتخفي. قبل كده العميل كان يتعلّق:
        # الدفع 409 بيقوله «شيلها» والشيل نفسه 409 (مراجعة 8 ديسمبر 2026).
        cart = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
        if qty == 0:
            if cart:
                c.execute("DELETE FROM cart_items WHERE cart_id=? AND kind='pharmacy_product' AND source_id=? AND item_id=?", (cart["id"], pid, ofid))
                if not c.execute("SELECT 1 FROM cart_items WHERE cart_id=?", (cart["id"],)).fetchone() and not cart_rx.count_stops(c, cart["id"]): c.execute("UPDATE carts SET region_id=NULL WHERE id=?", (cart["id"],))
                c.execute("UPDATE carts SET updated_at=? WHERE id=?", (now, cart["id"])); c.commit()
            return ok({"ok": True, "provider_id": pid, "offer_id": ofid, "qty": 0})
        o, e = cart_products.read_offer(c, pid, ofid)
        if not o: return err(*e)
        if pid == u["id"]: return err(403, "لا يمكنك الطلب من صيدليتك")
        if not shops.region_ok(c, o["region_id"]): return err(404, "الصيدلية غير موجودة")
        gr = region_guard(o["region_id"])
        if gr: return gr
        # المنطقة الحاكمة = اللي التطبيق بيبعتها، وإلا منطقة الحساب (نفس منطق إضافة صنف محل)
        # منطقة الطلب = منطقة الصيدلية؛ region_id في الجسم متجاهَل (قرار المالك 6 ديسمبر)
        c.execute("INSERT OR IGNORE INTO carts(customer_id,region_id,updated_at) VALUES(?,?,?)", (u["id"], o["region_id"], now))
        cart = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
        have = {r[0] for r in c.execute("SELECT DISTINCT source_id FROM cart_items WHERE cart_id=? AND kind='shop'", (cart["id"],))}
        oc = old_cart_region(cart, bool(have or cart_rx.count_stops(c, cart["id"]) or cart_products.count_stops(c, cart["id"])))
        if oc: return oc
        if cart["region_id"] and (have or cart_rx.count_stops(c, cart["id"]) or cart_products.count_stops(c, cart["id"])) and cart["region_id"] != o["region_id"]: return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
        if not cart_products.has_provider(c, cart["id"], pid) and len(have) + cart_rx.count_stops(c, cart["id"]) + cart_products.count_stops(c, cart["id"]) >= max_stops(c): return err(409, "الحد الأقصى %d محلات في السلة" % max_stops(c))
        if not c.execute("SELECT 1 FROM cart_items WHERE cart_id=? AND kind='pharmacy_product' AND source_id=? AND item_id=?", (cart["id"], pid, ofid)).fetchone() and cart_products.line_count(c, cart["id"], pid) >= cart_products.MAX_PRODUCTS_PER_PHARMACY: return err(400, "أقصى عدد منتجات من الصيدلية الواحدة %d" % cart_products.MAX_PRODUCTS_PER_PHARMACY)
        c.execute("INSERT INTO cart_items(cart_id,kind,source_id,item_id,qty,option_key,options_json,created_at) VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(cart_id,kind,source_id,item_id,option_key) DO UPDATE SET qty=excluded.qty,options_json=excluded.options_json",
                  (cart["id"], "pharmacy_product", pid, ofid, qty, "", cart_products.snapshot(o), now))
        if not cart["region_id"]: c.execute("UPDATE carts SET region_id=? WHERE id=?", (o["region_id"], cart["id"]))
        if not c.execute("SELECT 1 FROM cart_items WHERE cart_id=?", (cart["id"],)).fetchone() and not cart_rx.count_stops(c, cart["id"]): c.execute("UPDATE carts SET region_id=NULL WHERE id=?", (cart["id"],))
        c.execute("UPDATE carts SET updated_at=? WHERE id=?", (now, cart["id"])); c.commit()
        return ok({"ok": True, "provider_id": pid, "offer_id": ofid, "title": o["title"], "price": o["price"], "qty": qty, "pharmacy": o["pharmacy"]})

    # ---- الدفع (checkout)
    if path == "/api/cart/checkout" and method == "POST":
        d = h.body(); _hk = (h.headers.get("Idempotency-Key") or "").strip()
        if _hk and len(_hk) < 8: return err(400, "Idempotency-Key لازم 8 حروف على الأقل")  # نفس حد idempotency.MIN_KEY
        rk = str(d.get("request_key") or _hk or "").strip()[:64] or None  # كمان هيدر Idempotency-Key الموحد
        if rk:
            dup = c.execute("SELECT id,status,delivery_code FROM cart_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
            if dup: return ok({"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
        dr = str(d.get("dropoff_text", "")).strip()
        if len(dr) < 3: return err(400, "عنوان التسليم مطلوب")
        try: dla, dln = shops._geo({"lat": d.get("dropoff_lat"), "lng": d.get("dropoff_lng")})
        except ValueError as e: return err(400, str(e))
        note = re.sub(r"\s+", " ", str(d.get("note") or "")).strip()[:300]
        c.commit(); c.execute("BEGIN IMMEDIATE")
        try:
            if rk:
                dup = c.execute("SELECT id,status,delivery_code FROM cart_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
                if dup: c.rollback(); return ok({"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
            cart, by = _cart_rows(c, u["id"])
            # حارس الفلاج (مراجعة 8 ديسمبر 2026): لو وحدة اتقفلت بعد ما العميل ضاف
            # أصنافها، الطلب ما يكمّلش والأصناف تختفي — 409 واضح قبل أي مسح.
            if cart and not cart_rx.enabled(c) and c.execute("SELECT 1 FROM cart_rx_items WHERE cart_id=?", (cart["id"],)).fetchone():
                c.rollback(); return err(409, "في سلتك رد روشتة من قسم متوقف دلوقتي — شيله من السلّة أو استنى لما الإدارة تفتحه")
            if cart and not cart_products.enabled(c) and c.execute("SELECT 1 FROM cart_items WHERE cart_id=? AND kind='pharmacy_product'", (cart["id"],)).fetchone():
                c.rollback(); return err(409, "في سلتك أصناف من صيدلية في قسم متوقف دلوقتي — شيلها من السلّة أو استنى لما الإدارة تفتحه")
            rxs = []
            if cart_rx.enabled(c):
                rxs, e = cart_rx.checkout_stops(c, u["id"], cart)
                if rxs is None: c.rollback(); return err(*e)
            prs = []
            if cart_products.enabled(c):
                prs, e = cart_products.checkout_stops(c, u["id"], cart)
                if prs is None: c.rollback(); return err(*e)
            if not by and not rxs and not prs: c.rollback(); return err(400, "السلة فاضية")
            # منطقة الطلب تُشتق من محلات السلة نفسها (تحت)؛ region_id في الجسم متجاهَل (قرار المالك 6 ديسمبر)
            if len(by) + len(rxs) + len(prs) > max_stops(c): c.rollback(); return err(409, "الحد الأقصى %d محلات في السلة" % max_stops(c))
            # 11 ديسمبر 2026 (بند ١٦): طلب فاضل «searching» بلا مندوب ما بينتهيش (المحطة المقبولة بتفضل
            # مفتوحة)، وكان بيتحسب على سقف الـ5 للأبد فالعميل يتقفل بـ429 ومش قادر يطلب تاني. الطلبات
            # دي بقت مش محسوبة على السقف بعد STALE_SEARCH ثانية — الحالة نفسها ما اتغيرتش.
            _cut = int(time.time()) - STALE_SEARCH
            if c.execute("SELECT COUNT(*) FROM cart_orders WHERE customer_id=? AND status IN ('searching','assigned','collecting','heading_customer','arrived') "
                         "AND NOT (status='searching' AND courier_id IS NULL AND created_at<?)", (u["id"], _cut)).fetchone()[0] >= MAX_OPEN: c.rollback(); return err(429, "عندك طلبات سلة مفتوحة كتير، كمّل أو إلغِ بعضها الأول")
            if c.execute("SELECT COUNT(*) FROM cart_orders WHERE customer_id=? AND created_at>?", (u["id"], now - 3600)).fetchone()[0] >= MAX_PER_HOUR: c.rollback(); return err(429, "طلبات كتير في ساعة، حاول بعد شوية")
            region = None; stops = []
            for sid, raw in by.items():
                s = c.execute("SELECT * FROM shops WHERE id=? AND status='approved'", (sid,)).fetchone()
                if not s or not shops.region_ok(c, s["region_id"]): c.rollback(); return err(409, "محل في السلة لم يعد متاحًا")
                if s["owner_id"] == u["id"]: c.rollback(); return err(403, "لا يمكنك الطلب من محلك")
                if not s["is_open"]: c.rollback(); return err(409, "المحل «%s» مقفول حاليًا" % (s["name_en"] or s["name_ar"]))
                if region is not None and s["region_id"] != region: c.rollback(); return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
                region = s["region_id"]
                lines, total = _price_lines(c, sid, raw, True)
                if lines is None: c.rollback(); return err(409, "«%s»: %s" % (s["name_ar"], total))
                stops.append((s, lines, total))
            for r in rxs:
                if r["provider_id"] == u["id"]: c.rollback(); return err(403, "لا يمكنك الطلب من صيدليتك")
                if region is not None and r["region_id"] != region: c.rollback(); return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
                region = r["region_id"]
            for p in prs:
                if p["provider_id"] == u["id"]: c.rollback(); return err(403, "لا يمكنك الطلب من صيدليتك")
                if region is not None and p["region_id"] != region: c.rollback(); return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
                region = p["region_id"]
            # قرار المالك 8 ديسمبر 2026: طلب في منطقة مقفولة يترفض دايمًا — قبل كده الفحص ده كان جوه
            # فرع «مفيش صف أجرة»، فمنطقة مقفولة ولها صف أجرة كانت بتعدّي وتتعمل الطلب.
            if region is not None:
                _ra = c.execute("SELECT is_active FROM regions WHERE id=?", (region,)).fetchone()
                if not _ra or not _ra[0]:
                    c.rollback(); return (h.send(400, {"code": "REGION_INACTIVE", "error": "منطقة التوصيل دي مش مفعّلة حاليًا — اختار منطقة تانية."}), True)[1]
            # قرار المالك 8 ديسمبر 2026: الـcheckout بيعيد فحص المنطقة. قبل كده الفحص ده كان على الإضافة بس،
            # فعميل غيّر منطقته بعد ما ملا السلة كان الطلب بيتعمل على منطقة السلة القديمة (تحويل لمناديب منطقة تانية).
            # الترتيب مقصود: حالة «منطقة الطلب مقفولة» بيتولاها فحص REGION_INACTIVE اللي فوق، وده فحص «غيّر منطقته».
            if cart and cart["region_id"]:
                if u["region_id"] is None:
                    c.rollback(); return region_err(400, "مفيش منطقة محددة لحسابك — اختار منطقتك الأول وبعدها كمّل الطلب", "CART_NO_REGION")
                if int(cart["region_id"]) not in set(region_scope.scope(c, int(u["region_id"]))):
                    c.rollback(); return region_err(409, "سلتك فيها أصناف من منطقة تانية (منطقتك اتغيرت) — مش هنفضّي السلة. امسح السلة (POST /api/cart/clear) وابدأ من منطقتك الجديدة، أو ارجع لمنطقتك القديمة",
                                                  "CART_OLD_REGION", can_clear=True, can_change_region=True)
            f = _H["region_fee"](c, region)  # قرار المالك (6 ديسمبر 2026): أجرة المنطقة اختيارية — المندوب يقترح الأجرة والعميل يوافق أو يقاوم أو يرفض
            if not f:  # بس لسه بنفرّق بين الحالتين اللي بتمنع الطلب فعلًا: مفيش منطقة متحددة، أو منطقة مش مفعّلة
                c.rollback()
                if region is None:
                    return (h.send(400, {"code": "REGION_UNRESOLVED", "error": "مش قادرين نحدد منطقة التوصيل لطلبك. اختار المنطقة الأول، أو أضف أصناف من محل أو صيدلية في منطقتك."}), True)[1]
                ra = c.execute("SELECT is_active FROM regions WHERE id=?", (region,)).fetchone()
                if not ra or not ra[0]:
                    return (h.send(400, {"code": "REGION_INACTIVE", "error": "منطقة التوصيل دي مش مفعّلة حاليًا — اختار منطقة تانية."}), True)[1]
                # منطقة مفعّلة بلا صف في region_fees: مش مانع للطلب — الأجرة المرجعية تبقى 0 والمندوب يقترح الأجرة (قرار المالك 6 ديسمبر 2026)
            fee_ref = f["fee"] if f else 0
            cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; ct, cv = cm.get("commission_type", "fixed"), float(cm.get("commission_value", 0))
            grand = round(sum(t for _, _, t in stops) + sum(r["total"] for r in rxs) + sum(p["total"] for p in prs), 2); code = "%06d" % secrets.randbelow(10 ** 6)
            try:
                cur = c.execute("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,dropoff_lat,dropoff_lng,note,items_total,fee,commission,comm_type,comm_value,delivery_code,request_key,search_started_at,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                                (u["id"], region, dr[:300], dla, dln, note or None, grand, fee_ref, _H["commission_for"](c, fee_ref, ct, cv), ct, cv, code, rk, now, now, now))
            except sqlite3.IntegrityError:
                c.rollback(); dup = c.execute("SELECT id,status,delivery_code FROM cart_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
                if dup: return ok({"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
                raise
            oid = cur.lastrowid
            for i, (s, lines, total) in enumerate(stops, 1):
                c.execute("INSERT INTO cart_stops(cart_order_id,seq,shop_id,items_json,items_total,created_at) VALUES(?,?,?,?,?,?)", (oid, i, s["id"], json.dumps(lines, ensure_ascii=False), total, now))
                _note(c, s["owner_id"], "cart.stop_new", "طلب جديد من عميل", "طلب رقم %d" % oid, "shoporders", oid)
            for j, r in enumerate(rxs, len(stops) + 1):
                c.execute("INSERT INTO cart_rx_stops(cart_order_id,seq,provider_id,prescription_id,parent_prescription_id,items_json,items_total,created_at) VALUES(?,?,?,?,?,?,?,?)", (oid, j, r["provider_id"], r["prescription_id"], r["parent_prescription_id"], json.dumps(r["lines"], ensure_ascii=False), r["total"], now))
                _note(c, r["provider_id"], "cart.stop_new", "طلب جديد من عميل", "طلب رقم %d" % oid, "pharmacy", oid)
            for k, p in enumerate(prs, len(stops) + len(rxs) + 1):
                c.execute("INSERT INTO cart_product_stops(cart_order_id,seq,provider_id,items_json,items_total,created_at) VALUES(?,?,?,?,?,?)", (oid, k, p["provider_id"], json.dumps(p["lines"], ensure_ascii=False), p["total"], now))
                _note(c, p["provider_id"], "cart.stop_new", "طلب جديد من عميل", "طلب رقم %d" % oid, "pharmacy", oid)
            if rxs: c.execute("DELETE FROM cart_rx_items WHERE cart_id=?", (cart["id"],))
            c.execute("DELETE FROM cart_items WHERE cart_id=?", (cart["id"],)); c.execute("UPDATE carts SET region_id=NULL,updated_at=? WHERE id=?", (now, cart["id"]))
            _ev(c, oid, u["id"], "created", {"stops": len(stops) + len(rxs) + len(prs), "pharmacy_stops": len(rxs), "product_stops": len(prs), "items_total": grand}); audit("cart.checkout", str(oid), {"stops": len(stops) + len(rxs) + len(prs), "total": grand})
            targets = _courier_targets(c, oid); owners = [s["owner_id"] for s, _, _ in stops] + [r["provider_id"] for r in rxs] + [p["provider_id"] for p in prs]; c.commit()
        except BaseException:
            if c.in_transaction: c.rollback()
            raise
        _push(owners, "shop", "/shop.html#o"); _push_new(oid)
        return ok({"id": oid, "status": "searching", "delivery_code": code, "items_total": grand, "stops": len(stops) + len(rxs) + len(prs), "product_stops": len(prs), "reference_fee": f["fee"] if f else None}, 201)

    # ---- العميل: متابعة/إلغاء/الأجرة
    if path == "/api/cart/orders" and method == "GET":
        _expire_counters(c, now); c.commit()
        rows = c.execute("SELECT * FROM cart_orders WHERE customer_id=? ORDER BY id DESC LIMIT 30", (u["id"],)).fetchall()
        return ok([_order_view(c, o, "customer") for o in rows])
    m = re.fullmatch(r"/api/cart/orders/(\d+)", path)
    if m and method == "GET":
        o = c.execute("SELECT * FROM cart_orders WHERE id=? AND customer_id=?", (int(m[1]), u["id"])).fetchone()
        return ok(_order_view(c, o, "customer")) if o else err(404, "غير موجود")
    m = re.fullmatch(r"/api/cart/orders/(\d+)/(cancel|fare/approve|fare/reject|fare/counter|rate)", path)
    if m and method == "POST":
        oid, act = int(m[1]), m[2]; d = h.body(); c.commit(); _expire_counters(c, now); c.commit(); c.execute("BEGIN IMMEDIATE")
        try:
            o = c.execute("SELECT * FROM cart_orders WHERE id=? AND customer_id=?", (oid, u["id"])).fetchone()
            if not o: c.rollback(); return err(404, "غير موجود")
            if act == "rate":
                # تقييم الطلب بعد التسليم فقط، مرة واحدة، 1..5 — نفس قواعد تقييم الطلب العادي (/api/delivery/orders/<id>/rate).
                if o["status"] != "completed": c.rollback(); return err(404, "لا يمكن تقييم هذا الطلب")
                stars = d.get("stars")
                if isinstance(stars, bool) or not isinstance(stars, int) or stars not in (1, 2, 3, 4, 5): c.rollback(); return err(400, "التقييم من 1 إلى 5")
                try: c.execute("INSERT INTO cart_ratings(cart_order_id,customer_id,courier_id,stars,comment,created_at) VALUES(?,?,?,?,?,?)", (oid, u["id"], o["courier_id"], stars, str(d.get("comment") or "")[:300], now))
                except sqlite3.IntegrityError: c.rollback(); return err(409, "قيّمت هذا الطلب من قبل")
                _ev(c, oid, u["id"], "rated", {"stars": stars}); audit("cart.rate", str(oid), {"stars": stars})
                if o["courier_id"]: _note(c, o["courier_id"], "cart.rated", "العميل قيّم الطلب", "تقييم %d من 5" % stars, "courier", oid)
                c.commit(); return ok({"ok": True}, 201)
            if act == "fare/counter":
                # قاومة العميل على الأجرة المقترحة (قرار المالك 14:14): مبلغ جديد يذهب للمندوب، مهلة 10 دقائق.
                try: amt = round(float(d.get("amount")), 2)
                except (TypeError, ValueError): c.rollback(); return err(400, "مبلغ غير صالح")
                if not 0 < amt <= 100000: c.rollback(); return err(400, "مبلغ غير صالح")
                if o["status"] != "assigned" or o["fare_status"] != "proposed": c.rollback(); return err(409, "القاومة متاحة فقط على أجرة مقترحة بانتظار ردّك")
                try:
                    c.execute("INSERT INTO fare_counters(kind,order_id,customer_id,courier_id,amount,created_at,expires_at) VALUES('cart',?,?,?,?,?,?)", (oid, u["id"], o["courier_id"], amt, now, now + counter_minutes(c) * 60))
                except sqlite3.IntegrityError: c.rollback(); return err(409, "لديك قاومة مفتوحة على هذا الطلب بالفعل")
                exp = now + counter_minutes(c) * 60
                _ev(c, oid, u["id"], "fare_countered", {"amount": amt}); audit("cart.fare_counter", str(oid), {"amount": amt, "courier_id": o["courier_id"]})
                _note(c, o["courier_id"], "cart.fare_counter", "العميل قاوم على أجرة التوصيل", "راجع المبلغ واقبل أو اعتذر", "courier", oid); c.commit(); _push([o["courier_id"]], "cart_update", "/", oid=oid); return ok({"ok": True, "counter": {"amount": amt, "expires_at": exp}}, 201)
            if act == "cancel":
                picked = _picked_any(c, oid)
                if o["status"] not in ("searching", "assigned", "collecting") or picked: c.rollback(); return err(409, "لا يمكن الإلغاء بعد استلام المندوب من محل")
                watching = _courier_targets(c, oid) if o["status"] == "searching" else []  # قبل الإلغاء: الطلب كان لسه معروض عليهم
                c.execute("UPDATE cart_orders SET status='cancelled',updated_at=? WHERE id=?", (now, oid)); _ev(c, oid, u["id"], "cancelled", {"by": "customer"})
                couriers = _cancel_courier_notes(c, oid, "العميل لغى رحلة السلة", o["courier_id"], watching)
                owners = _cancel_owner_notes(c, oid, "العميل لغى طلب السلة")  # المحلات والصيدليات اللي في الطلب
                _close_stops_on_cancel(c, oid, "العميل لغى الطلب")  # بعد إشعار الأصحاب: المحطات الحية تتقفل (عيب 7 ديسمبر)
                audit("cart.cancel", str(oid)); c.commit(); _push(couriers, "cart_update", "/", oid=oid)
                if owners: _push(owners, "shop", "/shop.html#o")
                return ok({"status": "cancelled"})
            if o["fare_status"] != "proposed": c.rollback(); return err(409, "لا توجد أجرة مقترحة بانتظار ردّك")
            if o["status"] != "assigned":  # الأجرة موجودة فعلًا لكن الطلب مش بانتظار الرد (اتلغى/اتقفل) — الرسالة القديمة «لا توجد أجرة» كانت مضللة
                c.rollback()
                return err(409, "الطلب اتلغى، فمفيش أجرة محتاجة موافقة" if o["status"] == "cancelled" else "الطلب مش بانتظار ردّك على الأجرة دلوقتي، حدّث الصفحة")
            if act == "fare/approve":
                try: seen = float(d.get("fee"))
                except (TypeError, ValueError): c.rollback(); return err(400, "أرسل الأجرة التي وافقت عليها")
                if not math.isfinite(seen): c.rollback(); return err(400, "أجرة غير صالحة")
                if abs(seen - o["fee"]) > 0.001: c.rollback(); return err(409, "تغيّرت الأجرة المقترحة، راجعها ثم وافق من جديد")
                if not c.execute("UPDATE cart_orders SET fare_status='approved',updated_at=? WHERE id=? AND status='assigned' AND fare_status='proposed' AND fee=?", (now, oid, o["fee"])).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                _ev(c, oid, u["id"], "fare_approved", {"fee": o["fee"]}); audit("cart.fare_approved", str(oid), {"fee": o["fee"], "courier_id": o["courier_id"]})
                _ctr = c.execute("SELECT id,amount FROM fare_counters WHERE kind='cart' AND order_id=? AND status='pending'", (oid,)).fetchone()
                if _ctr: c.execute("UPDATE fare_counters SET status='declined' WHERE id=?", (_ctr["id"],))  # قاومة مفتوحة تتقفل لما العميل يوافق على الأصلية
                _fin = ("%.2f" % float(o["fee"])).rstrip("0").rstrip(".")
                _note(c, o["courier_id"], "cart.fare_approved", "العميل وافق على الأجرة الأصلية", "الأجرة النهائية %s ج" % _fin, "courier", oid); c.commit(); _push([o["courier_id"]], "cart_update", "/", oid=oid); return ok({"fare_status": "approved", "fee": o["fee"]})
            cid = o["courier_id"]
            ref = _H["region_fee"](c, o["region_id"])
            c.execute("UPDATE cart_orders SET status='searching',courier_id=NULL,fare_status='none',fee=?,updated_at=?,search_started_at=? WHERE id=?", (ref["fee"] if ref else o["fee"], now, now, oid))
            c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?, 'rejected',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='rejected',at=excluded.at", (oid, cid, now))
            _ev(c, oid, u["id"], "fare_rejected", {"fee": o["fee"], "courier_id": cid}); audit("cart.fare_rejected", str(oid), {"fee": o["fee"], "courier_id": cid})
            targets = _courier_targets(c, oid); c.commit(); _push_new(oid); return ok({"status": "searching"})
        except BaseException:
            if c.in_transaction: c.rollback()
            raise

    # ---- المحل
    m = re.fullmatch(r"/api/cart/shop/(\d+)/stops(?:/(\d+)/(accept|ready|reject))?", path)
    if m:
        sid = int(m[1]); s, e = shops.need_shop_owner(c, u, sid)
        if e: return err(*e)
        if m[2] is None:
            if method != "GET": return False
            # عيب 7 ديسمبر: محطات الطلبات الملغية مبتظهرش للمحل — نفس قاعدة قايمة الصيدلية
            # (cart_rx.py / cart_products.py). ده بيغطي كمان الصفوف القديمة اللي اتلغت قبل
            # ما الإلغاء يبدأ يقفل المحطات.
            # مراجعة 8 ديسمبر 2026 (ثقب محاسبي): المحطة اللي stop_status='picked' معناها المندوب
            # استلم بضاعة المحل فعلًا. لو أخفيناها لأن الطلب اتلغى، المحل بيخسر سجل بضاعة خرجت.
            # القرار: المحطات المستلمة تفضل ظاهرة على الطلب الملغي، والواجهة بتعلّمها «ملغي».
            rows = c.execute("SELECT s.*,o.status order_status,o.fare_status,o.created_at order_created FROM cart_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.shop_id=? AND (o.status!='cancelled' OR s.stop_status='picked') ORDER BY s.id DESC LIMIT 50", (sid,)).fetchall()
            return ok([{"stop_id": r["id"], "order_id": r["cart_order_id"], "status": r["stop_status"], "order_status": r["order_status"], "items": _items_with_arabic(c, sid, json.loads(r["items_json"])), "items_total": r["items_total"], "note": r["note"], "created_at": r["created_at"], "multi": c.execute("SELECT (SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_rx_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=?)", (r["cart_order_id"], r["cart_order_id"], r["cart_order_id"])).fetchone()[0] > 1} for r in rows])
        if method != "POST": return False
        stid, act = int(m[2]), m[3]
        row = c.execute("SELECT s.*,o.customer_id,o.status order_status FROM cart_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.id=? AND s.shop_id=?", (stid, sid)).fetchone()
        if not row: return err(404, "غير موجود")
        if row["order_status"] not in ("searching", "assigned", "collecting"): return err(409, "الطلب لم يعد جاريًا")
        oid = row["cart_order_id"]; c.commit(); c.execute("BEGIN IMMEDIATE")
        try:
            if act == "reject":
                reason = str(h.body().get("reason", "")).strip()[:200] or "المحل اعتذر"
                if not _reject_stop(c, oid, stid, u["id"], reason, ("new", "accepted", "ready")): c.rollback(); return err(409, "لا يمكن الاعتذار في الحالة الحالية (ربما استلمه المندوب)")
            elif act == "accept":
                if not c.execute("UPDATE cart_stops SET stop_status='accepted',accepted_at=? WHERE id=? AND stop_status='new'", (now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن القبول في الحالة الحالية")
                _ev(c, oid, u["id"], "stop_accepted", {"stop_id": stid}); _note(c, row["customer_id"], "cart.stop_accepted", "محل قبل طلبك", None, "orders", oid)
            else:
                if not c.execute("UPDATE cart_stops SET stop_status='ready',ready_at=?,accepted_at=COALESCE(accepted_at,?) WHERE id=? AND stop_status IN ('new','accepted')", (now, now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن التعليم جاهز في الحالة الحالية")
                _ev(c, oid, u["id"], "stop_ready", {"stop_id": stid}); _note(c, row["customer_id"], "cart.stop_ready", "جزء من طلبك جاهز للاستلام", None, "orders", oid)
            audit("cart.stop_" + act, str(stid), {"order": oid}); c.commit()
            if act == "accept": _push([row["customer_id"]], "cart_update", "/", oid=oid)  # قرار المالك 7 ديسمبر: إشعار خارجي زي باقي إشعارات السلة (كان داخلي فقط)
        except BaseException:
            if c.in_transaction: c.rollback()
            raise
        return ok({"stop_status": c.execute("SELECT stop_status FROM cart_stops WHERE id=?", (stid,)).fetchone()[0]})

    # ---- المندوب
    cr = c.execute("SELECT * FROM couriers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone() if path.startswith("/api/cart/courier") else None
    if path.startswith("/api/cart/courier"):
        if not cr: return err(403, "حساب المندوب غير معتمد")
        if path == "/api/cart/courier/available" and method == "GET":
            # قرار المالك (7 ديسمبر 2026): النبضة/آخر ظهور (last_seen) مؤشر للوحة الإدارة إن المندوب فاتح التطبيق — مش بوابة لاستقبال الطلبات.
            # البوابة الباقية هي اختيار المندوب الدائم is_available («استقبال الطلبات»، قرار 1 ديسمبر) + الاعتماد + المنطقة + الرصيد.
            if not cr["is_available"]:
                if q.get("why", [""])[0] == "1":  # اختياري زي الطلب العادي: العملاء القديمة تفضل تاخد []
                    return ok({"items": [], "reason": "receiving_off", "message": "استقبال الطلبات متوقف، فعّله الأول"})
                return ok([])
            rows = c.execute("SELECT o.*, COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name FROM cart_orders o JOIN regions rg ON rg.id=o.region_id WHERE o.status='searching' AND o.customer_id!=? AND (o.region_id IN " + _H["cover"] + " OR o.region_id IN " + _H["cover_rev"] + ") AND NOT EXISTS(SELECT 1 FROM cart_offers f WHERE f.cart_order_id=o.id AND f.courier_id=? AND f.status='rejected') ORDER BY o.id DESC LIMIT 30",
                            (u["id"], cr["region_id"], cr["region_id"], u["id"])).fetchall()
            wf = _H.get("wallet_free"); free = wf(c, u["id"])[1] if wf else None  # حاجز رصيد زي الطلب العادي: اللي رصيده ما يغطيش العمولة ما يشوفش الطلب
            out = []
            for o in rows:
                if free is not None and o["commission"] > free: continue
                v = _order_view(c, o, "public"); v["region_name"] = o["region_name"]; v["stops"] = [{"seq": s["seq"], "stop_type": s["stop_type"], "shop_name": s["shop_name"], "shop_address": s["shop_address"], "stop_status": s["stop_status"]} for s in v["stops"] if s["stop_status"] != "rejected"]; out.append(v)
            return ok(out)
        if path == "/api/cart/courier/mine" and method == "GET":
            rows = c.execute("SELECT * FROM cart_orders WHERE courier_id=? AND status IN ('assigned','collecting','heading_customer','arrived') ORDER BY id DESC", (u["id"],)).fetchall()
            out = []
            for o in rows:
                v = _order_view(c, o, "courier")
                if o["fare_status"] == "approved":  # بيانات العميل بعد موافقته على الأجرة فقط (زي الطلب العادي)
                    cu = c.execute("SELECT name,phone FROM users WHERE id=?", (o["customer_id"],)).fetchone(); v["dropoff_text"] = o["dropoff_text"]; v["dropoff_lat"], v["dropoff_lng"] = o["dropoff_lat"], o["dropoff_lng"]; v["customer"] = {"name": cu["name"], "phone": cu["phone"]} if cu else None
                else: v["dropoff_text"] = None
                out.append(v)
            return ok(out)
        m = re.fullmatch(r"/api/cart/courier/(\d+)/(accept|reject|fare|release|advance|handover|counter/accept|counter/decline)", path)
        m2 = re.fullmatch(r"/api/cart/courier/(\d+)/stops/(\d+)/picked", path)
        m3 = re.fullmatch(r"/api/cart/courier/(\d+)/rx-stops/(\d+)/picked", path)
        m4 = re.fullmatch(r"/api/cart/courier/(\d+)/product-stops/(\d+)/picked", path)
        if not (m or m2 or m3 or m4) or method != "POST": return False
        # مراجعة 8 ديسمبر 2026: فلاج الوحدة (cart_rx_enabled/products_enabled) بيتطبق
        # وقت الإضافة بس. محطة موجودة على طلب مفتوح لازم المندوب يقدر يستلمها مهما
        # كان الفلاج — وإلا الطلب يعلق للأبد و«في الطريق للعميل» يفضل 409.
        oid = int((m or m2 or m3 or m4)[1]); d = h.body(); c.commit(); _expire_counters(c, now); c.commit(); c.execute("BEGIN IMMEDIATE")
        try:
            if m and m[2] == "accept":
                if not cr["is_available"]: c.rollback(); return err(403, "استقبال الطلبات متوقف، فعّله الأول")  # النبضة اتشالت (قرار 7 ديسمبر)؛ اختيار «استقبال الطلبات» باقي
                o = c.execute("SELECT * FROM cart_orders WHERE id=?", (oid,)).fetchone()
                if not o: c.rollback(); return err(404, "غير موجود")
                if o["customer_id"] == u["id"]: c.rollback(); return err(403, "لا يمكنك قبول طلب أنشأته بنفسك")
                if c.execute("SELECT 1 FROM cart_offers WHERE cart_order_id=? AND courier_id=? AND status='rejected'", (oid, u["id"])).fetchone(): c.rollback(); return err(409, "رفض العميل أجرتك على هذا الطلب سابقًا")
                wf = _H.get("wallet_free"); free = wf(c, u["id"])[1] if wf else None
                if free is not None and free < o["commission"]: c.rollback(); return err(402, "رصيدك غير كافٍ لقبول هذا الطلب")  # نفس حاجز الطلب العادي
                # حماية من حلقة accept/release: بعد ما المندوب يتخلى عن الطلب مايقبلوش تاني إلا بعد RELEASE_COOLDOWN ثانية
                last_rel = c.execute("SELECT MAX(at) FROM cart_events WHERE cart_order_id=? AND actor_id=? AND event='released'", (oid, u["id"])).fetchone()[0]
                if last_rel and now - last_rel < RELEASE_COOLDOWN:
                    c.rollback(); return err(429, "تخليت عن الطلب ده قبل لحظات — جرّبه تاني بعد دقيقة")
                first_accept = not c.execute("SELECT 1 FROM cart_events WHERE cart_order_id=? AND actor_id=? AND event='accepted'", (oid, u["id"])).fetchone()  # أول قبول للمندوب على الطلب ده
                n = c.execute("UPDATE cart_orders SET status='assigned',courier_id=?,fare_status='draft',updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL AND (region_id IN " + _H["cover"] + " OR region_id IN " + _H["cover_rev"] + ")", (u["id"], now, oid, cr["region_id"], cr["region_id"])).rowcount
                if not n: c.rollback(); return err(409, "الطلب لم يعد متاحًا")
                c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?,'accepted',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='accepted',at=excluded.at", (oid, u["id"], now))
                _ev(c, oid, u["id"], "accepted"); audit("cart.accept", str(oid)); _push_stop(oid)
                if first_accept: _note(c, o["customer_id"], "cart.accepted", "مندوب قبل طلبك وهيقترح الأجرة", None, "orders", oid)  # إشعار مرة واحدة لكل (طلب، مندوب)
                c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid)
                return ok({"ok": True, "fare_status": "draft", "reference_fee": o["fee"]})
            if m and m[2] == "reject":
                # قرار المالك (7 ديسمبر 2026): نفس منطق رفض التوصيل بالحرف — تسجيل rejected للمندوب في cart_offers وبس،
                # من غير أي تغيير في حالة الطلب ولا الأجرة ولا الحالات؛ الطلب يفضل searching لبقية المناديب ويختفي من قايمة اللي رفضه.
                if not c.execute("SELECT 1 FROM cart_orders WHERE id=? AND status='searching'", (oid,)).fetchone(): c.rollback(); return err(409, "الطلب لم يعد متاحًا")
                c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?,'rejected',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='rejected',at=excluded.at", (oid, u["id"], now))
                _H["audit"](c, u["id"], "cart.reject", str(oid)); c.commit(); return ok({"ok": True})
            o = c.execute("SELECT * FROM cart_orders WHERE id=? AND courier_id=?", (oid, u["id"])).fetchone()
            if not o: c.rollback(); return err(404, "غير موجود")
            if m2 or m3 or m4:
                stid = int((m2 or m3 or m4)[2]); tbl = "cart_stops" if m2 else ("cart_rx_stops" if m3 else "cart_product_stops")
                if o["fare_status"] != "approved" or o["status"] not in ("assigned", "collecting"): c.rollback(); return err(409, "لا يمكن الاستلام قبل موافقة العميل على الأجرة")
                if not c.execute("UPDATE " + tbl + " SET stop_status='picked',picked_at=? WHERE id=? AND cart_order_id=? AND stop_status IN ('new','accepted','ready')", (now, stid, oid)).rowcount: c.rollback(); return err(409, "لا يمكن تعليم الاستلام في حالة المحطة الحالية")
                c.execute("UPDATE cart_orders SET status='collecting',updated_at=? WHERE id=? AND status='assigned'", (now, oid)); _ev(c, oid, u["id"], "stop_picked", {"stop_id": stid, "stop_type": "shop" if m2 else ("pharmacy" if m3 else "pharmacy_product")})
                _note(c, o["customer_id"], "cart.picked", "المندوب استلم جزء من طلبك", None, "orders", oid); c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid); return ok({"stop_status": "picked"})
            act = m[2]
            if act == "counter/accept" or act == "counter/decline":
                # رد المندوب على قاومة العميل (قرار المالك 14:14): قبول = الأجرة الجديدة معتمدة؛ اعتذار = نفس منطق رفض الأجرة.
                ctr = c.execute("SELECT * FROM fare_counters WHERE kind='cart' AND order_id=? AND courier_id=? AND status='pending'", (oid, u["id"])).fetchone()
                if not ctr:
                    c.rollback()
                    if o["fare_status"] == "approved": return err(409, "العميل وافق على الأجرة الأصلية (%s ج)، فالقاومة اتقفلت؛ حدّث الصفحة" % (("%.2f" % float(o["fee"] or 0)).rstrip("0").rstrip(".")))  # بلاغ QA: الرسالة القديمة «لا توجد قاومة مفتوحة» ما كانتش بتقول السبب
                    return err(404, "لا توجد قاومة مفتوحة")
                if o["status"] != "assigned": c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                if act == "counter/accept":
                    comm = _H["commission_for"](c, ctr["amount"], o["comm_type"], o["comm_value"])
                    wf = _H.get("wallet_free"); free = wf(c, u["id"])[1] if wf else None
                    if free is not None and free + o["commission"] < comm: c.rollback(); return err(402, "رصيدك غير كافٍ لعمولة هذه الأجرة (العمولة %s ج)" % comm)  # عمولة الطلب الحالية محجوزة، فنضيفها قبل المقارنة
                    if not c.execute("UPDATE cart_orders SET fee=?,commission=?,fare_status='approved',updated_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status='proposed'", (ctr["amount"], comm, now, oid, u["id"])).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                    c.execute("UPDATE fare_counters SET status='accepted' WHERE id=?", (ctr["id"],))
                    _ev(c, oid, u["id"], "fare_counter_accepted", {"fee": ctr["amount"]}); audit("cart.fare_counter_accept", str(oid), {"fee": ctr["amount"]})
                    _note(c, o["customer_id"], "cart.fare_approved", "المندوب قبل قاومتك على الأجرة", None, "orders", oid); c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid); return ok({"fare_status": "approved", "fee": ctr["amount"]})
                c.execute("UPDATE fare_counters SET status='declined' WHERE id=?", (ctr["id"],))
                cid = o["courier_id"]
                ref = _H["region_fee"](c, o["region_id"])
                c.execute("UPDATE cart_orders SET status='searching',courier_id=NULL,fare_status='none',fee=?,updated_at=?,search_started_at=? WHERE id=?", (ref["fee"] if ref else o["fee"], now, now, oid))
                c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?, 'rejected',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='rejected',at=excluded.at", (oid, cid, now))
                _ev(c, oid, u["id"], "fare_counter_declined", {"amount": ctr["amount"], "courier_id": cid}); audit("cart.fare_counter_decline", str(oid), {"amount": ctr["amount"], "courier_id": cid})
                _note(c, o["customer_id"], "cart.fare_rejected", "المندوب اعتذر عن القاومة", "نجهز لك مندوبًا آخر", "orders", oid)
                targets = _courier_targets(c, oid); c.commit(); _push_new(oid); _push([o["customer_id"]], "cart_update", "/", oid=oid); return ok({"status": "searching"})
            if act == "fare":
                try: fee = round(float(d.get("fee")), 2)
                except (TypeError, ValueError): c.rollback(); return err(400, "أجرة غير صالحة")
                if not math.isfinite(fee): c.rollback(); return err(400, "أجرة غير صالحة")
                if o["status"] != "assigned" or o["fare_status"] not in ("draft", "proposed"): c.rollback(); return err(409, "لا يمكن تعديل الأجرة في الحالة الحالية")
                if not 0 < fee <= 100000: c.rollback(); return err(400, "أجرة غير صالحة")
                comm = _H["commission_for"](c, fee, o["comm_type"], o["comm_value"])
                wf = _H.get("wallet_free"); free = wf(c, u["id"])[1] if wf else None
                if free is not None and free + o["commission"] < comm:  # عمولة الطلب الحالية محجوزة، فنضيفها قبل المقارنة زي الطلب العادي
                    if o["fare_status"] == "proposed":
                        c.rollback(); return err(402, "رصيدك غير كافٍ لعمولة هذه الأجرة الجديدة؛ أجرتك السابقة ما زالت قائمة عند العميل")
                    # أول أجرة (draft) مرفوضة للرصيد: الطلب ما يفضلش مسند له بلا أجرة — يتحرر ويرجع للبحث وما يتعرضش عليه تاني
                    ref = _H["region_fee"](c, o["region_id"])
                    c.execute("UPDATE cart_orders SET status='searching',courier_id=NULL,fare_status='none',fee=?,updated_at=?,search_started_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status='draft'", (ref["fee"] if ref else o["fee"], now, now, oid, u["id"]))
                    c.execute("INSERT INTO cart_offers(cart_order_id,courier_id,status,at) VALUES(?,?,'rejected',?) ON CONFLICT(cart_order_id,courier_id) DO UPDATE SET status='rejected',at=excluded.at", (oid, u["id"], now))
                    _ev(c, oid, u["id"], "fare_refused_balance", {"fee": fee, "commission": comm}); audit("cart.fare_refused_balance", str(oid), {"fee": fee, "commission": comm})
                    _note(c, o["customer_id"], "cart.fare_released", "المندوب اعتذر — نجهز لك مندوبًا آخر", None, "orders", oid)
                    targets = _courier_targets(c, oid); c.commit(); _push_new(oid); _push([o["customer_id"]], "cart_update", "/", oid=oid)
                    return err(402, "رصيدك غير كافٍ لعمولة هذه الأجرة (العمولة %s ج). تم تحرير الطلب وعاد للبحث عن مندوب آخر" % comm)
                if not c.execute("UPDATE cart_orders SET fee=?,commission=?,fare_status='proposed',updated_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status IN ('draft','proposed')", (fee, comm, now, oid, u["id"])).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                _ev(c, oid, u["id"], "fare_proposed", {"fee": fee}); audit("cart.fare_propose", str(oid), {"fee": fee}); _note(c, o["customer_id"], "cart.fare", "المندوب اقترح أجرة التوصيل", "راجعها ووافق أو ارفض", "orders", oid); c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid); return ok({"fee": fee, "fare_status": "proposed"})
            if act == "release":
                if o["status"] != "assigned" or _picked_any(c, oid): c.rollback(); return err(409, "لا يمكن التخلي عن الطلب بعد الاستلام")
                # 11 ديسمبر 2026 (بند ٢٠): القاومة المعلّقة بتتقفل مع الطلب اللي المندوب سابه. كانت بتفضل
                # pending، والفهرس الفريد (قاومة واحدة لكل طلب) كان بيرفض قاومة العميل مع المندوب اللي بعده
                # بـ409 بلا مخرج غير الانتظار. إغلاق القاومة بس — حساب الأجرة ما اتلمسش.
                c.execute("UPDATE fare_counters SET status='declined' WHERE kind='cart' AND order_id=? AND courier_id=? AND status='pending'", (oid, u["id"]))
                ref = _H["region_fee"](c, o["region_id"])
                c.execute("UPDATE cart_orders SET status='searching',courier_id=NULL,fare_status='none',fee=?,updated_at=?,search_started_at=? WHERE id=?", (ref["fee"] if ref else o["fee"], now, now, oid))
                c.execute("DELETE FROM cart_offers WHERE cart_order_id=? AND status!='rejected'", (oid,)); _ev(c, oid, u["id"], "released")
                targets = _courier_targets(c, oid); c.commit(); _push_new(oid); return ok({"status": "searching"})
            live = c.execute("SELECT (SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=? AND stop_status IN ('new','accepted','ready'))+(SELECT COUNT(*) FROM cart_rx_stops WHERE cart_order_id=? AND stop_status IN ('new','accepted','ready'))+(SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=? AND stop_status IN ('new','accepted','ready'))", (oid, oid, oid)).fetchone()[0]
            if act == "advance":
                to = d.get("to")
                if o["fare_status"] != "approved": c.rollback(); return err(409, "لا يمكن بدء التوصيل قبل موافقة العميل على الأجرة")
                ok_from = {"heading_customer": ("collecting",), "arrived": ("heading_customer",)}.get(to)
                if not ok_from or o["status"] not in ok_from: c.rollback(); return err(409, "انتقال غير مسموح")
                if to == "heading_customer" and live: c.rollback(); return err(409, "لسه فيه محطات ما اتستلمتش")
                if to == "heading_customer" and not _picked_any(c, oid): c.rollback(); return err(409, "لا توجد محطة مستلمة")
                if not c.execute("UPDATE cart_orders SET status=?,updated_at=? WHERE id=? AND courier_id=? AND status=?", (to, now, oid, u["id"], o["status"])).rowcount: c.rollback(); return err(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                _ev(c, oid, u["id"], to); _note(c, o["customer_id"], "cart." + to, "المندوب في الطريق إليك" if to == "heading_customer" else "المندوب وصل إلى عنوانك", None, "orders", oid); c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid); return ok({"status": to})
            # handover: كود التسليم (بحد محاولات زي الطلب العادي)
            if o["status"] != "arrived": c.rollback(); return err(409, "الطلب ليس في مرحلة التسليم")
            key = "cartotp|%d" % oid
            if _H["throttled"](c, key, 5, 900): c.rollback(); return err(429, "محاولات كثيرة، اطلب من العميل مراجعة الكود")
            if not secrets.compare_digest(str(d.get("code", "")).strip(), o["delivery_code"]): _H["note_fail"](c, key); return err(403, "رمز التسليم غير صحيح")
            # عمولة السلة: شبكة أمان للتسليم — الرصيد كان مغطي العمولة عند القبول لكن ممكن يكون اتصرف قبل التسليم.
            # القرار: نسجّل الدين صراحةً (خصم العمولة كاملة زي العادي + حدث + تدقيق + إشعار للمندوب + debt في الرد) بدل ما الرصيد ينزل بالسالب في صمت.
            # ليه مش بنرفض التسليم: العميل استلم الطلب فعلًا والكود صح، فالرفض بيحبس الطلب للأبد ويعاقب العميل على قرار المالك بالحاجز.
            # الحساب قبل تحويل الطلب لـcompleted: وقتها عمولته لسه محجوزة في wallet_free، فنرجّعها للمقارنة.
            debt = 0.0
            if o["commission"] > 0:
                wf = _H.get("wallet_free")
                if wf:
                    bal, free = wf(c, u["id"])
                    avail = free + o["commission"]
                    if avail < o["commission"]: debt = round(o["commission"] - avail, 2)
            if not c.execute("UPDATE cart_orders SET status='completed',updated_at=? WHERE id=? AND courier_id=? AND status='arrived'", (now, oid, u["id"])).rowcount: c.rollback(); return err(409, "تم إغلاق الطلب")
            if o["commission"] > 0:
                c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (u["id"], "commission", -o["commission"], "cart_order", oid, now))
                if debt > 0:
                    _f = lambda v: ("%.2f" % v).rstrip("0").rstrip(".")
                    _ev(c, oid, u["id"], "commission_debt", {"commission": o["commission"], "shortfall": debt})
                    audit("cart.commission_debt", str(oid), {"commission": o["commission"], "shortfall": debt})
                    _note(c, u["id"], "cart.commission_debt", "عمولة الطلب مش مغطاة برصيدك", "تم خصم %s ج عمولة وناقص %s ج. اشحن المحفظة قبل طلبات جديدة." % (_f(o["commission"]), _f(debt)), "courier", oid)
            _ev(c, oid, u["id"], "completed"); audit("cart.complete", str(oid), {"commission": o["commission"]}); _note(c, o["customer_id"], "cart.completed", "اكتمل طلبك", None, "orders", oid); c.commit(); _push([o["customer_id"]], "cart_update", "/", oid=oid)
            return ok({"status": "completed", "debt": debt})
        except BaseException:
            if c.in_transaction: c.rollback()
            raise
    return False
