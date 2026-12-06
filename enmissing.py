"""«ناقص إنجليزي»: تجميع للقراءة فقط لكل حقل عربي مكتوب وحقله الإنجليزي فارغ (للأدمن).
التصدير/الاستيراد هنا: CSV بأعمدة ثابتة، والتطبيق محصور في الأعمدة الإنجليزية المعلنة في TYPES فقط، وبباراميترات دائمًا."""
import csv, io, re
# type: (table, pk, label, [(en_key, ar_col, label)], extra_where)
TYPES = {
    "providers": ("providers", "user_id", "الصيدليات", [("name_en", "name_ar", "الاسم"), ("address_en", "address", "العنوان")], ""),
    "doctors": ("doctors", "id", "الأطباء", [("name_en", "name_ar", "الاسم"), ("clinic_name_en", "clinic_name", "العيادة"), ("address_en", "address", "العنوان")], ""),
    "labs": ("labs", "id", "المعامل", [("name_en", "name_ar", "الاسم"), ("address_en", "address", "العنوان"), ("hours_en", "hours", "المواعيد")], ""),
    "shops": ("shops", "id", "المحلات", [("name_en", "name_ar", "الاسم")], ""),
    "shop_items": ("shop_items", "id", "أصناف المحلات", [("name_en", "name_ar", "الاسم")], " AND status='active'"),
    "products": ("product_offers", "id", "منتجات الصيدليات", [("title_en", "title", "العنوان"), ("description_en", "description", "الوصف")], " AND status<>'deleted'"),
    "exchange": ("exchange_deals", "id", "سوق الصيدليات", [("title_en", "title", "العنوان"), ("details_en", "details", "التفاصيل")], " AND status<>'deleted'"),
    "categories": ("categories", "id", "التصنيفات", [("name_en", "name_ar", "الاسم")], ""),
    "regions": ("regions", "id", "المناطق", [("name_en", "name_ar", "الاسم")], ""),
}
# الأنواع اللي مفتاحها مركّب: عمود إضافي بيدخل في ref بالشكل "<shop_id>:<item_id>"
COMPOSITE = {"shop_items": "shop_id"}
# أقصى طول لكل حقل إنجليزي (نفس حدود مسارات الأدمن القائمة)
FIELD_MAX = {
    ("providers", "name_en"): 120, ("providers", "address_en"): 200,
    ("doctors", "name_en"): 120, ("doctors", "clinic_name_en"): 120, ("doctors", "address_en"): 200,
    ("labs", "name_en"): 120, ("labs", "address_en"): 200, ("labs", "hours_en"): 500,
    ("shops", "name_en"): 80, ("shop_items", "name_en"): 80,
    ("products", "title_en"): 160, ("products", "description_en"): 1000,
    ("exchange", "title_en"): 160, ("exchange", "details_en"): 1000,
    ("categories", "name_en"): 60, ("regions", "name_en"): 60,
}
CSV_COLS = ("type", "ref", "field", "label", "ar", "en")
MAX_IMPORT_BYTES, MAX_IMPORT_ROWS = 2_000_000, 5000


def _e(col): return "TRIM(COALESCE(%s,''))=''" % col
def _f(col): return "TRIM(COALESCE(%s,''))<>''" % col
def _missing_sql(fields): return "(" + " OR ".join("(%s AND %s)" % (_f(a), _e(e)) for e, a, _ in fields) + ")"
def _has_ar_sql(fields): return "(" + " OR ".join(_f(a) for _, a, _ in fields) + ")"

def labels(): return {k: v[2] for k, v in TYPES.items()}


def _collect(c, typ=None, status="missing", q=None):
    """كل الصفوف المطابقة للفلاتر (بلا ترقيم صفحات) — تستخدمها القائمة والتصدير معًا."""
    items = []
    types = [typ] if typ in TYPES else list(TYPES)
    if status not in ("missing", "done", "all"): status = "missing"
    q = (q or "").strip()
    for k in types:
        tb, pk, _, fl, ex = TYPES[k]
        comp = COMPOSITE.get(k)
        w = "%s%s" % (_has_ar_sql(fl), ex); args = []
        if status == "missing": w += " AND " + _missing_sql(fl)
        elif status == "done": w += " AND NOT " + _missing_sql(fl)
        if q:
            w += " AND (" + " OR ".join("%s LIKE ?" % a for _, a, _ in fl) + ")"; args += ["%" + q + "%"] * len(fl)
        cols = ", ".join("%s AS ar%d, %s AS en%d" % (a, i, e, i) for i, (e, a, _) in enumerate(fl))
        sel = "SELECT %s AS _id, %s%s FROM %s WHERE %s ORDER BY %s DESC" % (pk, (comp + " AS _k, ") if comp else "", cols, tb, w, pk)
        for r in c.execute(sel, args).fetchall():
            it = {"type": k, "id": r["_id"], "ref": ("%s:%s" % (r["_k"], r["_id"])) if comp else str(r["_id"]), "fields": [
                {"key": e, "label": lb, "ar": (r["ar%d" % i] or ""), "en": (r["en%d" % i] or "")} for i, (e, a, lb) in enumerate(fl)]}
            if comp: it["shop_id"] = r["_k"]
            items.append(it)
    return items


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
    items = _collect(c, typ=typ, status=status, q=q)
    return {"counts": counts, "labels": labels(), "total": len(items), "items": items[offset:offset + limit]}


