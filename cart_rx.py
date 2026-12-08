# لاقينو: ردّ الصيدلية داخل السلة متعددة المحلات (cart.py). وحدة إضافية: لا تلمس rx.py (توزيع الروشتات/بوابة التوصيل) ولا delivery_orders ولا كود التسليم.
# الفلاج settings.cart_rx_enabled (مطفي افتراضيًا) فوق cart_enabled: بيتطبق وقت الإضافة بس —
# مطفي = POST /api/cart/rx-reply بيرجع 404، لكن محطة موجودة على طلب مفتوح بتتقبل/تتجهز/تعتذر،
# والشيل من السلّة (/rx-reply/remove) وقايمة /api/cart/provider/* شغالين، وعرض السلّة بيوري الرد
# الموجود. والـcheckout بيرفض بـ409 واضح بدل ما يتجاهله ويمسح (مراجعة 8 ديسمبر 2026).
# كاش فقط: لا محفظة للعميل ولا للصيدلية. العمولة والأجرة وكود التسليم كلها من مسار cart.py الحالي بلا أي تغيير.
# السعر والبنود دايمًا من السيرفر (rx_quote_items عبر rx.customer_quotes = اللي العميل شايفه فعلًا)، العميل يبعت prescription_id + provider_id فقط.
# المسارات:
#   عميل:   POST /api/cart/rx-reply {prescription_id, provider_id} | POST /api/cart/rx-reply/remove {prescription_id, provider_id}
#   صيدلية: GET /api/cart/provider/stops | POST /api/cart/provider/stops/<stop_id>/(accept|ready|reject)
#   مندوب:  POST /api/cart/courier/<order_id>/rx-stops/<stop_id>/picked   (في cart.py)
#   إدارة:  GET|POST /api/admin/cart/rx {enabled}
import re, json, time
MAX_RX_REPLIES = 10
SCHEMA = """
CREATE TABLE IF NOT EXISTS cart_rx_items(cart_id INTEGER NOT NULL REFERENCES carts(id) ON DELETE CASCADE, prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id),
 quoted_total REAL NOT NULL, complete INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, PRIMARY KEY(cart_id,prescription_id,provider_id));
CREATE TABLE IF NOT EXISTS cart_rx_stops(id INTEGER PRIMARY KEY, cart_order_id INTEGER NOT NULL REFERENCES cart_orders(id), seq INTEGER NOT NULL, provider_id INTEGER NOT NULL REFERENCES providers(user_id),
 prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), parent_prescription_id INTEGER, items_json TEXT NOT NULL, items_total REAL NOT NULL, note TEXT,
 stop_status TEXT NOT NULL DEFAULT 'new' CHECK(stop_status IN('new','accepted','ready','picked','rejected')), reject_reason TEXT, accepted_at INTEGER, ready_at INTEGER, picked_at INTEGER, created_at INTEGER NOT NULL, UNIQUE(cart_order_id,seq));
CREATE INDEX IF NOT EXISTS ix_cart_rx_stops_provider ON cart_rx_stops(provider_id,stop_status);
CREATE INDEX IF NOT EXISTS ix_cart_rx_stops_rx ON cart_rx_stops(prescription_id,provider_id);
"""


def install(c):
    c.executescript(SCHEMA); c.commit()


def enabled(c):
    import cart
    return cart.enabled(c) and str(cart._g(c, "cart_rx_enabled", "0")) == "1"


