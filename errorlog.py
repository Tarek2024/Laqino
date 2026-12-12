"""سجل الأخطاء (error_log): مصدر واحد لكل فشل في السيرفر أو التطبيق — إضافة فقط، لا يمس أي جدول قائم.

الفكرة: نفس الفشل يتجمّع في صف واحد ببصمة (fingerprint) مع عدّاد تكرار وأول/آخر ظهور.
التجميع بالكود + المسار (endpoint) — مش بالنص العربي — زي عقد الكتالوج (7 ديسمبر 2026).
الحقول: ts(first_seen/last_seen), code, http_status, method, endpoint, user_id, role, region_id,
request_id, message (message_ar), stack (والبصمة stack_hash), payload مختصر, severity.
لا تُخزَّن أي بيانات حساسة: الرسائل والـstack بتتنضّف من التوكنات وأرقام الموبايل والإيميلات.
"""
import hashlib, hmac, os, re, sqlite3, time

SOURCES = ("server", "app")
STATUSES = ("new", "seen", "fixed")
KINDS = ("http", "warning", "exception", "client")
LIM = {"path": 200, "kind": 60, "message": 500, "stack": 4000, "app_version": 40, "code": 60, "method": 10, "role": 20, "request_id": 64, "endpoint": 200, "payload": 400}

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
# أعمدة العقد الجديدة (تتضاف على قواعد موجودة بـALTER، بلا أي مساس بالصفوف القديمة)
_NEW_COLS = (("code", "TEXT"), ("http_status", "INTEGER"), ("method", "TEXT"), ("endpoint", "TEXT"),
             ("role", "TEXT"), ("request_id", "TEXT"), ("severity", "TEXT"), ("payload", "TEXT"),
             ("acct", "TEXT"), ("acct_hash", "TEXT"), ("client", "TEXT"))  # معرّف الحساب المقنّع في محاولات الدخول (10 ديسمبر 2026)

# أنماط حساسة: توكنات Bearer/JWT، مفاتيح طويلة، أرقام موبايل، إيميلات
_JWT = re.compile(r"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{5,}\b")
_BEARER = re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._\-]{8,}")
_HEX = re.compile(r"\b[A-Fa-f0-9]{32,}\b")
_PHONE = re.compile(r"\+?\d{10,15}")
_EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")


def install(c):
    c.executescript(_DDL)
    have = {r[1] for r in c.execute("PRAGMA table_info(error_log)")}
    for name, typ in _NEW_COLS:
        if name not in have:
            c.execute("ALTER TABLE error_log ADD COLUMN %s %s" % (name, typ))
    c.execute("CREATE INDEX IF NOT EXISTS ix_error_log_code ON error_log(code, endpoint)")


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


def acct_mask(phone):
    """معرّف مقنّع للحساب اللي اتحاول عليه: آخر ٤ أرقام بس. الرقم الكامل ما يتخزّنش في السجل (10 ديسمبر 2026)."""
    d = re.sub(r"\D", "", str(phone or ""))
    return ("****" + d[-4:]) if len(d) >= 4 else "****"


def acct_hash(phone):
    """بصمة ثابتة للرقم: نفس الحساب = نفس القيمة في كل الصفوف، ومن غير ما نخزّن الرقم نفسه.

    أمان (١٢ ديسمبر ٢٠٢٦): مساحة أرقام الموبايل صغيرة، فـsha256 بمِلح ثابت بيتكسر بجدول جاهز.
    لو `LAQINO_LOG_HMAC_KEY` مضبوط في البيئة، البصمة بقت HMAC-SHA256 بمفتاح سري — مفيش جدول
    جاهز يفكها من غير المفتاح. لو المفتاح مش مضبوط، بنرجع للسلوك القديم عشان الصفوف القديمة
    تفضل متطابقة ومايتكسرش أي حاجة (التنبيه بإن المفتاح ناقص بيطلع من release_check).
    """
    d = re.sub(r"\D", "", str(phone or ""))
    if not d:
        return None
    msg = ("laqino-acct|" + d).encode("utf-8")
    key = os.environ.get("LAQINO_LOG_HMAC_KEY", "").strip()
    if key:
        return hmac.new(key.encode("utf-8"), msg, hashlib.sha256).hexdigest()[:12]
    return hashlib.sha256(msg).hexdigest()[:12]


