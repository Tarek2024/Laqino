# لاقينو — المناطق العامة (شريحة B، الدفعة الأولى). وحدة مستقلة بنمط overview.py/gsearch.py: لا تستورد server.py.
#   GET /api/regions?parent_id=&all=  ->  [{id, parent_id, level, slug, name_ar, name_en, name, is_active, lat, lng}]
#   name_en اختياري (nullable) وname هو المعروض: الإنجليزي إن وُجد وإلا العربي — إضافة فقط، بلا مساس بأي عمود.
# all=1 للإدارة/الموظفين فقط (يرجع المناطق غير المفعّلة أيضًا)؛ غير ذلك المفعّلة فقط.
# منقول حرفيًا من server.py (الأسطر 1053-1056) مع استبدال self بـ h فقط؛ بلا أي دالة مساعدة من server.py.


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if method != "GET" or path != "/api/regions":
        return False
    pid = q.get("parent_id", [None])[0]; act = q.get("all", ["0"])[0] == "1" and u and u["role"] in ("admin", "staff")
    # flat=1 (admin/staff): الشجرة كلها في ردّ واحد. لوحة الإدارة كانت بتنادي مستوى واحد لكل طلب
    # (طلب لكل أب) فتاخد ثواني على شجرة مصر الكبيرة؛ الردّ المسطّح بيخلي الترتيب والعمق شغل العميل.
    if q.get("flat", ["0"])[0] == "1" and act:
        h.send(200, [{**dict(r), "name": (r["name_en"] or r["name_ar"])} for r in c.execute(
            "SELECT id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng FROM regions ORDER BY sort,name_ar,id")])
        return True
    sql = "SELECT id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng FROM regions WHERE " + ("parent_id IS ?" if pid is None else "parent_id=?") + ("" if act else " AND is_active=1") + " ORDER BY sort,name_ar"
    h.send(200, [{**dict(r), "name": (r["name_en"] or r["name_ar"])} for r in c.execute(sql, (pid,))])  # name: الإنجليزي إن وُجد وإلا العربي (fallback)، وباقي الحقول زي ما هي
    return True
