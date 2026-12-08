"""إشعارات لوحة الإدارة: طلب دليفري/سلة جديد وروشتة جديدة (طلب المالك 6 ديسمبر 2026).
مفيش جدول جديد: القراءة مباشرة من الجداول المصدر (delivery_orders / cart_orders / prescriptions)،
وحالة «مقروء» مؤشر واحد لكل مستخدم في settings تحت مفتاح admin_notif_seen:<uid> — صف إعدادات فقط، بدون أي تغيير على الجداول.
الموظف يشوف بس اللي منحه بيسمحله: أحداث الطلبات تحت تبويب orders، والروشتات تحت تبويب rx.

«محتاج تدخل» (طلب طارق 8 ديسمبر 2026): الحكم على الروشتة من حالة البحث الحقيقية (rx.rx_attention:
ردود/حجز/عروض/مهلة/اعتماد إداري) مش من prescriptions.status لوحده — عشان الحالة اللي صيدلية ردت عليها
أو البحث فيها خلص ما تتعلّمش «محتاجة تدخل» وهي منتهية. وسطر كل صيدلية بقى فيه مكانها وحالة البحث عندها
وشكل ردها (كامل/جزئي/رفض) وعدد الأصناف — من rx.monitor_row (قراءة فقط).
"""
import time
import staffperms

SEEN_KEY = "admin_notif_seen:%d"

def _seen(c, uid):
    r = c.execute("SELECT value FROM settings WHERE key=?", (SEEN_KEY % uid,)).fetchone()
    try: return int(r[0]) if r else 0
    except (TypeError, ValueError): return 0

def mark_read(c, uid, now=None):
    now = int(now or time.time())
    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (SEEN_KEY % uid, str(now)))
    return now

def _can(c, u, key):
    if u["role"] == "admin": return True
    if u["role"] != "staff": return False
    try: return bool(staffperms.effective(c, u["id"]).get(key, {}).get("read"))
    except Exception: return False

STUCK_ORDER_MIN = 15      # طلب من غير مندوب: بعد كده «محتاج تدخل»
STUCK_RX_MIN = 20         # روشتة من غير رد صيدلية: بعد كده «محتاج تدخل»
STUCK_CONFIRM_MIN = 120   # طلب مستني تأكيد العميل: بعد ساعتين

def _mins(now, at):
    try: return max(0, int((now - int(at or 0)) / 60))
    except (TypeError, ValueError): return 0

def _shop_names(c, cart_id):
    try:
        rows = c.execute("SELECT GROUP_CONCAT(DISTINCT s.name_ar) n FROM cart_items i JOIN shops s ON s.id=i.source_id WHERE i.cart_id=? AND i.kind='shop'", (cart_id,)).fetchone()
        return (rows["n"] or "") if rows else ""
    except Exception: return ""

def _cart_live_stops(c, cart_id):
    """عدد محطات الطلب اللي لسه ممكن تتجمع (غير معتذرة). صفر = الطلب مستحيل يتنفّذ، فمش «محتاج تدخل»."""
    n = 0
    for sql in ("SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=? AND stop_status!='rejected'",
                "SELECT COUNT(*) FROM cart_rx_stops WHERE cart_order_id=? AND stop_status!='rejected'",
                "SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=? AND stop_status!='rejected'"):
        try: n += c.execute(sql, (cart_id,)).fetchone()[0]
        except Exception: pass  # جدول مش موجود على نسخة قديمة
    return n

RX_TIMEOUT_MIN = 30  # مهلة البحث الكلية الافتراضية لو الإعداد مش موجود

def _rx_timeout(c):
    try:
        r = c.execute("SELECT value FROM settings WHERE key='rx_total_timeout_minutes'").fetchone()
        return float(r[0]) if r else RX_TIMEOUT_MIN
    except Exception: return RX_TIMEOUT_MIN

def _rx_attention(c, rid, now):
    """حالة «محتاج تدخل» للروشتة من منطق الروشتات نفسه (rx.rx_attention). لو الموديول مش متاح: لا ادعاء."""
    try:
        import rx as _rx
        return _rx.rx_attention(c, rid, now)
    except Exception:
        return {"needs": None, "key": None, "search_state": None}

