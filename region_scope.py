# -*- coding: utf-8 -*-
"""النطاق الجغرافي الواحد لأي محتوى معروض بالمنطقة (قرار المالك: «منطق واحد عام، مش شاشة شاشة»).

القاعدة: المنطقة المختارة + فروعها + أسلافها **حتى المحافظة** (صف الدولة لا يدخل).
- الفروع: عشان اللي في المحافظة/المركز يشوف كل اللي تحته — والمفعّلة بس: منطقة مقفولة محتواها ما يظهرش لسلفها.
- الأسلاف لحد المحافظة: عشان اللي في حي يشوف محتوى المركز والمحافظة اللي فوقه.
- صف الدولة مستثنى: لو دخل، أي صف مسجّل على «مصر» كان هيظهر لكل المستخدمين في كل المحافظات — تسريب.
- صف الدولة كمُدخل (region_id=1) مرفوض كمان (usable): استثناؤه كسلف مش كفاية، تمريره هو نفسه كان بيرجّع كل الشجرة.
"""

OUT_OF_REGION_MSG = "المحتوى ده مش في منطقتك"
NEED_REGION_MSG = "اختار منطقتك الأول عشان تشوف المحتوى ده"


def scope(c, rid):
    """sorted ids: self + ancestors up to (not including) the country row + all active descendants."""
    try: rid = int(rid)
    except (TypeError, ValueError): return []
    if rid <= 0: return []
    ids, cur, n = {rid}, rid, 0
    while cur is not None and n < 10:
        r = c.execute("SELECT p.id,p.level,p.is_active FROM regions x JOIN regions p ON p.id=x.parent_id WHERE x.id=?", (cur,)).fetchone()
        if not r: break
        par, lvl, act = int(r[0]), r[1], r[2]
        if lvl == "country": break  # سقف المحافظة
        if act: ids.add(par)  # الأسلاف المفعّلة بس: سلف مقفول محتواه ما يظهرش لولاده
        cur = par; n += 1
    # الفروع: الشجرة كاملة للوصول لأي عمق، وبعدها المفعّل بس يدخل النطاق (المنطقة المقفولة محتواها ما يظهرش).
    # المنطقة نفسها بتفضل في النطاق دايمًا (ids بدأت بيها) — الحساب اللي منطقته مقفولة يشوف منطقته.
    ids.update(int(x[0]) for x in c.execute(
        "WITH RECURSIVE t(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN t ON g.parent_id=t.id) "
        "SELECT t.id FROM t JOIN regions a ON a.id=t.id WHERE a.is_active=1", (rid,)))
    return sorted(ids)


def usable(c, rid):
    """معرّف نطاق صالح للفلترة العامة: صف منطقة موجود وليس صف الدولة. غير ذلك None (زي ما الطالب ما بعتش منطقة).

    صف الدولة «مصر» مش نطاق: تمريره في region_id كان بيرجّع كل المحافظات لكل حد.
    المنطقة غير المفعّلة نطاق صالح (الحساب ممكن يكون على منطقة مقفولة) — اللي بيتفلتر هو فروعها.
    """
    try: rid = int(rid)
    except (TypeError, ValueError): return None
    if rid <= 0: return None
    r = c.execute("SELECT level FROM regions WHERE id=?", (rid,)).fetchone()
    if not r: return None
    lvl = r["level"] if not isinstance(r, tuple) else r[0]
    return None if lvl == "country" else rid


def request_region(c, q, headers=None):
    """المنطقة اللي الطالب بعتها مع الطلب نفسه: region_id في الاستعلام، وإلا هيدر X-Region-Id.

    بتُستخدم للزائر (مفيش حساب يتحسب عليه)، وبترجّع None لو مفيش منطقة صالحة — يعني «مفيش أساس».
    """
    try: v = (q.get("region_id") or [None])[0] if q else None
    except (AttributeError, TypeError, IndexError): v = None
    if v not in (None, ""):
        # الطالب بعت منطقة صريحة: مرفوضة (صف الدولة/غير موجودة) = «مفيش منطقة» — ما نرجعش لهيدر تاني بصمت
        return usable(c, v)
    ok = usable(c, v)
    if ok: return ok
    try: h = headers.get("X-Region-Id") if headers is not None else None
    except Exception: h = None
    return usable(c, h)


def header_region(c, headers):
    """منطقة الطلب من هيدر X-Region-Id بس (بعد التحقق من usable)."""
    try: h = headers.get("X-Region-Id") if headers is not None else None
    except Exception: h = None
    return usable(c, h)


def list_region(c, u, q, headers=None):
    """نطاق فلترة القوايم — قاعدة واحدة لكل القوايم العامة.

    - الأدمن/الموظف: المنطقة المطلوبة (region_id أو الهيدر)، وإلا منطقة حسابه (زي ما كان).
    - عميل مسجّل: منطقة حسابه المحفوظة **أولًا**؛ بارام region_id الحر مش بيغيّر نطاقه —
      تبديل المنطقة بيحصل من الحساب، وبعد كده النطاق يتغير. بلا منطقة حساب: الهيدر المُتحقَّق منه.
    - الزائر: الهيدر أو region_id اللي بعتهم مع الطلب (مفيش حساب يتحسب عليه).
    """
    if u and u["role"] in ("admin", "staff"):
        return request_region(c, q, headers) or usable(c, u["region_id"])
    if u:
        return usable(c, u["region_id"]) or header_region(c, headers)
    return request_region(c, q, headers)


