# -*- coding: utf-8 -*-
"""النطاق الجغرافي الواحد لأي محتوى معروض بالمنطقة (قرار المالك: «منطق واحد عام، مش شاشة شاشة»).

القاعدة: المنطقة المختارة + فروعها + أسلافها **حتى المحافظة** (صف الدولة لا يدخل).
- الفروع: عشان اللي في المحافظة/المركز يشوف كل اللي تحته.
- الأسلاف لحد المحافظة: عشان اللي في حي يشوف محتوى المركز والمحافظة اللي فوقه.
- صف الدولة مستثنى: لو دخل، أي صف مسجّل على «مصر» كان هيظهر لكل المستخدمين في كل المحافظات — تسريب.
"""


def scope(c, rid):
    """sorted ids: self + ancestors up to (not including) the country row + all descendants."""
    try: rid = int(rid)
    except (TypeError, ValueError): return []
    if rid <= 0: return []
    ids, cur, n = {rid}, rid, 0
    while cur is not None and n < 10:
        r = c.execute("SELECT parent_id FROM regions WHERE id=?", (cur,)).fetchone()
        if not r: break
        par = r["parent_id"] if not isinstance(r, tuple) else r[0]
        if par is None: break  # الجذر (صف الدولة) ما بيتضافش
        lvl = c.execute("SELECT level FROM regions WHERE id=?", (par,)).fetchone()
        lvl = (lvl["level"] if not isinstance(lvl, tuple) else lvl[0]) if lvl else None
        if lvl == "country": break  # سقف المحافظة
        cur = int(par); ids.add(cur); n += 1
    ids.update(int(x[0]) for x in c.execute(
        "WITH RECURSIVE t(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN t ON g.parent_id=t.id) SELECT id FROM t", (rid,)))
    return sorted(ids)