def build_stop(c, uid, rid, pid):
    """يبني محطة صيدلية من رد معتمد ظاهر للعميل. يرجع (dict, None) أو (None, (code, msg)). السعر من السيرفر فقط."""
    import rx
    r = c.execute("SELECT id,status FROM prescriptions WHERE id=? AND customer_id=?", (rid, uid)).fetchone()
    if not r: return None, (404, "الروشتة غير موجودة")
    if r["status"] == "closed": return None, (409, "الروشتة مغلقة")
    pv = c.execute("SELECT user_id,name_ar,name_en,address,region_id,lat,lng FROM providers WHERE user_id=? AND status='approved'", (pid,)).fetchone()
    if not pv: return None, (404, "الصيدلية غير موجودة")
    q = next((d for d in rx.customer_quotes(c, rid) if int(d["provider_id"]) == pid), None)
    if not q: return None, (409, "رد الصيدلية غير ظاهر أو غير معتمد")
    if not q.get("fresh"): return None, (409, "السعر ده قديم. افتح الروشتة وحدّث الرد من الصيدلية قبل ما تضيفه للسلة.")  # مراجعة كريم 4:31: رد أقدم من stock_fresh_hours ميتدفعش — بوابة التوصيل بترفضه
    if q.get("delivery_order_id"): return None, (409, "الرد ده ليه طلب توصيل قائم بالفعل")
    if q["status"] != "available" and not q["partial"]: return None, (409, "الصيدلية ما أكدتش أي صنف متاح")
    lines = []
    for i in c.execute("SELECT i.line_no,i.name,i.qty,i.unit_price,COALESCE(s.item_status,CASE WHEN i.available=1 THEN 'available' ELSE 'unavailable' END) st FROM rx_quote_items i LEFT JOIN rx_quote_item_status s USING(prescription_id,provider_id,line_no) WHERE i.prescription_id=? AND i.provider_id=? ORDER BY i.line_no", (rid, pid)):
        if i["st"] != "available": continue
        if i["unit_price"] is None or not 0 < float(i["unit_price"]) <= 1000000 or not 1 <= int(i["qty"]) <= 1000: return None, (409, "سعر أحد أصناف الصيدلية غير مكتمل")
        lines.append({"line_no": i["line_no"], "name": i["name"], "qty": int(i["qty"]), "price": round(float(i["unit_price"]), 2)})
    if not lines:
        p = q.get("price")
        if q["status"] != "available" or p is None or not 0 < float(p) <= 10000000: return None, (409, "الرد ما فيهوش بنود مسعّرة")
        lines = [{"line_no": 0, "name": "روشتة رقم %d" % rid, "qty": 1, "price": round(float(p), 2)}]
    total = round(sum(l["price"] * l["qty"] for l in lines), 2)
    par = c.execute("SELECT parent_prescription_id FROM rx_search_links WHERE child_prescription_id=?", (rid,)).fetchone()
    return {"provider_id": pid, "prescription_id": rid, "parent_prescription_id": par[0] if par else None, "pharmacy": pv["name_ar"], "pharmacy_en": pv["name_en"], "address": pv["address"], "region_id": pv["region_id"], "lines": lines, "total": total, "complete": q["status"] == "available"}, None


def rx_rows(c, cart_id):
    return c.execute("SELECT * FROM cart_rx_items WHERE cart_id=? ORDER BY created_at,prescription_id,provider_id", (cart_id,)).fetchall() if cart_id else []


def count_stops(c, cart_id):
    return c.execute("SELECT COUNT(*) FROM cart_rx_items WHERE cart_id=?", (cart_id,)).fetchone()[0] if cart_id else 0


def cart_view(c, uid, cart):
    """مجموعات الصيدليات في GET /api/cart (الأسعار الحالية من السيرفر + هل تغير السعر عن وقت الإضافة)."""
    out, grand = [], 0.0
    for row in rx_rows(c, cart["id"] if cart else None):
        s, e = build_stop(c, uid, row["prescription_id"], row["provider_id"])
        if not s:
            out.append({"prescription_id": row["prescription_id"], "provider_id": row["provider_id"], "orderable": False, "problem": e[1], "lines": [], "subtotal": 0}); continue
        out.append({"prescription_id": s["prescription_id"], "parent_prescription_id": s["parent_prescription_id"], "provider_id": s["provider_id"], "pharmacy_name": s["pharmacy"], "pharmacy_name_en": s["pharmacy_en"], "orderable": True, "complete": s["complete"],
                    "lines": s["lines"], "subtotal": s["total"], "price_changed": abs(s["total"] - row["quoted_total"]) > 0.001}); grand += s["total"]
    return out, round(grand, 2)


def checkout_stops(c, uid, cart):
    """داخل معاملة checkout: يعيد البناء من السيرفر ويرفض لو السعر اتغير. يرجع (قائمة, None) أو (None, (code,msg))."""
    stops = []
    for row in rx_rows(c, cart["id"] if cart else None):
        s, e = build_stop(c, uid, row["prescription_id"], row["provider_id"])
        if not s: return None, (409, "ردّ صيدلية في السلة لم يعد متاحًا: " + e[1])
        if abs(s["total"] - row["quoted_total"]) > 0.001:
            return None, (409, "سعر صيدلية «%s» اتغيّر، راجع السلة وأكّد الرد من جديد (أضفه تاني)" % s["pharmacy"])
        if c.execute("SELECT 1 FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.prescription_id=? AND s.provider_id=? AND s.stop_status!='rejected' AND o.status!='cancelled'", (s["prescription_id"], s["provider_id"])).fetchone():
            return None, (409, "الرد ده اتطلب قبل كده")
        stops.append(s)
    return stops, None