def fingerprint(source, code, method, endpoint, kind, message, stack, extra=None):
    """بصمة مستقرة: المصدر + الكود + المسار + الطريقة. الكود هو المفتاح (زي عقد الكتالوج)،
    والنص بيدخل بس للأخطاء غير المصنّفة (كود فاضي) عشان مختلف الأعطال ما تتلخبطش في صف واحد."""
    if code:
        base = "%s|%s|%s|%s" % (source or "", code, (method or "").upper(), endpoint or "")
    else:
        head = (stack or "").strip().splitlines()
        tail = head[-1] if head else ""
        base = "%s|%s|%s|%s|%s|%s" % (source or "", kind or "", (method or "").upper(), endpoint or "", (message or "")[:120], tail[:160])
    base = re.sub(r"\d+", "#", base)  # أرقام الطلبات/المعرّفات ما تفرّقش نفس العطل
    if extra: base += "|" + str(extra)  # حساب مختلف = صف مختلف (بيتضاف بعد شيل الأرقام عشان البصمة تفضل مميّزة)
    return hashlib.sha1(base.encode("utf-8", "replace")).hexdigest()


def record(c, source, path=None, kind=None, message=None, stack=None, app_version=None, region_id=None, user_id=None,
           code=None, http_status=None, method=None, endpoint=None, role=None, request_id=None, severity=None, payload=None,
           acct=None, acct_hash=None, client=None, now=None):
    """يسجّل فشلًا (أو يزوّد عدّاد فشل معروف). best effort: لا يفشل العملية الأصلية أبدًا. يرجع id أو None."""
    try:
        if source not in SOURCES: source = "server"
        now = int(now or time.time())
        code = (sanitize(code, "code") or None)
        endpoint = sanitize(endpoint or path, "endpoint"); path = sanitize(path or endpoint, "path")
        kind = sanitize(kind, "kind") or ("http" if http_status else "exception")
        message = sanitize(message, "message"); stack = sanitize(stack, "stack")
        app_version = sanitize(app_version, "app_version"); role = sanitize(role, "role")
        request_id = sanitize(request_id, "request_id"); severity = sanitize(severity, "severity")
        payload = sanitize(payload, "payload"); method = (sanitize(method, "method") or "").upper() or None
        acct = sanitize(acct, "acct"); acct_hash = sanitize(acct_hash, "acct_hash"); client = sanitize(client, "client")
        fp = fingerprint(source, code, method, endpoint, kind, message, stack, extra=acct_hash)
        row = c.execute("SELECT id FROM error_log WHERE fingerprint=?", (fp,)).fetchone()
        if row:
            c.execute("UPDATE error_log SET count=count+1,last_seen=?,region_id=COALESCE(?,region_id),user_id=COALESCE(?,user_id),"
                      "role=COALESCE(?,role),request_id=COALESCE(?,request_id),message=COALESCE(message,?),"
                      "acct=COALESCE(?,acct),acct_hash=COALESCE(?,acct_hash),client=COALESCE(?,client),app_version=COALESCE(?,app_version) WHERE id=?",
                      (now, _int(region_id), _int(user_id), role, request_id, message, acct, acct_hash, client, app_version, row["id"]))
            return row["id"]
        cur = c.execute("INSERT INTO error_log(fingerprint,source,path,kind,message,stack,app_version,region_id,user_id,count,first_seen,last_seen,status,"
                        "code,http_status,method,endpoint,role,request_id,severity,payload,acct,acct_hash,client) VALUES(?,?,?,?,?,?,?,?,?,1,?,?,'new',?,?,?,?,?,?,?,?,?,?,?)",
                        (fp, source, path, kind, message, stack, app_version, _int(region_id), _int(user_id), now, now,
                         code, _int(http_status), method, endpoint, role, request_id, severity, payload, acct, acct_hash, client))
        return cur.lastrowid
    except sqlite3.Error:
        return None


