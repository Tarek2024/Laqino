"""إشعارات لوحة الإدارة: طلب دليفري/سلة جديد وروشتة جديدة (طلب المالك 6 ديسمبر 2026).
مفيش جدول جديد: القراءة مباشرة من الجداول المصدر (delivery_orders / cart_orders / prescriptions)،
وحالة «مقروء» مؤشر واحد لكل مستخدم في settings تحت مفتاح admin_notif_seen:<uid> — صف إعدادات فقط، بدون أي تغيير على الجداول.
الموظف يشوف بس اللي منحه بيسمحله: أحداث الطلبات تحت تبويب orders، والروشتات تحت تبويب rx.

«محتاج تدخل» (طلب طارق 8 ديسمبر 2026): الحكم على الروشتة من حالة البحث الحقيقية (rx.rx_attention:
ردود/حجز/عروض/مهلة/اعتماد إداري) مش من prescriptions.status لوحده — عشان الحالة اللي صيدلية ردت عليها
أو البحث فيها خلص ما تتعلّمش «محتاجة تدخل» وهي منتهية. وسطر كل صيدلية بقى فيه مكانها وحالة البحث عندها
وشكل ردها (كامل/جزئي/رفض) وعدد الأصناف — من rx.monitor_row (قراءة فقط).

دقة الأرقام (مراجعة 9 ديسمبر 2026):
- وقت التعيين = آخر حدث تعيين (MAX) مش أقدمه: طلب رجع للبحث واتعيّن تاني لازم يقول «من 5 دقايق» مش «من 120».
- «مستني تأكيد العميل» محسوبة من حدث awaiting_confirmation (أو updated_at) مش من بداية البحث.
- محطات السلة بترتيب seq الحقيقي (seq مشترك بين التلات جداول) مش بترتيب الجدول.
- اسم أي جهة: العربي الأول وبعده الإنجليزي (المحطات والصيدليات)، عشان ما تختفيش محطة مبلغها محسوب في الإجمالي.
- أجرة صفر معتمدة (طلب مندوب من مؤسسة) = «بلا أجرة داخل التطبيق» — بتتبعت fee=0 و fare_status=approved.
- عدّادات الفلاتر بتتحسب على نفس الصفوف اللي راجعة في نفس الرد وبنفس شرط الفلتر بالظبط، و«محتاج تدخل»
  في الهيدر = نفس رقم الحبة.
- الروشتات اللي هي محطات جوه طلب سلة (cart_rx_stops) ما تظهرش روشتة مستقلة — هي أصلًا في صف السلة.
- كل قسم بيقرأ أحدث 200 صف؛ لو وصل السقف، الرد بيقول truncated=True عشان الشاشة ما توعدش بدقة كاملة.
"""
import json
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

ROW_CAP = 200             # أقصى صفوف لكل قسم — لو اتقصّ، الرد بيقول truncated

def _mins(now, at):
    try: return max(0, int((now - int(at or 0)) / 60))
    except (TypeError, ValueError): return 0

def _shop_names(c, cart_id):
    """أسماء محطات طلب السلة من جداول المحطات نفسها (cart_stops / cart_rx_stops / cart_product_stops)
    بترتيب seq (seq مشترك بين التلات جداول، فالترتيب الحقيقي مش ترتيب الجدول).
    الاسم العربي الأول وبعده الإنجليزي: محطة اسمها العربي فاضي ما تختفيش من السطر بينما مبلغها محسوب في الإجمالي.
    التكرار بيتشال بمفتاح المحطة نفسها (الجدول + id الصف) مش بالاسم: محطتين لنفس المحل هما محطتين فعلًا
    والإجمالي بيعدّهم الاتنين، فالسطر لازم يعدّهم كمان."""
    rows = []
    for ti, sql in enumerate((
            "SELECT s.id sid,s.seq seq,COALESCE(NULLIF(sh.name_ar,''),NULLIF(sh.name_en,''),'') n FROM cart_stops s JOIN shops sh ON sh.id=s.shop_id WHERE s.cart_order_id=?",
            "SELECT s.id sid,s.seq seq,COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,''),'') n FROM cart_rx_stops s JOIN providers p ON p.user_id=s.provider_id WHERE s.cart_order_id=?",
            "SELECT s.id sid,s.seq seq,COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,''),'') n FROM cart_product_stops s JOIN providers p ON p.user_id=s.provider_id WHERE s.cart_order_id=?")):
        try:
            for r in c.execute(sql, (cart_id,)).fetchall():
                if r["n"]: rows.append(((ti, r["sid"]), int(r["seq"] or 0), r["n"]))
        except Exception: pass  # جدول مش موجود على نسخة قديمة
    if rows:
        seen, out = set(), []
        for key, _seq, n in sorted(rows, key=lambda x: x[1]):
            if key in seen: continue
            seen.add(key); out.append(n)
        return "، ".join(out)
    try:
        r = c.execute("SELECT GROUP_CONCAT(DISTINCT s.name_ar) n FROM cart_items i JOIN shops s ON s.id=i.source_id WHERE i.cart_id=? AND i.kind='shop'", (cart_id,)).fetchone()
        return (r["n"] or "") if r else ""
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