def gate(c, u, row_region_id, req_rid=None, out_msg=None, need_msg=None):
    """بوابة منطقة واحدة لصفحات التفاصيل — للمسجّل والزائر بنفس القاعدة.

    ترجّع dict رد جاهز (403) لو المحتوى برّه نطاق الطالب، أو None لو مسموح.
    - الأدمن/الموظف معفيين.
    - المسجّل: نطاقه من حسابه؛ وحساب بلا منطقة = مسموح (سلوك قديم، مفيش أساس نحاسبه عليه).
    - الزائر: نطاقه اللي بعته مع الطلب (req_rid)؛ ولو مفيش = مرفوض برسالة إنه يختار منطقة،
      عشان رقم الصفحة ما يبقاش يفتح محتوى أي منطقة (تعداد الأرقام).
    - الرد بكود ثابت (OUT_OF_REGION / REGION_REQUIRED) ورسالة مفهومة، مش 404 خام.
    """
    if u and u["role"] in ("admin", "staff"): return None
    urid = 0
    if u:
        try: urid = int(u["region_id"] or 0)
        except (TypeError, ValueError): urid = 0
        if not urid:  # مسجّل بلا منطقة (حال أي حساب جديد): ناخد منطقة الطلب زي list_region، وإلا REGION_REQUIRED
            # كان بيرجع None (مسموح) فالحساب الجديد كان يقرا تفاصيل وأرقام تواصل أي منطقة (عيب أمني 8 ديسمبر).
            try: urid = int(req_rid or 0)
            except (TypeError, ValueError): urid = 0
            if not urid: return {"error": need_msg or NEED_REGION_MSG, "code": "REGION_REQUIRED"}
    else:
        try: urid = int(req_rid or 0)
        except (TypeError, ValueError): urid = 0
        if not urid: return {"error": need_msg or NEED_REGION_MSG, "code": "REGION_REQUIRED"}
    try: rrid = int(row_region_id or 0)
    except (TypeError, ValueError): rrid = 0
    if not rrid: return None
    if rrid in set(scope(c, urid)): return None
    rn = c.execute("SELECT name_ar FROM regions WHERE id=?", (rrid,)).fetchone()
    rn = (rn[0] if not isinstance(rn, tuple) else rn[0]) if rn else None
    return {"error": out_msg or OUT_OF_REGION_MSG, "code": "OUT_OF_REGION", "region_id": rrid, "region_name": rn}

def order_region_gate(c, u, entity_region, label="المحل"):
    """حارس المنطقة الموحد لمسارات الطلب (قرار 8 ديسمبر 2026).

    بيرجع dict رد جاهز (403) بعقد OUT_OF_REGION الموحد (نفس شكل product_orders.ooreg: اسم المنطقتين
    والids + «حوّل منطقتك الأول»)، أو None لو الطلب مسموح. منطقة الحساب هي الحاكمة — مش أي بارام من العميل.
    """
    areg = None
    if u:
        try: areg = int(u["region_id"]) if u["region_id"] is not None else None
        except (TypeError, ValueError): areg = None
    if not areg:
        return {"error": NEED_REGION_MSG, "code": "REGION_REQUIRED"}
    try: erid = int(entity_region)
    except (TypeError, ValueError): erid = 0
    if not erid: return None
    if erid in set(scope(c, areg)): return None
    # نفس تفريق رسالة السلة: فرع مقفول جوه منطقة العميل ≠ محل في منطقة تانية.
    if erid != areg:
        _desc = {int(x[0]) for x in c.execute("WITH RECURSIVE t(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN t ON g.parent_id=t.id) SELECT id FROM t", (areg,))}
        if erid in _desc:
            _a = c.execute("SELECT is_active FROM regions WHERE id=?", (erid,)).fetchone()
            if not _a or not _a[0]:
                return {"code": "SHOP_REGION_CLOSED", "error": "منطقة المحل مقفولة دلوقتي — جرّب محل تاني في منطقتك", "shop_region_id": erid, "active_region_id": areg, "can_change_region": False}
    tn = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (erid,)).fetchone()
    an = c.execute("SELECT name_ar,COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (areg,)).fetchone()
    t_name, a_name = (tn[0] if tn else None), (an[0] if an else None)
    t_en, a_en = (tn[1] if tn else None), (an[1] if an else None)
    return {"code": "OUT_OF_REGION",
            "error": "%s ده في منطقة %s، وانت شغال على %s. حوّل منطقتك الأول" % (label, t_name or "—", a_name or "—"),
            "shop_region_id": erid, "shop_region_name": t_name, "region_name_en": t_en,
            "active_region_id": areg, "active_region_name": a_name, "active_region_name_en": a_en,
            "can_change_region": True}
