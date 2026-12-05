"""«ناقص إنجليزي»: تجميع للقراءة فقط لكل حقل عربي مكتوب وحقله الإنجليزي فارغ (للأدمن). لا يعدّل شيئًا."""
# type: (table, pk, label, [(en_key, ar_col, label)], extra_where)
TYPES = {
    "providers": ("providers", "user_id", "الصيدليات", [("name_en", "name_ar", "الاسم"), ("address_en", "address", "العنوان")], ""),
    "doctors": ("doctors", "id", "الأطباء", [("name_en", "name_ar", "الاسم"), ("clinic_name_en", "clinic_name", "العيادة"), ("address_en", "address", "العنوان")], ""),
    "labs": ("labs", "id", "المعامل", [("name_en", "name_ar", "الاسم"), ("address_en", "address", "العنوان"), ("hours_en", "hours", "المواعيد")], ""),
    "shops": ("shops", "id", "المحلات", [("name_en", "name_ar", "الاسم")], ""),
    "products": ("product_offers", "id", "منتجات الصيدليات", [("title_en", "title", "العنوان"), ("description_en", "description", "الوصف")], " AND status<>'deleted'"),
    "exchange": ("exchange_deals", "id", "سوق الصيدليات", [("title_en", "title", "العنوان"), ("details_en", "details", "التفاصيل")], " AND status<>'deleted'"),
    "categories": ("categories", "id", "التصنيفات", [("name_en", "name_ar", "الاسم")], ""),
    "regions": ("regions", "id", "المناطق", [("name_en", "name_ar", "الاسم")], ""),
}
def _e(col): return "TRIM(COALESCE(%s,''))=''" % col
def _f(col): return "TRIM(COALESCE(%s,''))<>''" % col
def _missing_sql(fields): return "(" + " OR ".join("(%s AND %s)" % (_f(a), _e(e)) for e, a, _ in fields) + ")"
def _has_ar_sql(fields): return "(" + " OR ".join(_f(a) for _, a, _ in fields) + ")"

def labels(): return {k: v[2] for k, v in TYPES.items()}

def listing(c, typ=None, status="missing", q=None, limit=50, offset=0):
    try: limit = max(1, min(100, int(limit)))
    except Exception: limit = 50
    try: offset = max(0, int(offset))
    except Exception: offset = 0
    counts = {}
    for k, (tb, pk, _, fl, ex) in TYPES.items():
        base = "FROM %s WHERE %s%s" % (tb, _has_ar_sql(fl), ex)
        tot = c.execute("SELECT COUNT(*) " + base).fetchone()[0]
        mis = c.execute("SELECT COUNT(*) " + base + " AND " + _missing_sql(fl)).fetchone()[0]
        counts[k] = {"missing": mis, "done": tot - mis, "total": tot}
    items = []
    types = [typ] if typ in TYPES else list(TYPES)
    if status not in ("missing", "done", "all"): status = "missing"
    q = (q or "").strip()
    for k in types:
        tb, pk, _, fl, ex = TYPES[k]
        w = "%s%s" % (_has_ar_sql(fl), ex); args = []
        if status == "missing": w += " AND " + _missing_sql(fl)
        elif status == "done": w += " AND NOT " + _missing_sql(fl)
        if q:
            w += " AND (" + " OR ".join("%s LIKE ?" % a for _, a, _ in fl) + ")"; args += ["%" + q + "%"] * len(fl)
        cols = ", ".join("%s AS ar%d, %s AS en%d" % (a, i, e, i) for i, (e, a, _) in enumerate(fl))
        for r in c.execute("SELECT %s AS _id, %s FROM %s WHERE %s ORDER BY %s DESC" % (pk, cols, tb, w, pk), args).fetchall():
            items.append({"type": k, "id": r["_id"], "fields": [
                {"key": e, "label": lb, "ar": (r["ar%d" % i] or ""), "en": (r["en%d" % i] or "")} for i, (e, a, lb) in enumerate(fl)]})
    total = len(items)
    return {"counts": counts, "labels": labels(), "total": total, "items": items[offset:offset + limit]}