def _cart_all_declined(c, cart_id):
    """True لما الطلب له محطات وكلها اعتذرت: الطلب مستحيل يتنفّذ، والشاشة لازم تقولها صريح
    بدل ما الصف يفضل شكله طلب عادي «بحث عن مندوب»."""
    total = live = 0
    for sql in ("SELECT stop_status FROM cart_stops WHERE cart_order_id=?",
                "SELECT stop_status FROM cart_rx_stops WHERE cart_order_id=?",
                "SELECT stop_status FROM cart_product_stops WHERE cart_order_id=?"):
        try:
            for r in c.execute(sql, (cart_id,)).fetchall():
                total += 1
                if (r[0] or "") != "rejected": live += 1
        except Exception: pass  # جدول مش موجود على نسخة قديمة
    return total > 0 and live == 0

def _reassign_counts(c, ids):
    """كام مرة رجع الطلب لحلقة البحث (audit_log order.reassign) — استعلام واحد لكل الصفوف، مش صف بص.
    الأدمن بيشوف إن الطلب اترجع ٣ مرات بدل ما يعدّ الدقايق ويخمّن."""
    ids = [i for i in ids if i]
    if not ids: return {}
    try:
        q = ("SELECT target,COUNT(*) n FROM audit_log WHERE action='order.reassign' AND target IN (%s) GROUP BY target"
             % ",".join("?" * len(ids)))
        return {int(t): int(n) for t, n in c.execute(q, [str(i) for i in ids]).fetchall()}
    except Exception: return {}

def _dispute_reasons(c, ids):
    """سبب الاعتراض من audit_log (order.dispute) — كان في endpoint تاني، فالكارت كان يقول
    «سبب الاعتراض في تفاصيل الطلب» والأدمن يلف ويدور. استعلام واحد لكل الصفوف."""
    ids = [i for i in ids if i]
    if not ids: return {}
    try:
        q = ("SELECT target,detail FROM audit_log WHERE action='order.dispute' AND target IN (%s) ORDER BY id DESC"
             % ",".join("?" * len(ids)))
        out = {}
        for t, d in c.execute(q, [str(i) for i in ids]).fetchall():
            if int(t) in out: continue          # الأحدث الأول
            try:
                v = json.loads(d or "{}")
            except Exception:
                v = {}
            out[int(t)] = str(v.get("reason") or "").strip()
        return out
    except Exception: return {}

# قيم delivery_orders.origin_type. NULL = طلب العميل العادي (طلب دليفري).
# shop_order = العميل طلب من محل والتوصيل عادي؛ shop_pickup = المحل بيطلب مندوب يستلم منه (بلا أجرة).
COURIER_ORIGINS = {"provider_pickup": "طلب مندوب من صيدلية", "shop_pickup": "طلب مندوب من محل",
                   "shop_order": "توصيل طلب من محل", "product_order": "طلب منتجات من صيدلية"}

# أنواع «استلام من مؤسسة»: بلا أجرة داخل التطبيق (server.PICKUP_KINDS)
NO_FEE_ORIGINS = {"provider_pickup", "shop_pickup"}

STOP_ST = {"new": "مستنية رد المحل", "accepted": "المحل قبل", "ready": "جاهز للاستلام",
          "picked": "اتاخد من المحل", "rejected": "اعتذر / انتهت المهلة"}

RX_TIMEOUT_MIN = 30  # مهلة البحث الكلية الافتراضية لو الإعداد مش موجود

