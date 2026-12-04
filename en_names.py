# لاقينو — الأسماء الإنجليزية للكيانات اللي العميل بيقراها (محلات، صيدليات، منتجات، إعلانات، تصنيفات).
# إضافة فقط: أعمدة اختيارية name_en / title_en على الجداول القائمة، مفيش أي إعادة كتابة صفوف ومفيش تغيير
# في أي سلوك عربي. الصف اللي مالوش اسم إنجليزي بيفضل زي ما هو، والواجهة بتقع على العربي (entityName/entityTitle).
# الحقول الزيادة بتتحط في رد JSON عند الإرسال (H.send) فكل المسارات اللي التطبيق بيقراها بتشيلها معاها.
import sqlite3, threading, time

NAME_TABLES = ("providers", "shops", "shop_items", "shop_categories", "categories", "shop_types")  # عمود name_ar
TITLE_TABLES = ("product_offers", "listings")  # عمود title
_TTL = 60  # ثانية: الخرايط بتتبني تاني بعد دقيقة كحد أقصى، فمفيش استعلام لكل رد
_DB = {"path": None}
_CACHE = {"at": 0.0, "names": {}, "titles": {}}
_LOCK = threading.Lock()


def bind(path):
    """يُستدعى من server.init بمسار قاعدة البيانات (الوحدة لا تستورد server)."""
    _DB["path"] = path


def _conn():
    p = _DB["path"]
    if not p:
        return None
    c = sqlite3.connect(p, timeout=10)
    c.row_factory = sqlite3.Row
    return c


def _add(c, table, col):
    try:
        cols = {r[1] for r in c.execute("PRAGMA table_info(%s)" % table)}
        if cols and col not in cols:
            c.execute("ALTER TABLE %s ADD COLUMN %s TEXT" % (table, col))
    except sqlite3.Error:
        pass


def _ensure(c):
    """تضمن وجود الأعمدة الاختيارية. آمنة على قاعدة قديمة وبتتكرر من غير أثر."""
    for t in NAME_TABLES:
        _add(c, t, "name_en")
    for t in TITLE_TABLES:
        _add(c, t, "title_en")
    try:
        c.commit()
    except sqlite3.Error:
        pass


def _pairs(c, table, src, dst):
    out = {}
    try:
        for r in c.execute("SELECT %s AS ar,%s AS en FROM %s WHERE %s IS NOT NULL AND TRIM(%s)<>''" % (src, dst, table, dst, dst)):
            ar = (r["ar"] or "").strip()
            en = (r["en"] or "").strip()
            if ar and en:
                out.setdefault(ar, en)
    except sqlite3.Error:
        pass
    return out


def _load():
    now = time.time()
    with _LOCK:
        if now - _CACHE["at"] < _TTL and (_CACHE["names"] or _CACHE["titles"]):
            return _CACHE["names"], _CACHE["titles"]
        names, titles = {}, {}
        c = _conn()
        if c is None:
            return {}, {}
        try:
            _ensure(c)
            for t in NAME_TABLES:
                for k, v in _pairs(c, t, "name_ar", "name_en").items():
                    names.setdefault(k, v)
            for t in TITLE_TABLES:
                for k, v in _pairs(c, t, "title", "title_en").items():
                    titles.setdefault(k, v)
        except sqlite3.Error:
            return {}, {}
        finally:
            c.close()
        _CACHE.update(at=now, names=names, titles=titles)
        return names, titles


def decorate(obj):
    """بيرجع نفس الرد ومعاه name_en/title_en لما يكون فيه اسم إنجليزي معروف. مبيغيّرش أي حقل قائم."""
    try:
        names, titles = _load()
    except Exception:
        return obj
    if not names and not titles:
        return obj
    return _walk(obj, names, titles)


def _walk(o, names, titles):
    if isinstance(o, dict):
        out = None
        ar = o.get("name_ar")
        if isinstance(ar, str) and not o.get("name_en"):
            en = names.get(ar.strip())
            if en:
                out = dict(o)
                out["name_en"] = en
        ti = o.get("title")
        if isinstance(ti, str) and not o.get("title_en"):
            en = titles.get(ti.strip())
            if en:
                out = out or dict(o)
                out["title_en"] = en
        if out is None:
            for k, v in o.items():
                if isinstance(v, (dict, list)):
                    nv = _walk(v, names, titles)
                    if nv is not v:
                        out = out or dict(o)
                        out[k] = nv
            return out or o
        for k, v in o.items():
            if isinstance(v, (dict, list)):
                out[k] = _walk(v, names, titles)
        return out
    if isinstance(o, list):
        ch = [_walk(x, names, titles) for x in o]
        return ch if any(a is not b for a, b in zip(ch, o)) else o
    return o
