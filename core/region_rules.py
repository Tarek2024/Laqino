# -*- coding: utf-8 -*-
"""قواعد المنطقة الواحدة: مين «منطقة تجربة»، نقطة الـGPS بتقع في أنهي محافظة، وأقرب مركز ليها.

القرار الحاكم (المالك، 8 ديسمبر 2026): المناطق التجريبية تخرج من مسار تحديد الموقع
تمامًا **على مستوى الكود**، حتى لو حد فعّلها تاني بالغلط — يعني الفحص على اسم الصف
وسلجه، مش على is_active لوحده.

وقرار تاني من نفس اليوم: النقطة ما تتحوّلش لمركز في محافظة تانية. قبل كده كان
الاختيار بالمسافة بس (نصف قطر 40 كم)، فمدينة المنصورة كانت تتحوّل صامتة لـ«مركز بيلا»
(كفر الشيخ) وطنطا لـ«قلين» ودمنهور لـ«فوه». دلوقتي النقطة بتتحوّل لمحافظة حقيقية من
حدود Natural Earth (core/egy_governorates.py) والمركز لازم يكون تابع لنفس المحافظة.

لو النقطة في محافظة معروفة ومفيش فيها مركز مفعّل: الحالة 'uncovered' ومعاها اسم
المحافظة، عشان التطبيق يقول «المنطقة دي لسه مش مغطاة» بدل «مافيش بيانات» مسدودة.
"""
import math
import re

from core.egy_governorates import GOVERNORATES, NAMES
from core.helpers import haversine_km

# ---- مناطق التجربة ----
# العلامات المقصودة: الاسم العربي فيه «تجربة» (ده اللي الأدمن بيكتبه)، أو السلَج/الاسم الإنجليزي
# بينتهي بـ-test أو السلَج بيبدأ بـzzqa (منطقة الاختبار القديمة). مقصود إنها تكون دقيقة:
# ومنطقة اسمها «مركز تجريبي» (من غير سلَج qa-/test-) مش منطقة تجربة لمستخدم حقيقي.
_AR_TEST_MARKERS = ("تجربة",)
_TEST_PREFIXES = ("zzqa", "qa-", "test-")


def _get(row, key, default=""):
    try:
        v = row[key]
    except (KeyError, IndexError, TypeError):
        return default
    return default if v is None else v


def is_test_region(row):
    """True لو الصف نفسه منطقة تجربة (اسم عربي فيه «تجربة»، أو سلَج/إنجليزي -test، أو zzqa)."""
    name_ar = str(_get(row, "name_ar") or "")
    if any(m in name_ar for m in _AR_TEST_MARKERS):
        return True
    for field in ("slug", "name_en"):
        v = str(_get(row, field) or "").strip().lower()
        if not v:
            continue
        if v == "test" or v.endswith("-test") or v.endswith("_test"):
            return True
        if field == "slug" and v.startswith(_TEST_PREFIXES):
            return True
    return False


def is_country(row):
    return str(_get(row, "level") or "") == "country"


# ---- هندسة المحافظات ----

def _in_ring(lat, lng, ring):
    """Ray casting. ring = [(lng, lat), ...]."""
    x, y = lng, lat
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if (yi > y) != (yj > y):
            if x < (xj - xi) * (y - yi) / (yj - yi) + xi:
                inside = not inside
        j = i
    return inside


def _ring_bbox(ring):
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    return (min(ys), min(xs), max(ys), max(xs))


_POLYS = []  # [(slug, [ (ring, bbox), ... ])] — الحلقة الأولى خارجية والباقي جيوب
for _slug, (_ar, _polys) in GOVERNORATES.items():
    _rings = []
    for _poly in _polys:
        for _ring in _poly:
            _rings.append((_ring, _ring_bbox(_ring)))
    _POLYS.append((_slug, _rings))
del _slug, _ar, _polys, _rings, _poly, _ring


def _seg_km(lat, lng, ax, ay, bx, by):
    """أقرب مسافة (كم) من النقطة لقطعة مستقيمة بإحداثيات (lng, lat)."""
    kx = 111.32 * math.cos(math.radians(lat)) or 1e-6
    ky = 110.57
    px, py = (lng - ax) * kx, (lat - ay) * ky
    qx, qy = (bx - ax) * kx, (by - ay) * ky
    qq = qx * qx + qy * qy
    if qq <= 0:
        return math.hypot(px, py)
    t = max(0.0, min(1.0, (px * qx + py * qy) / qq))
    return math.hypot(px - t * qx, py - t * qy)


def _ring_km(lat, lng, ring):
    best = 1e9
    n = len(ring)
    j = n - 1
    for i in range(n):
        d = _seg_km(lat, lng, ring[j][0], ring[j][1], ring[i][0], ring[i][1])
        if d < best:
            best = d
        j = i
    return best


