"""لاقينو — الاسم الإنجليزي (name_en) لكل جدول اسمه يظهر للمستخدم كاسم.

القواعد المتفق عليها:
- العمود إضافي واختياري (nullable). لا نمسّ name_ar ولا أي عمود قائم.
- لا نترجم ولا نخمّن أي اسم موجود: يبقى NULL حتى يكتبه الأدمن من اللوحة.
- أي صف بلا name_en يرجع للعربية كما هو اليوم، فالعملاء القدامى لا يتأثرون.
- الترحيل idempotent: نضيف العمود الناقص فقط، وبفحص PRAGMA قبل الإضافة
  (CREATE TABLE IF NOT EXISTS لا يضيف أعمدة لجدول موجود).
"""
import sqlite3

# الجداول التي تحمل اسمًا يظهر للمستخدم. shop_types مُضمَّن لأن اسم نوع المحل
# يظهر في واجهة المحلات، وكذلك أقسام المحل وأصنافه.
TABLES = (
    "regions", "categories", "vehicle_types", "providers", "specialties",
    "doctors", "labs",
    "shop_types", "shops", "shop_categories", "shop_items",
)


def ensure(c):
    """يضيف عمود name_en الناقص لكل جدول في TABLES. بلا حذف وبلا إعادة بناء."""
    for t in TABLES:
        cols = {r[1] for r in c.execute("PRAGMA table_info(%s)" % t)}
        if cols and "name_en" not in cols:
            try:
                c.execute("ALTER TABLE %s ADD COLUMN name_en TEXT" % t)
            except sqlite3.OperationalError:
                pass
    c.commit()


def _get(row, key):
    try:
        return row[key]
    except (KeyError, IndexError, TypeError):
        return None


def name_of(row, ar_key="name_ar", en_key="name_en", ar_first=False):
    """الاسم المعروض: الإنجليزي إن كان مكتوبًا، وإلا العربي.

    ar_first=True (طلب عربي بـX-Lang: ar): العربي الأول، والإنجليزي fallback لو العربي فاضي.
    الافتراضي زي ما هو (إنجليزي أولًا) فمفيش أي رد قديم بيتغيّر."""
    en = (_get(row, en_key) or "")
    en = en.strip() if isinstance(en, str) else ""
    ar = _get(row, ar_key)
    ar = ar.strip() if isinstance(ar, str) else ("" if ar is None else str(ar))
    if ar_first:
        return ar or en
    if en:
        return en
    return ar


def fields(row, ar_key="name_ar", en_key="name_en"):
    """حقول الاسم الثلاثة لأي صف/قاموس: name_ar كما هو، name_en الخام (قد يكون NULL)،
    و name المترجَم مع fallback للعربية."""
    return {"name_ar": _get(row, ar_key), "name_en": _get(row, en_key), "name": name_of(row, ar_key, en_key)}


def localize(obj, ar_first=False):
    """يمرّ على رد JSON ويضيف name = name_en وإلا name_ar لكل قاموس فيه name_ar.
    name_en لا يُضاف إن لم يكن الصف قد حمله، حتى لا يُوهم العميل بأن القيمة NULL.
    ar_first=True للطلب العربي (X-Lang: ar): الاسم العربي الأول — اختيار بس، مفيش تغيير داتا."""
    if isinstance(obj, dict):
        out = {k: localize(v, ar_first) for k, v in obj.items()}
        if "name_ar" in out:
            out["name"] = name_of(out, ar_first=ar_first)
        return out
    if isinstance(obj, list):
        return [localize(x, ar_first) for x in obj]
    return obj


def name_sql(alias, en=False):
    """تعبير SQL لاسم الصف حسب لغة الطلب — اختيار بس، والداتا ما بتتغيّرش.

    طلب عربي → العربي الأول (ورجع للإنجليزي لو العربي فاضي)، وطلب إنجليزي → العكس.
    alias زي "s" أو "rg" (بيتكتب "s." قبل العمود).
    """
    a = (alias + ".") if alias else ""
    if en:
        return "COALESCE(NULLIF(%sname_en,''),%sname_ar)" % (a, a)
    return "COALESCE(NULLIF(%sname_ar,''),%sname_en)" % (a, a)