def _order_rows(c):
    """كل الطلبات اللي ممكن تحتاج تدخل — مع اللي المالك عايز يشوفه في كل صف:
    المحل/الصيدلية الحقيقية، المندوب وقبل ولا لسه، الأجرة اللي المندوب حددها، والحالة. قراءة فقط.
    بنجرّب أوسع استعلام الأول؛ لو عمود/جدول جديد مش موجود على نسخة قديمة، بننزل لنسخة أخف
    بدل ما الشاشة تقع أو الصفوف تتلخبط."""
    head = ("SELECT o.id,o.created_at,o.updated_at,o.status,o.fee,o.fare_status,o.offer_fee,o.courier_id,o.version,"
            "CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END search_started_at,"
            "COALESCE(NULLIF(o.pickup_text,''),'') pickup,COALESCE(NULLIF(o.dropoff_text,''),'') dropoff,"
            "COALESCE(o.origin_type,'') origin,COALESCE(NULLIF(o.details,''),'') details,%(pd)s"
            "COALESCE(NULLIF(u.name,''),'') customer,COALESCE(NULLIF(u.phone,''),'') customer_phone,"
            "COALESCE(NULLIF(rg.name_ar,''),NULLIF(rg.name_en,''),'') region,"
            "COALESCE(NULLIF(cu.name,''),'') courier,"
            "(SELECT MAX(e.at) FROM order_events e WHERE e.order_id=o.id AND e.to_status='assigned') accepted_at,"
            "(SELECT MAX(e.at) FROM order_events e WHERE e.order_id=o.id AND e.to_status='awaiting_confirmation') confirm_at,"
            "COALESCE(NULLIF(sh.name_ar,''),NULLIF(sh.name_en,''),NULLIF(pp.name_ar,''),NULLIF(pp.name_en,''),"
            "NULLIF(pvp.name_ar,''),NULLIF(pvp.name_en,''),'') origin_name "
            "FROM delivery_orders o LEFT JOIN users u ON u.id=o.customer_id LEFT JOIN users cu ON cu.id=o.courier_id "
            "LEFT JOIN regions rg ON rg.id=o.region_id "
            "LEFT JOIN shop_delivery_links sl ON sl.order_id=o.id "
            "LEFT JOIN shops sh ON sh.id=sl.shop_id "
            "LEFT JOIN product_orders po ON po.order_id=o.id LEFT JOIN providers pp ON pp.user_id=po.provider_id "
            "LEFT JOIN providers pvp ON pvp.user_id=o.customer_id AND o.origin_type IN ('provider_pickup','shop_pickup') "
            "ORDER BY o.created_at DESC,o.id DESC LIMIT " + str(ROW_CAP))
    plain = ("SELECT o.id,o.created_at,o.status,o.fee,CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END search_started_at,COALESCE(NULLIF(o.pickup_text,''),'') pickup,"
             "COALESCE(NULLIF(o.dropoff_text,''),'') dropoff,COALESCE(o.origin_type,'') origin,"
             "COALESCE(NULLIF(u.name,''),'') customer,COALESCE(NULLIF(u.phone,''),'') customer_phone,"
             "COALESCE(NULLIF(rg.name_ar,''),NULLIF(rg.name_en,''),'') region "
             "FROM delivery_orders o LEFT JOIN users u ON u.id=o.customer_id LEFT JOIN regions rg ON rg.id=o.region_id "
             "ORDER BY o.created_at DESC,o.id DESC LIMIT " + str(ROW_CAP))
    for sql in (head % {"pd": "COALESCE(o.pd_price,-1) pd_price,COALESCE(NULLIF(o.pd_note,''),'') pd_note,COALESCE(NULLIF(o.pd_cust_phone,''),'') pd_phone,"},
                head % {"pd": "NULL pd_price,'' pd_note,'' pd_phone,"}, plain):
        try: return [dict(r) for r in c.execute(sql).fetchall()]
        except Exception: continue
    return []