def governorate_at(lat, lng, tol_km=3.0):
    """slug المحافظة اللي النقطة جواها، أو None لو النقطة برّه مصر.

    tol_km: هامش للحدود المبسّطة (مدن ساحلية زي مرسى علم بتقع على خط الساحل،
    فالتبسيط ممكن يخلّيها برّه بمسافة صغيرة). بيُستخدم بس لو النقطة طلعت برّه
    كل المحافظات — فمش بيمنع أي محافظة من إنها تلاقي نقطة جواها.
    """
    try:
        lat = float(lat)
        lng = float(lng)
    except (TypeError, ValueError):
        return None
    for slug, rings in _POLYS:
        hit = False
        for ring, bb in rings:
            if not (bb[0] <= lat <= bb[2] and bb[1] <= lng <= bb[3]):
                continue
            if _in_ring(lat, lng, ring):
                hit = True
                break
        if hit:
            return slug
    if tol_km and tol_km > 0:
        best, best_slug = 1e9, None
        dlat = tol_km / 110.57
        for slug, rings in _POLYS:
            for ring, bb in rings:
                if not (bb[0] - dlat <= lat <= bb[2] + dlat and bb[1] - 2 * dlat <= lng <= bb[3] + 2 * dlat):
                    continue
                d = _ring_km(lat, lng, ring)
                if d < best:
                    best, best_slug = d, slug
        if best <= tol_km:
            return best_slug
    return None


def governorate_info(slug):
    if not slug:
        return None
    ar = NAMES.get(slug)
    if ar is None:
        return None
    return {"slug": slug, "name_ar": ar, "name_en": None}


# ---- قراءة الشجرة مرة واحدة ----

def load_tree(c):
    """{id: row} لكل المناطق. الشجرة صغيرة (عشرات الصفوف) — قراءة واحدة أوفر من استعلام لكل أب."""
    rows = c.execute("SELECT * FROM regions").fetchall()
    return {int(r["id"]): r for r in rows}


def _ancestors(tree, rid):
    out, seen = [], set()
    cur = tree.get(rid)
    while cur is not None and int(cur["id"]) not in seen:
        seen.add(int(cur["id"]))
        out.append(cur)
        par = cur["parent_id"]
        cur = tree.get(int(par)) if par is not None else None
    return out


def is_test_chain(tree, rid):
    """منطقة تجربة هي أو أي سلف ليها (مركز تحت محافظة تجربة بيخرج كمان)."""
    return any(is_test_region(r) for r in _ancestors(tree, rid))


def governorate_slug_of(tree, rid):
    for r in _ancestors(tree, rid):
        if str(_get(r, "level") or "") == "governorate":
            return str(_get(r, "slug") or "").strip().lower() or None
    return None


def resolve(c, lat, lng, radii=(("zone", 10.0), ("markaz", 40.0)), tree=None):
    """يرجع dict: {region, distance_km, state, governorate}.

    state:
      clear       — مركز واحد واضح
      ambiguous   — أكتر من مركز متقارب بنفس المسافة: مفيش تخمين
      uncovered   — النقطة في محافظة معروفة ومفيش فيها مركز مفعّل (governorate معاها)
      unspecified — النقطة مش في أي محافظة معروفة (برّه مصر مثلًا)
    """
    tree = tree if tree is not None else load_tree(c)
    gov = governorate_at(lat, lng)
    info = governorate_info(gov)

    # مرشحون: مفعّل، له إحداثيات، مركز/منطقة قديمة، ومش من سلسلة تجربة
    cands = []
    for r in tree.values():
        if not _get(r, "is_active"):
            continue
        if str(_get(r, "level") or "") not in ("zone", "markaz"):
            continue
        if _get(r, "lat", None) is None or _get(r, "lng", None) is None:
            continue
        if is_test_region(r) or is_test_chain(tree, int(r["id"])):
            continue
        cands.append(r)

    for lv, rad in radii:
        matches = []
        for r in cands:
            if str(_get(r, "level") or "") != lv:
                continue
            d = haversine_km(lat, lng, r["lat"], r["lng"])
            if d > rad:
                continue
            # حرس المحافظة: المركز ما يغطيش نقطة في محافظة تانية
            cg = governorate_slug_of(tree, int(r["id"]))
            if cg in GOVERNORATES:
                if gov is None:
                    # النقطة برّه كل الحدود: نقبل بس لو هي جوّه المركز نفسه
                    if d > 5.0:
                        continue
                elif cg != gov:
                    continue
            matches.append((r, d))
        if not matches:
            continue
        matches.sort(key=lambda x: x[1])
        nearest, distance = matches[0]
        if len(matches) > 1 and matches[0][1] <= 2.0 and matches[1][1] <= 2.0 and (matches[1][1] - matches[0][1]) <= 0.75:
            return {"region": None, "distance_km": round(matches[0][1], 2), "state": "ambiguous", "governorate": info}
        # منطقة قديمة (zone) تحت مركز: التحديد بيرجع المركز الأب
        if lv == "zone":
            anc_rid, seen = int(nearest["id"]), set()
            while anc_rid and anc_rid not in seen:
                seen.add(anc_rid)
                anc = tree.get(anc_rid)
                if anc is None:
                    break
                if str(_get(anc, "level") or "") == "markaz":
                    if not _get(anc, "is_active") or is_test_chain(tree, int(anc["id"])):
                        break
                    dist = haversine_km(lat, lng, anc["lat"], anc["lng"]) if anc["lat"] is not None and anc["lng"] is not None else distance
                    return {"region": anc, "distance_km": round(dist, 2), "state": "clear", "governorate": info}
                anc_rid = int(anc["parent_id"]) if anc["parent_id"] is not None else None
        return {"region": nearest, "distance_km": round(distance, 2), "state": "clear", "governorate": info}

    if info:
        return {"region": None, "distance_km": None, "state": "uncovered", "governorate": info}
    return {"region": None, "distance_km": None, "state": "unspecified", "governorate": None}