def to_csv(items):
    """CSV بترميز UTF-8 مع BOM (يفتح في إكسل العربي صح) وأعمدة ثابتة: type, ref, field, label, ar, en."""
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\r\n")
    w.writerow(CSV_COLS)
    for it in items:
        for f in it["fields"]:
            w.writerow([it["type"], it["ref"], f["key"], f["label"], f["ar"], f["en"]])
    return b"\xef\xbb\xbf" + out.getvalue().encode("utf-8")


def _hdr(s): return re.sub(r"[^a-z_]+", "", str(s or "").strip().lower())


def parse_csv(raw):
    """يقرأ نفس ملف التصدير بالأعمدة بالاسم (مش بالترتيب). يرجّع [{row, type, ref, field, en}] أو يرفع ValueError."""
    if isinstance(raw, bytes):
        if len(raw) > MAX_IMPORT_BYTES: raise ValueError("الملف أكبر من 2 ميجابايت")
        try: text = raw.decode("utf-8-sig")
        except UnicodeDecodeError: raise ValueError("الملف لازم يكون UTF-8")
    else:
        text = str(raw or "")
        if len(text.encode("utf-8")) > MAX_IMPORT_BYTES: raise ValueError("الملف أكبر من 2 ميجابايت")
        text = text.lstrip("\ufeff")
    if not text.strip(): raise ValueError("الملف فاضي")
    rd = csv.DictReader(io.StringIO(text))
    names = {}
    for h in (rd.fieldnames or []):
        names.setdefault(_hdr(h), h)
    missing = [n for n in ("type", "ref", "field", "en") if n not in names]
    if missing: raise ValueError("أعمدة ناقصة: " + ", ".join(missing))
    rows = []
    for i, r in enumerate(rd, start=2):  # 2 = أول صف بيانات بعد سطر العناوين
        if len(rows) >= MAX_IMPORT_ROWS: raise ValueError("عدد الصفوف أكبر من %d" % MAX_IMPORT_ROWS)
        rows.append({"row": i, "type": (r.get(names["type"]) or "").strip(), "ref": (r.get(names["ref"]) or "").strip(),
                     "field": (r.get(names["field"]) or "").strip(), "en": re.sub(r"\s+", " ", (r.get(names["en"]) or "")).strip()})
    if not rows: raise ValueError("مفيش صفوف في الملف")
    return rows


def _cols(k, key):
    """(table, column) للحقل الإنجليزي المطلوب — من TYPES فقط، فلا يدخل أي اسم عمود من الملف في SQL."""
    tb, pk, _, fl, ex = TYPES[k]
    for e, a, _ in fl:
        if e == key: return tb, e
    return None


def apply(c, rows):
    """يطبّق الترجمة على الخانة المطلوبة بس. يرجّع {updated, skipped, errors:[{row,reason}], applied:[...]}."""
    import time
    updated, errors, applied = 0, [], []
    for r in rows:
        k, ref, key, en = r["type"], r["ref"], r["field"], r["en"]
        if not en:
            errors.append({"row": r["row"], "reason": "مفيش ترجمة في عمود en"}); continue
        if k not in TYPES:
            errors.append({"row": r["row"], "reason": "نوع غير معروف: " + k[:40]}); continue
        fc = _cols(k, key)
        if not fc:
            errors.append({"row": r["row"], "reason": "حقل غير معروف: " + key[:40]}); continue
        tb, col = fc
        mx = FIELD_MAX.get((k, col), 300)
        if len(en) > mx:
            errors.append({"row": r["row"], "reason": "أطول من %d حرفًا" % mx}); continue
        comp = COMPOSITE.get(k)
        if comp:
            m = re.fullmatch(r"\s*(\d{1,9})\s*:\s*(\d{1,9})\s*", ref or "")
            if not m:
                errors.append({"row": r["row"], "reason": "ref لازم يكون shop_id:item_id"}); continue
            shop_id, item_id = int(m[1]), int(m[2])
            if not c.execute("SELECT 1 FROM %s WHERE id=? AND %s=?%s" % (tb, comp, TYPES[k][4]), (item_id, shop_id)).fetchone():
                errors.append({"row": r["row"], "reason": "الصنف مش موجود"}); continue
            cur = c.execute("UPDATE %s SET %s=?,updated_at=? WHERE id=? AND %s=?" % (tb, col, comp), (en, int(time.time()), item_id, shop_id))
        else:
            if not re.fullmatch(r"\d{1,9}", ref or ""):
                errors.append({"row": r["row"], "reason": "ref غير صالح"}); continue
            if not c.execute("SELECT 1 FROM %s WHERE id=?" % tb, (int(ref),)).fetchone():
                errors.append({"row": r["row"], "reason": "السجل مش موجود"}); continue
            cur = c.execute("UPDATE %s SET %s=? WHERE id=?" % (tb, col), (en, int(ref)))
        if cur.rowcount:
            updated += 1; applied.append({"type": k, "ref": ref, "field": col, "en": en})
        else:
            errors.append({"row": r["row"], "reason": "مفيش تغيير"})
    return {"updated": updated, "skipped": len(errors), "errors": errors, "applied": applied}