def _cart_info(c, oid):
    """مندوب طلب السلة وقبل ولا لسه والأجرة اللي حددها (fare_status) — قراءة فقط.
    وقت التعيين = آخر حدث تعيين (MAX) عشان الطلب اللي اتعيّن تاني ما يفضلش يقول وقت قديم."""
    for sql in ("SELECT o.courier_id,COALESCE(NULLIF(cu.name,''),'') courier,o.fee,o.fare_status,o.items_total,o.commission,"
                "(SELECT MAX(e.at) FROM cart_events e WHERE e.cart_order_id=o.id AND e.event IN ('assigned','accept','accepted','admin_assigned')) accepted_at "
                "FROM cart_orders o LEFT JOIN users cu ON cu.id=o.courier_id WHERE o.id=?",
                "SELECT o.courier_id,COALESCE(NULLIF(cu.name,''),'') courier,o.fee,o.fare_status,o.items_total,o.commission,NULL accepted_at "
                "FROM cart_orders o LEFT JOIN users cu ON cu.id=o.courier_id WHERE o.id=?"):
        try:
            r = c.execute(sql, (oid,)).fetchone()
        except Exception: continue
        if not r: return {}
        d = dict(r); d["accepted"] = bool(d.get("courier_id"))
        d["fare"] = d.get("fee") if d.get("fare_status") in ("proposed", "approved") else None
        return d
    return {}

def _cart_stops(c, oid, now=0):
    """محطات طلب السلة (محل / صيدلية / منتجات) وحالة كل محطة — بترتيب seq الحقيقي مش ترتيب الجدول.
    وكمان عمر المحطة بالدقايق من آخر حدث عليها (استلام/جاهز/قبول/إنشاء): «مستنية رد المحل»
    من 90 دقيقة غير «من دقيقتين»، والأدمن كان بيشوف الحالة بس من غير أي إحساس بالوقت."""
    out = []
    for sql in ("SELECT s.seq seq,COALESCE(NULLIF(sh.name_ar,''),NULLIF(sh.name_en,''),'') shop,s.stop_status st,s.items_total total,"
                "COALESCE(s.picked_at,s.ready_at,s.accepted_at,s.created_at) ev FROM cart_stops s JOIN shops sh ON sh.id=s.shop_id WHERE s.cart_order_id=?",
                "SELECT s.seq seq,COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,''),'') shop,s.stop_status st,s.items_total total,"
                "COALESCE(s.picked_at,s.ready_at,s.accepted_at,s.created_at) ev FROM cart_rx_stops s JOIN providers p ON p.user_id=s.provider_id WHERE s.cart_order_id=?",
                "SELECT s.seq seq,COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,''),'') shop,s.stop_status st,s.items_total total,"
                "COALESCE(s.picked_at,s.ready_at,s.accepted_at,s.created_at) ev FROM cart_product_stops s JOIN providers p ON p.user_id=s.provider_id WHERE s.cart_order_id=?"):
        try:
            for r in c.execute(sql, (oid,)):
                out.append({"seq": int(r["seq"] or 0), "shop": r["shop"], "state": r["st"], "total": r["total"],
                            "minutes": _mins(now, r["ev"]) if now else 0})
        except Exception: pass  # جدول مش موجود على نسخة قديمة
    out.sort(key=lambda x: x["seq"])
    for x in out: x.pop("seq", None)
    return out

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

def _partial_ids(c):
    """الروشتات اللي فيها رد جزئي فعّال: prescription_responses.status='needs_confirmation' ومعتمد أو بانتظار
    الاعتماد — مش المرفوض إداريًا (review='rejected')، فما تتعلّمش «ردود جزئية» على رد الإدارة رفضته.
    استعلام واحد للكل بدل حساب لكل صف."""
    try:
        return {int(r[0]) for r in c.execute("SELECT DISTINCT prescription_id FROM prescription_responses "
                                             "WHERE status='needs_confirmation' AND COALESCE(review,'')!='rejected'")}
    except Exception: return set()

def _cart_rx_ids(c):
    """روشتات محطات طلبات السلة — بتظهر جوه صف السلة، فما تظهرش روشتة مستقلة في الفيد."""
    try: return {int(r[0]) for r in c.execute("SELECT DISTINCT prescription_id FROM cart_rx_stops")}
    except Exception: return set()

