# لاقينو — المناطق العامة (شريحة B، الدفعة الأولى). وحدة مستقلة بنمط overview.py/gsearch.py: لا تستورد server.py.
#   GET /api/regions?parent_id=&all=  ->  [{id, parent_id, level, slug, name_ar, name_en, name, is_active, lat, lng}]
#   name_en اختياري (nullable) وname هو المعروض: بلغة الطلب (X-Lang) مع رجوع للتاني لو فاضي.
# all=1 للإدارة/الموظفين فقط (يرجع المناطق غير المفعّلة أيضًا)؛ غير ذلك المفعّلة فقط.
# منقول حرفيًا من server.py (الأسطر 1053-1056) مع استبدال self بـ h فقط؛ بلا أي دالة مساعدة من server.py.
#
# قرار المالك 8 ديسمبر 2026: مناطق التجربة تخرج من كل المسارات اللي بيشوفها مستخدم عادي —
# فالقايمة العامة (بدون all=1) بتحذف أي صف اسمه/سلجه بيقول إنه تجربة (core/region_rules.py).
# الأدمن والستاف لسه بيشوفوا كل حاجة بـ all=1 عشان يقفلوا/يصلّحوا.

from core import region_rules
import domains.prefs as prefs


def _name(row, en):
    """الاسم بلغة الطلب: إنجليزي → name_en وإلا العربي؛ عربي → العربي وإلا الإنجليزي."""
    ar = row["name_ar"] or ""
    e = row["name_en"] or ""
    if en:
        return e or ar
    return ar or e


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if method != "GET" or path != "/api/regions":
        return False
    pid = q.get("parent_id", [None])[0]; act = q.get("all", ["0"])[0] == "1" and u and u["role"] in ("admin", "staff")
    en = prefs.wants_en(h.headers)  # X-Lang: اسم المنطقة بلغة الواجهة (اختيار بس، مفيش تغيير داتا)
    # flat=1 (admin/staff): الشجرة كلها في ردّ واحد. لوحة الإدارة كانت بتنادي مستوى واحد لكل طلب
    # (طلب لكل أب) فتاخد ثواني على شجرة مصر الكبيرة؛ الردّ المسطّح بيخلي الترتيب والعمق شغل العميل.
    if q.get("flat", ["0"])[0] == "1" and act:
        h.send(200, [{**dict(r), "name": _name(r, en)} for r in c.execute(
            "SELECT id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng FROM regions ORDER BY sort,name_ar,id")])
        return True
    sql = "SELECT id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng FROM regions WHERE " + ("parent_id IS ?" if pid is None else "parent_id=?") + ("" if act else " AND is_active=1") + " ORDER BY sort,name_ar"
    rows = c.execute(sql, (pid,)).fetchall()
    if not act:  # المستخدم العادي: مفيش مناطق تجربة في القايمة أصلًا
        rows = [r for r in rows if not region_rules.is_test_region(r)]
    h.send(200, [{**dict(r), "name": _name(r, en)} for r in rows])
    return True