def admin(h, c, u, method, path, err, ok, audit):
    if path != "/api/admin/cart/rx" or method not in ("GET", "POST"): return None
    if not u: return err(401, "سجّل الدخول أولًا")
    if u["role"] not in ("admin", "staff") or (method == "POST" and u["role"] != "admin"): return err(403, "ليس لديك صلاحية")
    import cart
    if method == "POST":
        d = h.body()
        if not isinstance(d.get("enabled"), bool): return err(400, "قيمة التفعيل غير صالحة")
        c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("cart_rx_enabled", "1" if d["enabled"] else "0")); audit("settings.cart_rx", None, {"enabled": d["enabled"]}); c.commit()
    return ok({"enabled": str(cart._g(c, "cart_rx_enabled", "0")) == "1", "cart_enabled": cart.enabled(c)})


def handle(h, c, u, method, path, err, ok, audit, now, region_guard=None):
    """مسارات العميل والصيدلية. يرجع None لو المسار مش بتاعها."""
    import cart, cart_products
    mine = path in ("/api/cart/rx-reply", "/api/cart/rx-reply/remove") or path.startswith("/api/cart/provider/")
    if not mine: return None
    # مراجعة 8 ديسمبر 2026: الفلاج بيتطبق وقت الإضافة بس. الشيل من السلّة وقبول/
    # تجهيز/اعتذار الصيدلية على محطة موجودة شغالين مهما كان الفلاج.
    if path == "/api/cart/rx-reply" and not enabled(c): return err(404, "غير موجود")
    if path in ("/api/cart/rx-reply", "/api/cart/rx-reply/remove"):
        if method != "POST": return False
        d = h.body(); rid, pid = cart._int(d.get("prescription_id")), cart._int(d.get("provider_id"))
        if None in (rid, pid) or rid < 1 or pid < 1: return err(400, "بيانات الرد غير صالحة")
        cr = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
        if path.endswith("/remove"):
            if cr: c.execute("DELETE FROM cart_rx_items WHERE cart_id=? AND prescription_id=? AND provider_id=?", (cr["id"], rid, pid))
            if cr and not c.execute("SELECT 1 FROM cart_items WHERE cart_id=?", (cr["id"],)).fetchone() and not count_stops(c, cr["id"]): c.execute("UPDATE carts SET region_id=NULL WHERE id=?", (cr["id"],))
            c.commit(); return ok({"ok": True})
        s, e = build_stop(c, u["id"], rid, pid)
        if not s: return err(*e)
        # قرار 8 ديسمبر 2026: نفس حارس المنطقة على مسار الروشتة كمان. المسار ده كان بيفلت من الحارس
        # (كان على /cart/items و/cart/pharmacy-items بس)، فصيدلية في منطقة تانية كانت بتدخل السلة.
        if region_guard:
            _g = region_guard(s["region_id"], "الصيدلية")
            if _g: return _g
        if c.execute("SELECT 1 FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.prescription_id=? AND s.provider_id=? AND s.stop_status!='rejected' AND o.status!='cancelled'", (rid, pid)).fetchone(): return err(409, "الرد ده اتطلب قبل كده")
        if pid == u["id"]: return err(403, "لا يمكنك الطلب من صيدليتك")
        c.execute("INSERT OR IGNORE INTO carts(customer_id,region_id,updated_at) VALUES(?,?,?)", (u["id"], s["region_id"], now))
        cr = c.execute("SELECT * FROM carts WHERE customer_id=?", (u["id"],)).fetchone()
        have = {r[0] for r in c.execute("SELECT DISTINCT source_id FROM cart_items WHERE cart_id=? AND kind='shop'", (cr["id"],))}
        mine_rows = rx_rows(c, cr["id"]); exists = any(r["prescription_id"] == rid and r["provider_id"] == pid for r in mine_rows)
        if cr["region_id"] and (have or mine_rows or cart_products.count_stops(c, cr["id"])) and cr["region_id"] != s["region_id"]: return err(409, "كل محلات السلة لازم تكون في نفس المنطقة")
        if not exists:
            if len(have) + len(mine_rows) + cart_products.count_stops(c, cr["id"]) >= cart.max_stops(c): return err(409, "الحد الأقصى %d محلات في السلة" % cart.max_stops(c))
            if len(mine_rows) >= MAX_RX_REPLIES: return err(409, "الحد الأقصى %d ردود صيدليات في السلة" % MAX_RX_REPLIES)
            if any(r["prescription_id"] == rid and r["provider_id"] != pid and (r["complete"] or s["complete"]) for r in mine_rows): return err(409, "الروشتة دي فيها رد صيدلية تانية في السلة")
        c.execute("INSERT INTO cart_rx_items(cart_id,prescription_id,provider_id,quoted_total,complete,created_at) VALUES(?,?,?,?,?,?) ON CONFLICT(cart_id,prescription_id,provider_id) DO UPDATE SET quoted_total=excluded.quoted_total,complete=excluded.complete",
                  (cr["id"], rid, pid, s["total"], 1 if s["complete"] else 0, now))
        if not cr["region_id"]: c.execute("UPDATE carts SET region_id=? WHERE id=?", (s["region_id"], cr["id"]))
        c.execute("UPDATE carts SET updated_at=? WHERE id=?", (now, cr["id"])); c.commit()
        return ok({"ok": True, "pharmacy": s["pharmacy"], "subtotal": s["total"], "lines": s["lines"]})
    # ---- الصيدلية
    pv = c.execute("SELECT * FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()
    if not pv: return err(403, "حساب الصيدلية غير معتمد")
    if path == "/api/cart/provider/stops":
        if method != "GET": return False
        # مراجعة كريم 4:31: وقفات الطلب الملغي مبتظهرش في قايمة الصيدلية.
        # مراجعة 8 ديسمبر 2026 (ثقب محاسبي، نفس قاعدة المحل): المحطة اللي stop_status='picked'
        # معناها المندوب استلم بضاعة الصيدلية فعلًا — تفضل ظاهرة على الطلب الملغي بعلامة «ملغي»
        # بدل ما تختفي وتمسح سجل خروج البضاعة.
        rows = c.execute("SELECT s.*,o.status order_status,o.fare_status FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.provider_id=? AND (o.status!='cancelled' OR s.stop_status='picked') ORDER BY s.id DESC LIMIT 50", (u["id"],)).fetchall()
        return ok([{"stop_id": r["id"], "order_id": r["cart_order_id"], "prescription_id": r["prescription_id"], "status": r["stop_status"], "order_status": r["order_status"], "items": json.loads(r["items_json"]), "items_total": r["items_total"], "created_at": r["created_at"],
                    "multi": c.execute("SELECT (SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_rx_stops WHERE cart_order_id=?)+(SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=?)", (r["cart_order_id"], r["cart_order_id"], r["cart_order_id"])).fetchone()[0] > 1} for r in rows])
    m = re.fullmatch(r"/api/cart/provider/stops/(\d+)/(accept|ready|reject)", path)
    if not m or method != "POST": return False
    stid, act = int(m[1]), m[2]
    row = c.execute("SELECT s.*,o.customer_id,o.status order_status FROM cart_rx_stops s JOIN cart_orders o ON o.id=s.cart_order_id WHERE s.id=? AND s.provider_id=?", (stid, u["id"])).fetchone()
    if not row: return err(404, "غير موجود")
    if row["order_status"] not in ("searching", "assigned", "collecting"): return err(409, "الطلب لم يعد جاريًا")
    oid = row["cart_order_id"]; c.commit(); c.execute("BEGIN IMMEDIATE")
    try:
        if act == "reject":
            reason = str(h.body().get("reason", "")).strip()[:200] or "الصيدلية اعتذرت"
            if not cart._reject_stop(c, oid, stid, u["id"], reason, ("new", "accepted", "ready"), "cart_rx_stops"): c.rollback(); return err(409, "لا يمكن الاعتذار في الحالة الحالية (ربما استلمه المندوب)")
        elif act == "accept":
            if not c.execute("UPDATE cart_rx_stops SET stop_status='accepted',accepted_at=? WHERE id=? AND stop_status='new'", (now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن القبول في الحالة الحالية")
            cart._ev(c, oid, u["id"], "stop_accepted", {"stop_id": stid, "stop_type": "pharmacy"}); cart._note(c, row["customer_id"], "cart.stop_accepted", "صيدلية قبلت طلبك", None, "orders", oid)
        else:
            if not c.execute("UPDATE cart_rx_stops SET stop_status='ready',ready_at=?,accepted_at=COALESCE(accepted_at,?) WHERE id=? AND stop_status IN ('new','accepted')", (now, now, stid)).rowcount: c.rollback(); return err(409, "لا يمكن التعليم جاهز في الحالة الحالية")
            cart._ev(c, oid, u["id"], "stop_ready", {"stop_id": stid, "stop_type": "pharmacy"}); cart._note(c, row["customer_id"], "cart.stop_ready", "جزء من طلبك جاهز للاستلام من الصيدلية", None, "orders", oid)
        audit("cart.rx_stop_" + act, str(stid), {"order": oid}); c.commit()
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    return ok({"stop_status": c.execute("SELECT stop_status FROM cart_rx_stops WHERE id=?", (stid,)).fetchone()[0]})
