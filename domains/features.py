# لاقينو — أعلام الواجهة العامة (شريحة B، الدفعة الأولى). وحدة مستقلة بنمط overview.py/gsearch.py: لا تستورد server.py.
#   GET /api/features  ->  {"products": bool} (المنتجات مطفية افتراضيًا عند الإطلاق)
# منقول حرفيًا من server.py (السطران 1785-1786) مع استبدال self بـ h فقط؛ بلا أي دالة مساعدة من server.py.
# POST /api/admin/features يبقى مضمّنًا في server.py (يستخدم audit ويرفع E) حتى تُستخرج مجموعة features
# كاملة في دفعة لاحقة؛ انظر MANIFEST (domains/features.py — الباقي).
import products


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if method != "GET" or path != "/api/features":
        return False
    r = c.execute("SELECT value FROM settings WHERE key='labs_enabled'").fetchone()
    labs = True if r is None else str(r[0]) == "1"  # المعامل قسم قائم في الإنتاج: الافتراضي ظاهر حتى مع قاعدة فارغة، وتخفيه الإدارة من الإعداد
    h.send(200, {"products": products.enabled(c), "labs": labs})
    return True