def rx_pharmacies(c, pid, created, now):
    """لكل صيدلية اتبعتتلها الروشتة: حالتها (رد / سكت / رفض / انتهت المهلة) ووقت آخر حدث،
    وكمان مكانها (المنطقة)، وحالتها في البحث (معروض عليها/حاجزة/اعتذرت/اتسحبت...)، وشكل ردها
    (كامل/جزئي/رفض + كام صنف متاح من الإجمالي + السعر + اعتماد الإدارة) من rx.monitor_row.
    المتاح: prescription_access.sent_at (وقت الإرسال لكل صيدلية؛ الصفوف القديمة = created_at بتاع الروشتة)، rx_seen.seen_at،
    prescription_responses (status/review/updated_at)، rx_claims (expires_at/status)."""
    out = []
    try:
        rows = c.execute("SELECT a.provider_id,COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,a.sent_at,s.seen_at,x.status resp_status,x.review,x.updated_at resp_at,"
                         "cl.status claim_status,cl.expires_at "
                         "FROM prescription_access a JOIN providers p ON p.user_id=a.provider_id "
                         "LEFT JOIN rx_seen s ON s.prescription_id=a.prescription_id AND s.provider_id=a.provider_id "
                         "LEFT JOIN prescription_responses x ON x.prescription_id=a.prescription_id AND x.provider_id=a.provider_id "
                         "LEFT JOIN rx_claims cl ON cl.prescription_id=a.prescription_id AND cl.provider_id=a.provider_id "
                         "WHERE a.prescription_id=? ORDER BY p.name_ar", (pid,)).fetchall()
    except Exception: return out
    detail = {}
    try:
        import rx as _rx
        _m = _rx.monitor_row(c, pid, now) or {}
        detail = {int(x["provider_id"]): x for x in (_m.get("pharmacies") or [])}
    except Exception:
        detail = {}
    deadline = int(created or 0) + int(_rx_timeout(c) * 60)
    for r in rows:
        at = r["resp_at"] or r["seen_at"] or r["sent_at"] or created
        if r["resp_status"] == "unavailable": st = "رفض"
        elif r["resp_status"] in ("available", "needs_confirmation"): st = "رد" + (" (بانتظار اعتماد الإدارة)" if r["review"] == "pending" else "")
        elif r["claim_status"] == "expired" or (deadline and now > deadline): st = "انتهت المهلة"
        elif r["seen_at"]: st = "اطّلعت، بلا رد"
        else: st = "سكت"
        d = detail.get(int(r["provider_id"])) or {}
        out.append({"pharmacy": r["pharmacy"], "provider_id": r["provider_id"], "state": st, "at": at,
                    "sent_at": r["sent_at"] or created,
                    "region": d.get("region") or "", "pool": d.get("state") or "",
                    "reserved_until": d.get("reserved_until"), "reply": d.get("reply")})
    return out

def rx_files(c, pid, main_file):
    """مرفقات الروشتة: الملف الأساسي + rx_images. بيرجّع [{id,mime,size}] + مؤشر فرز (مش حكم آلي)."""
    out = []
    try:
        ids = set()
        if main_file: ids.add(int(main_file))
        for r in c.execute("SELECT file_id FROM rx_images WHERE prescription_id=?", (pid,)): ids.add(int(r[0]))
        for fid in ids:
            f = c.execute("SELECT id,mime,size FROM files WHERE id=?", (fid,)).fetchone()
            if f: out.append({"id": f["id"], "mime": f["mime"] or "", "size": f["size"] or 0})
    except Exception: return out, ""
    flag = ""
    if not out: flag = "مفيش مرفق خالص"
    elif any(not str(x["mime"]).startswith("image/") for x in out): flag = "فيه مرفق مش صورة (%s)" % ", ".join(sorted({x["mime"] or "نوع غير معروف" for x in out if not str(x["mime"]).startswith("image/")}))
    elif all(x["size"] < 8000 for x in out): flag = "حجم المرفق صغير جدًا (%d بايت)" % min(x["size"] for x in out)
    elif len(out) > 3: flag = "أكتر من 3 مرفقات"
    return out, flag

