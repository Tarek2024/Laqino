"""سجل الأخطاء (error_log): مصدر واحد لكل عطل في السيرفر أو التطبيق — إضافة فقط، لا يمس أي جدول قائم.

الفكرة: نفس الخطأ يتجمّع في صف واحد ببصمة (fingerprint) مع عدّاد تكرار وأول/آخر ظهور، بدل ما يغرق الجدول.
لا تُخزَّن أي بيانات حساسة: الرسائل والـstack بتتنضّف من التوكنات وأرقام الموبايل، واليوزر بيتخزن كرقم فقط.
"""
import hashlib, re, sqlite3, time

SOURCES = ("server", "app")
STATUSES = ("new", "seen", "fixed")
LIM = {"path": 200, "kind": 60, "message": 500, "stack": 4000, "app_version": 40}

_DDL = """
CREATE TABLE IF NOT EXISTS error_log(
  id INTEGER PRIMARY KEY,
  fingerprint TEXT NOT NULL,
  source TEXT NOT NULL CHECK(source IN('server','app')),
  path TEXT, kind TEXT, message TEXT, stack TEXT,
  app_version TEXT, region_id INTEGER, user_id INTEGER,
  count INTEGER NOT NULL DEFAULT 1,
  first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'new' CHECK(status IN('new','seen','fixed'))
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_error_log_fp ON error_log(fingerprint);
CREATE INDEX IF NOT EXISTS ix_error_log_recent ON error_log(last_seen DESC);
"""

# أنماط حساسة: توكنات Bearer/JWT، مفاتيح طويلة، أرقام موبايل، إيميلات
_JWT = re.compile(r"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{5,}\b")
_BEARER = re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._\-]{8,}")
_HEX = re.compile(r"\b[A-Fa-f0-9]{32,}\b")
_PHONE = re.compile(r"\+?\d{10,15}")
_EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")


def install(c):
    c.executescript(_DDL)


def sanitize(v, field):
    """ينضّف نصًا قبل تخزينه: يشيل التوكنات/الموبايل/الإيميل ويقتطع للحد المسموح. يرجع نصًا أو None."""
    if v is None: return None
    s = str(v)
    s = _JWT.sub("[token]", s); s = _BEARER.sub("Bearer [token]", s); s = _HEX.sub("[hex]", s)
    s = _EMAIL.sub("[email]", s); s = _PHONE.sub("[phone]", s)
    s = s.strip()
    if not s: return None
    return s[:LIM.get(field, 200)]


def _int(v, default=None):
    try: return int(v)
    except (TypeError, ValueError): return default


def fingerprint(source, path, kind, message, stack):
    """بصمة مستقرة: المصدر + المسار + نوع الخطأ + أول سطر من الرسالة/الـstack بلا أرقام متغيّرة."""
    head = (stack or "").strip().splitlines()
    tail = head[-1] if head else ""
    base = "%s|%s|%s|%s|%s" % (source or "", path or "", kind or "", (message or "")[:120], tail[:160])
    base = re.sub(r"\d+", "#", base)  # أرقام الطلبات/المعرّفات ما تفرّقش نفس العطل
    return hashlib.sha1(base.encode("utf-8", "replace")).hexdigest()


def record(c, source, path=None, kind=None, message=None, stack=None, app_version=None, region_id=None, user_id=None, now=None):
    """يسجّل عطلًا (أو يزوّد عدّاد عطل معروف). best effort: لا يفشل العملية الأصلية أبدًا. يرجع id أو None."""
    try:
        if source not in SOURCES: source = "server"
        now = int(now or time.time())
        path = sanitize(path, "path"); kind = sanitize(kind, "kind")
        message = sanitize(message, "message"); stack = sanitize(stack, "stack")
        app_version = sanitize(app_version, "app_version")
        fp = fingerprint(source, path, kind, message, stack)
        row = c.execute("SELECT id FROM error_log WHERE fingerprint=?", (fp,)).fetchone()
        if row:
            c.execute("UPDATE error_log SET count=count+1,last_seen=?,region_id=COALESCE(?,region_id),user_id=COALESCE(?,user_id) WHERE id=?",
                      (now, _int(region_id), _int(user_id), row["id"]))
            return row["id"]
        cur = c.execute("INSERT INTO error_log(fingerprint,source,path,kind,message,stack,app_version,region_id,user_id,count,first_seen,last_seen,status) VALUES(?,?,?,?,?,?,?,?,?,1,?,?,'new')",
                        (fp, source, path, kind, message, stack, app_version, _int(region_id), _int(user_id), now, now))
        return cur.lastrowid
    except sqlite3.Error:
        return None


def listing(c, source=None, status=None, q=None, since=None, until=None, limit=50, offset=0):
    """قراءة فقط للأدمن: فلاتر المصدر/الحالة/نص البحث/الفترة، الأحدث آخر ظهورًا أولًا."""
    w, a = ["1=1"], []
    if source in SOURCES: w.append("source=?"); a.append(source)
    if status in STATUSES: w.append("status=?"); a.append(status)
    if q: w.append("(message LIKE ? OR path LIKE ? OR kind LIKE ?)"); t = "%" + str(q)[:100] + "%"; a += [t, t, t]
    if _int(since): w.append("last_seen>=?"); a.append(_int(since))
    if _int(until): w.append("last_seen<=?"); a.append(_int(until))
    try: limit = max(1, min(int(limit), 200))
    except (TypeError, ValueError): limit = 50
    try: offset = max(0, int(offset))
    except (TypeError, ValueError): offset = 0
    rows = [dict(r) for r in c.execute("SELECT id,fingerprint,source,path,kind,message,stack,app_version,region_id,user_id,count,first_seen,last_seen,status FROM error_log WHERE " + " AND ".join(w) + " ORDER BY last_seen DESC, id DESC LIMIT ? OFFSET ?", (*a, limit, offset))]
    total = c.execute("SELECT COUNT(*) FROM error_log WHERE " + " AND ".join(w), tuple(a)).fetchone()[0]
    return rows, total