def rx_pharmacies(c, pid, created, now):
    """لكل صيدلية اتبعتتلها الروشتة: حالتها (رد / سكت / رفض / انتهت المهلة) ووقت آخر حدث،
    وكمان مكانها (المنطقة بالعربي)، وحالتها في البحث (معروض عليها/حاجزة/اعتذرت/اتسحبت...)، وشكل ردها
    (كامل/جزئي/رفض + كام صنف متاح من الإجمالي + السعر + اعتماد الإدارة) من rx.monitor_row.
    «آخر حدث» بيتحسب من رد أو اطلاع فعلًا — مش من وقت الإرسال، عشان ما يتكررش نفس وقت «اتبعتت»."""
    out = []
    try:
        rows = c.execute("SELECT a.provider_id,COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,'')) pharmacy,a.sent_at,s.seen_at,x.status resp_status,x.review,x.updated_at resp_at,"
                         "cl.status claim_status,cl.expires_at,"
                         "COALESCE(NULLIF(g.name_ar,''),NULLIF(g.name_en,''),'') region_ar "
                         "FROM prescription_access a JOIN providers p ON p.user_id=a.provider_id "
                         "LEFT JOIN regions g ON g.id=p.region_id "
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
        at = r["resp_at"] or r["seen_at"]  # «آخر حدث» = رد أو اطلاع؛ لو مفيش، ما نعرضش وقت وهمي
        if r["review"] == "rejected": st = "رد مرفوض"   # رد وصل ورفضته الإدارة — البادج ما يقولش «رد» كأنه مقبول
        elif r["resp_status"] == "unavailable": st = "رفض"
        elif r["resp_status"] in ("available", "needs_confirmation"): st = "رد" + (" (بانتظار اعتماد الإدارة)" if r["review"] == "pending" else "")
        elif r["claim_status"] == "expired" or (deadline and now > deadline): st = "انتهت المهلة"
        elif r["seen_at"]: st = "اطّلعت، بلا رد"
        else: st = "سكت"
        d = detail.get(int(r["provider_id"])) or {}
        out.append({"pharmacy": r["pharmacy"], "provider_id": r["provider_id"], "state": st, "at": at,
                    "sent_at": r["sent_at"] or created,
                    "region": r["region_ar"] or d.get("region") or "", "pool": d.get("state") or "",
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

def _rx_links(c, ids):
    """ربط بحث النواقص بالروشتة الأصلية (rx_search_links): بيرجّع (أصل كل بحث، أبحاث كل أصل).
    استعلام واحد لكل الصفحة — البحث الفرعي كان بيبان روشتة مستقلة بلا أي علاقة بأصله."""
    parent, kids = {}, {}
    ids = [i for i in ids if i]
    if not ids: return parent, kids
    try:
        ph = ",".join("?" * len(ids))
        q = ("SELECT parent_prescription_id p,child_prescription_id ch FROM rx_search_links "
             "WHERE parent_prescription_id IN (%s) OR child_prescription_id IN (%s)" % (ph, ph))
        for p, ch in c.execute(q, [str(i) for i in ids] * 2).fetchall():
            parent[int(ch)] = int(p)
            kids.setdefault(int(p), []).append(int(ch))
    except Exception: pass  # الجدول مش موجود على نسخة قديمة
    return parent, kids

# مفاتيح العدّادات — نفس مفاتيح الفلاتر في الشاشة بالظبط.
COUNT_KEYS = ("all", "rx", "delivery", "cart", "courier", "product", "partial", "needs")

def matches(item, key):
    """شرط الفلتر الوحيد — السيرفر بيعدّ بيه، والشاشة بتفلتر بيه (نفس المنطق في الاتنين)."""
    if key == "all": return True
    if key == "partial": return bool(item.get("partial"))
    if key == "needs": return bool(item.get("needs"))
    if key == "delivery":
        # shop_order = العميل طلب من محل والتوصيل عادي: توصيل لعميل وطلب مندوب في نفس الوقت،
        # فبيدخل الفلترين — نفس منطق تداخل «محتاج تدخل» (سطر واحد بيظهر تحت فلترين).
        return item.get("kind") == "delivery" or (item.get("kind") == "courier" and item.get("origin") == "shop_order")
    if key == "courier":
        return item.get("kind") == "courier"
    return item.get("kind") == key

FEED_MAX = ROW_CAP * 3    # أقصى صفحة واحدة — «حمّل المزيد» بيوسّع الـlimit خطوة بخطوة لحد هنا

def feed(c, u, limit=30, offset=0):
    limit = max(1, min(int(limit or 30), FEED_MAX))
    try: offset = max(0, int(offset or 0))
    except (TypeError, ValueError): offset = 0
    seen = _seen(c, u["id"]); now = int(time.time())
    items = []
    truncated = False
    if _can(c, u, "orders"):
        # طلبات الجدول الواحد: طلب العميل العادي (origin_type فاضي) = «طلب دليفري»،
        # وأي origin_type مؤسسة (صيدلية/محل/منتجات) = «طلب مندوب» — نفس الجدول، تفريق بالـorigin_type.
        _pend = set()
        try:
            _pend = {int(x[0]) for x in c.execute("SELECT order_id FROM fare_counters WHERE kind='delivery' AND status='pending'").fetchall()}
        except Exception: pass  # جدول مش موجود
        orders = _order_rows(c)
        _reassigns = _reassign_counts(c, [r["id"] for r in orders])
        _disputes = _dispute_reasons(c, [r["id"] for r in orders])
        if len(orders) >= ROW_CAP: truncated = True
        for r in orders:
            # «من غير مندوب من X دقيقة» لازم يتحسب من وقت بدء البحث الحالي، مش من إنشاء الطلب —
            # طلب اترجع للبحث من دقيقتين مش معقول يطلع «من غير مندوب من 120 دقيقة» (نفس منطق شاشة الطلبات).
            mins = _mins(now, r.get("search_started_at") or r["created_at"]); need = None
            origin = r.get("origin") or ""
            if r["status"] == "searching" and mins >= STUCK_ORDER_MIN: need = "من غير مندوب من %d دقيقة" % mins
            elif r["status"] == "disputed": need = "عليه اعتراض"
            elif r["status"] == "awaiting_confirmation":
                # الانتظار محسوب من لحظة ما الطلب بقى بانتظار التأكيد، مش من بداية البحث
                wm = _mins(now, r.get("confirm_at") or r.get("updated_at") or r["created_at"])
                if wm >= STUCK_CONFIRM_MIN: need = "مستني تأكيد العميل من %d دقيقة" % wm
            fs = r.get("fare_status") or ""
            fee = r.get("fee") or 0
            fare = fee if (fs in ("proposed", "approved") and fee > 0) else None
            origin_name = r.get("origin_name") or ""
            is_req = origin in COURIER_ORIGINS
            items.append({"kind": "courier" if is_req else "delivery", "id": r["id"], "at": r["created_at"],
                          "status": r["status"], "party": origin_name or r["pickup"], "customer": r["customer"],
                          "phone": (r.get("pd_phone") or "") or (r.get("customer_phone") or ""),
                          "region": r["region"], "amount": fare if fare is not None else r["fee"],
                          "tab": "orders", "minutes": mins, "needs": need, "pre": False, "rx_kind": "",
                          "title": ("%s #%d" % (COURIER_ORIGINS[origin], r["id"])) if is_req else ("طلب دليفري #%d" % r["id"]),
                          "origin": origin, "origin_label": COURIER_ORIGINS.get(origin, ""), "origin_name": origin_name,
                          "no_fee_in_app": bool(origin in NO_FEE_ORIGINS and fs == "approved" and fee <= 0),
                          "pickup": r["pickup"], "dropoff": r.get("dropoff") or "", "details": r.get("details") or "",
                          "courier": r.get("courier") or "", "accepted": bool(r.get("courier_id")),
                          "accepted_at": r.get("accepted_at"), "fare": fare, "fee": fee, "fare_status": fs,
                          "offer_fee": r.get("offer_fee"), "pd_price": r.get("pd_price"), "pd_note": r.get("pd_note") or "",
                          "stops": [], "files": [], "flag": "",
                          "version": r.get("version") or 0, "courier_id": r.get("courier_id") or 0,
                          "fare_pending": r["id"] in _pend,
                          "reassigns": _reassigns.get(int(r["id"]), 0),
                          "dispute_reason": _disputes.get(int(r["id"]), "")})
        carts = c.execute("SELECT o.id,o.created_at,o.status,o.fee,o.items_total,o.dropoff_text,o.note,"
                          "CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END search_started_at,"
                          "COALESCE(NULLIF(u.name,''),'') customer,COALESCE(NULLIF(u.phone,''),'') phone,"
                          "COALESCE(NULLIF(r.name_ar,''),NULLIF(r.name_en,''),'') region "
                          "FROM cart_orders o LEFT JOIN users u ON u.id=o.customer_id LEFT JOIN regions r ON r.id=o.region_id "
                          "ORDER BY o.created_at DESC, o.id DESC LIMIT " + str(ROW_CAP)).fetchall()
        if len(carts) >= ROW_CAP: truncated = True
        for r in carts:
            mins = _mins(now, r["search_started_at"] or r["created_at"]); need = None
            if r["status"] in ("new", "searching") and mins >= STUCK_ORDER_MIN:
                # محطات الطلب كلها معتذرة = مفيش حاجة تتجمع، فمش «محتاج تدخل» — الحالة بتتقفل مش بتستني مندوب
                if _cart_live_stops(c, r["id"]): need = "من غير مندوب من %d دقيقة" % mins
            items.append({"kind": "cart", "id": r["id"], "at": r["created_at"], "status": r["status"], "party": _shop_names(c, r["id"]),
                          "title": "طلب سلة #%d" % r["id"], "customer": r["customer"], "phone": r["phone"] or "", "region": r["region"],
                          "amount": r["items_total"] if r["items_total"] is not None else r["fee"], "tab": "orders",
                          "minutes": mins, "needs": need, "origin": "", "origin_label": "", "origin_name": "",
                          "pre": False, "rx_kind": "", "no_fee_in_app": False,
                          "pickup": "", "dropoff": r["dropoff_text"] or "", "details": r["note"] or "",
                          "courier": "", "accepted": False, "fee": r["fee"] or 0,
                          "accepted_at": None, "fare": None, "fare_status": "", "offer_fee": None, "pd_price": None, "pd_note": "",
                          "stops": [], "files": [], "flag": "",
                          "stops_declined": _cart_all_declined(c, r["id"])})
        # طلبات المنتجات اللي لسه مستنية قبول الصيدلية (مفيش delivery_order لسه، فما كانتش تظهر خالص)
        try:
            pres = c.execute("SELECT o.id,o.created_at,o.status,o.items_total,o.note,o.dropoff_text,"
                             "COALESCE(NULLIF(u.name,''),'') customer,COALESCE(NULLIF(u.phone,''),'') phone,"
                             "COALESCE(NULLIF(rg.name_ar,''),NULLIF(rg.name_en,''),'') region,"
                             "COALESCE(NULLIF(p.name_ar,''),NULLIF(p.name_en,''),'') pharmacy,"
                             "COALESCE(NULLIF(pu.phone,''),'') pharmacy_phone "
                             "FROM product_orders o LEFT JOIN users u ON u.id=o.customer_id "
                             "LEFT JOIN providers p ON p.user_id=o.provider_id LEFT JOIN users pu ON pu.id=o.provider_id "
                             "LEFT JOIN regions rg ON rg.id=p.region_id "
                             "WHERE o.status='new' ORDER BY o.created_at DESC, o.id DESC LIMIT " + str(ROW_CAP)).fetchall()
            if len(pres) >= ROW_CAP: truncated = True
            for r in pres:
                mins = _mins(now, r["created_at"])
                need = ("مستني قبول الصيدلية من %d دقيقة" % mins) if mins >= STUCK_ORDER_MIN else None
                items.append({"kind": "product", "id": r["id"], "at": r["created_at"], "status": "new", "party": r["pharmacy"],
                              "title": "طلب منتجات #%d" % r["id"], "customer": r["customer"], "phone": r["phone"] or "",
                              "region": r["region"], "amount": r["items_total"], "tab": "orders", "minutes": mins,
                              "party_phone": r["pharmacy_phone"] or "",
                              "needs": need, "origin": "product_order", "origin_label": COURIER_ORIGINS["product_order"],
                              "origin_name": r["pharmacy"], "pre": True, "rx_kind": "", "no_fee_in_app": False,
                              "pickup": "", "dropoff": r["dropoff_text"] or "", "details": r["note"] or "",
                              "courier": "", "accepted": False, "accepted_at": None, "fare": None, "fee": 0,
                              "fare_status": "", "offer_fee": None, "pd_price": None, "pd_note": "",
                              "courier_id": 0, "version": 0, "fare_pending": False,
                              "stops": [], "files": [], "flag": ""})
        except Exception: pass  # جدول product_orders مش موجود على نسخة قديمة
    if _can(c, u, "rx"):
        partials = _partial_ids(c)
        cart_rx = _cart_rx_ids(c)
        rxs = c.execute("SELECT p.id,p.created_at,p.status,p.kind,p.file_id,COALESCE(p.note,'') note,COALESCE(NULLIF(u.name,''),'') customer,"
                        "COALESCE(NULLIF(u.phone,''),'') phone,"
                        "COALESCE(NULLIF(r.name_ar,''),NULLIF(r.name_en,''),'') region,"
                        "(SELECT COUNT(*) FROM prescription_access a WHERE a.prescription_id=p.id) sent_to "
                        "FROM prescriptions p LEFT JOIN users u ON u.id=p.customer_id LEFT JOIN regions r ON r.id=p.region_id "
                        "WHERE p.archived_at IS NULL "
                        "ORDER BY p.created_at DESC, p.id DESC LIMIT " + str(ROW_CAP)).fetchall()
        if len(rxs) >= ROW_CAP: truncated = True
        _rxp, _rxk = _rx_links(c, [r["id"] for r in rxs])
        for r in rxs:
            if int(r["id"]) in cart_rx: continue  # محطة جوه طلب سلة — بتظهر في صف السلة مش روشتة لوحدها
            mins = _mins(now, r["created_at"])
            att = _rx_attention(c, r["id"], now)
            items.append({"kind": "rx", "id": r["id"], "at": r["created_at"], "status": r["status"], "party": "",
                          "title": ("بحث نواقص #%d" if (r["kind"] or "rx") == "item" else "روشتة #%d") % r["id"], "customer": r["customer"], "phone": r["phone"] or "",
                          "region": r["region"], "amount": None, "sent_to": r["sent_to"], "tab": "rx", "minutes": mins,
                          "needs": att.get("needs"), "needs_key": att.get("key"), "search_state": att.get("search_state"),
                          "rx_kind": r["kind"] or "rx", "pre": False, "no_fee_in_app": False,
                          "partial": int(r["id"]) in partials,
                          "note": r["note"] or "", "parent_rx": _rxp.get(int(r["id"]), 0),
                          "searches": _rxk.get(int(r["id"]), []),
                          "pharmacies": [], "files": [], "flag": "", "_file_id": r["file_id"]})
    items.sort(key=lambda x: (x["at"] or 0, x["id"]), reverse=True)
    page = items[offset:offset + limit]   # «حمّل المزيد» بياخد الصفحة اللي بعدها من نفس الترتيب
    # تفاصيل الصيدليات والمرفقات للصفحة المعروضة بس — مش لكل الـ200 صف
    for it in page:
        if it["kind"] == "rx":
            phs = rx_pharmacies(c, it["id"], it["at"], now)
            it["pharmacies"] = phs
            it["party"] = "، ".join(x["pharmacy"] for x in phs)
            it["files"], it["flag"] = rx_files(c, it["id"], it.pop("_file_id", None))
            replies = [(x.get("reply") or {}) for x in phs]
            # الرد اللي الإدارة رفضته ما يختفيش من العدّادات: بيتحسب في «ردّت»/«رد جزئي»/«رفض»
            # وبان كمان في «ردود مرفوضة» — قبل كده كان بيتشال فالصيدلية تبان «سكتت» وردّت: 0.
            it["rx_counts"] = {"sent": len(phs),
                               "replied": sum(1 for s in replies if s.get("shape") in ("full", "partial")),
                               "partial": sum(1 for s in replies if s.get("shape") == "partial"),
                               "refused": sum(1 for s in replies if s.get("shape") == "refused"),
                               "rejected": sum(1 for s in replies if (s.get("review") or "") == "rejected"),
                               "silent": sum(1 for x in phs if x.get("state") == "سكت"),
                               "seen": sum(1 for x in phs if x.get("state") == "اطّلعت، بلا رد"),
                               "expired": sum(1 for x in phs if x.get("state") == "انتهت المهلة")}
        elif it["kind"] == "cart":
            it.update({k: v for k, v in _cart_info(c, it["id"]).items() if k in ("courier", "accepted", "accepted_at", "fare", "fare_status", "commission")})
            it["stops"] = _cart_stops(c, it["id"], now)
    for it in page: it.pop("_file_id", None)
    unread = sum(1 for i in items if (i["at"] or 0) > seen)
    # عدّادات الفلاتر: نفس الصفوف اللي راجعة في الرد ونفس شرط الفلتر — مفيش رقمين لنفس الفلتر
    counts = {k: sum(1 for i in page if matches(i, k)) for k in COUNT_KEYS}
    return {"unread": unread, "needs": counts["needs"], "items": page, "seen_at": seen,
            "total": len(items), "at": now, "counts": counts, "truncated": truncated}