def _where(source=None, status=None, q=None, since=None, until=None, code=None, region_id=None):
    """شرط الفلترة الواحد للقراءة والتفصية — عشان التفصية تحذف بالظبط اللي الشاشة عدّته."""
    w, a = ["1=1"], []
    if source in SOURCES: w.append("source=?"); a.append(source)
    if status in STATUSES: w.append("status=?"); a.append(status)
    if code: w.append("code=?"); a.append(str(code)[:60])
    if _int(region_id): w.append("region_id=?"); a.append(_int(region_id))
    if q: w.append("(message LIKE ? OR path LIKE ? OR kind LIKE ? OR code LIKE ?)"); t = "%" + str(q)[:100] + "%"; a += [t, t, t, t]
    if _int(since): w.append("last_seen>=?"); a.append(_int(since))
    if _int(until): w.append("last_seen<=?"); a.append(_int(until))
    return w, a


def listing(c, source=None, status=None, q=None, since=None, until=None, limit=50, offset=0, code=None, region_id=None):
    """قراءة فقط للأدمن: فلاتر المصدر/الحالة/الكود/المنطقة/الفترة/نص البحث، الأحدث آخر ظهورًا أولًا."""
    w, a = _where(source, status, q, since, until, code, region_id)
    try: limit = max(1, min(int(limit), 200))
    except (TypeError, ValueError): limit = 50
    try: offset = max(0, int(offset))
    except (TypeError, ValueError): offset = 0
    rows = [dict(r) for r in c.execute("SELECT id,fingerprint,source,path,kind,message,stack,app_version,region_id,user_id,count,first_seen,last_seen,status,"
                                       "code,http_status,method,endpoint,role,request_id,severity,payload,acct,acct_hash,client FROM error_log WHERE " + " AND ".join(w) +
                                       " ORDER BY last_seen DESC, id DESC LIMIT ? OFFSET ?", (*a, limit, offset))]
    total = c.execute("SELECT COUNT(*) FROM error_log WHERE " + " AND ".join(w), tuple(a)).fetchone()[0]
    return rows, total


def counts(c):
    """عدّادات للوحة: عدد الصفوف لكل حالة + عدد الظهور الكلي — قراءة فقط."""
    out = {k: 0 for k in STATUSES}
    for r in c.execute("SELECT status,COUNT(*) n FROM error_log GROUP BY status"):
        out[r["status"]] = int(r["n"])
    out["new_hits"] = int(c.execute("SELECT COALESCE(SUM(count),0) FROM error_log WHERE status='new'").fetchone()[0] or 0)
    return out

_CSV_COLS = ("id", "first_seen", "last_seen", "count", "status", "source", "code", "http_status", "method", "endpoint",
             "message", "acct", "acct_hash", "client", "app_version", "user_id", "role", "region_id", "severity", "request_id", "payload")


def _cell(v):
    if v is None: return ""
    return str(v).replace("\r", " ").replace("\n", " ")


def to_csv(rows):
    """تصدير الصفوف CSV (UTF-8 + BOM عشان إكسل يفتح العربي صح) — قراءة فقط، بنفس فلاتر الشاشة."""
    import csv, io
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(_CSV_COLS)
    for r in rows:
        out = []
        for k in _CSV_COLS:
            v = r.get(k)
            if k in ("first_seen", "last_seen") and v:
                try: v = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(int(v)))
                except (TypeError, ValueError, OSError): pass
            out.append(_cell(v))
        w.writerow(out)
    return ("\ufeff" + buf.getvalue()).encode("utf-8")


def purge(c, confirm_count, status=None, source=None, q=None, since=None, until=None, code=None, region_id=None):
    """تفضية سجل الأخطاء بتأكيد صريح: العدد اللي الشاشة عرضته لازم يطابق الموجود فعلاً.

    مفيش مسح تلقائي في أي مكان — الدالة دي بتتنادى من زرار الأدمن بس.
    ترجع (عدد المحذوف, 0) لو نجحت، أو (None, العدد الحالي) لو العدد اتغير.
    """
    w, a = _where(source, status, q, since, until, code, region_id)
    where = " AND ".join(w)
    n = int(c.execute("SELECT COUNT(*) FROM error_log WHERE " + where, tuple(a)).fetchone()[0])
    try: cc = int(confirm_count)
    except (TypeError, ValueError): return None, n
    if cc != n: return None, n
    c.execute("DELETE FROM error_log WHERE " + where, tuple(a))
    return n, 0