def feed(c, u, limit=30):
    limit = max(1, min(int(limit or 30), 100))
    seen = _seen(c, u["id"]); now = int(time.time())
    items = []
    if _can(c, u, "orders"):
        for r in c.execute("SELECT o.id,o.created_at,o.status,o.fee,o.customer_id,COALESCE(NULLIF(o.pickup_text,''),'') shop,COALESCE(NULLIF(u.name,''),'') customer,"
                           "COALESCE(NULLIF(r.name_ar,''),'') region "
                           "FROM delivery_orders o LEFT JOIN users u ON u.id=o.customer_id LEFT JOIN regions r ON r.id=o.region_id "
                           "ORDER BY o.created_at DESC, o.id DESC LIMIT 200"):
            mins = _mins(now, r["created_at"]); need = None
            if r["status"] == "searching" and mins >= STUCK_ORDER_MIN: need = "من غير مندوب من %d دقيقة" % mins
            elif r["status"] == "disputed": need = "عليه اعتراض"
            elif r["status"] == "awaiting_confirmation" and mins >= STUCK_CONFIRM_MIN: need = "مستني تأكيد العميل من %d دقيقة" % mins
            items.append({"kind": "delivery", "id": r["id"], "at": r["created_at"], "status": r["status"], "party": r["shop"],
                          "title": "طلب دليفري #%d" % r["id"], "customer": r["customer"], "region": r["region"],
                          "amount": r["fee"], "tab": "orders", "minutes": mins, "needs": need})
        for r in c.execute("SELECT o.id,o.created_at,o.status,o.fee,o.items_total,COALESCE(NULLIF(u.name,''),'') customer,"
                           "COALESCE(NULLIF(r.name_ar,''),'') region "
                           "FROM cart_orders o LEFT JOIN users u ON u.id=o.customer_id LEFT JOIN regions r ON r.id=o.region_id "
                           "ORDER BY o.created_at DESC, o.id DESC LIMIT 200"):
            mins = _mins(now, r["created_at"]); need = None
            if r["status"] in ("new", "searching") and mins >= STUCK_ORDER_MIN:
                # محطات الطلب كلها معتذرة = مفيش حاجة تتجمع، فمش «محتاج تدخل» — الحالة بتتقفل مش بتستني مندوب
                if _cart_live_stops(c, r["id"]): need = "من غير مندوب من %d دقيقة" % mins
            items.append({"kind": "cart", "id": r["id"], "at": r["created_at"], "status": r["status"], "party": _shop_names(c, r["id"]),
                          "title": "طلب سلة #%d" % r["id"], "customer": r["customer"], "region": r["region"],
                          "amount": r["items_total"] if r["items_total"] is not None else r["fee"], "tab": "orders",
                          "minutes": mins, "needs": need})
    if _can(c, u, "rx"):
        for r in c.execute("SELECT p.id,p.created_at,p.status,p.kind,p.file_id,COALESCE(NULLIF(u.name,''),'') customer,"
                           "COALESCE(NULLIF(r.name_ar,''),'') region,"
                           "(SELECT COUNT(*) FROM prescription_access a WHERE a.prescription_id=p.id) sent_to "
                           "FROM prescriptions p LEFT JOIN users u ON u.id=p.customer_id LEFT JOIN regions r ON r.id=p.region_id "
                           "WHERE p.archived_at IS NULL "
                           "ORDER BY p.created_at DESC, p.id DESC LIMIT 200"):
            mins = _mins(now, r["created_at"])
            att = _rx_attention(c, r["id"], now)
            items.append({"kind": "rx", "id": r["id"], "at": r["created_at"], "status": r["status"], "party": "",
                          "title": "روشتة #%d" % r["id"], "customer": r["customer"], "region": r["region"],
                          "amount": None, "sent_to": r["sent_to"], "tab": "rx", "minutes": mins,
                          "needs": att.get("needs"), "needs_key": att.get("key"), "search_state": att.get("search_state"),
                          "pharmacies": [], "files": [], "flag": "", "_file_id": r["file_id"]})
    items.sort(key=lambda x: (x["at"] or 0, x["id"]), reverse=True)
    page = items[:limit]
    # تفاصيل الصيدليات والمرفقات للصفحة المعروضة بس — مش لكل الـ200 صف
    for it in page:
        if it["kind"] != "rx": continue
        phs = rx_pharmacies(c, it["id"], it["at"], now)
        it["pharmacies"] = phs
        it["party"] = "، ".join(x["pharmacy"] for x in phs)
        it["files"], it["flag"] = rx_files(c, it["id"], it.pop("_file_id", None))
    for it in page: it.pop("_file_id", None)
    unread = sum(1 for i in items if (i["at"] or 0) > seen)
    return {"unread": unread, "needs": sum(1 for i in items if i.get("needs")), "items": page, "seen_at": seen, "total": len(items), "at": now}
