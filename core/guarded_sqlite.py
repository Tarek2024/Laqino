"""قفل DDL على قواعد البيانات (main) — منع فئة عيب 8 ديسمبر 2026 من جوّه SQLite نفسه.

القاعدة: على أي اتصال عادي، SQLite نفسها بترفض CREATE/DROP/ALTER TABLE وCREATE/DROP INDEX على
الـmain schema — مهما كانت طريقة بناء النص (سطرين، f-string، تجميع في متغير، executescript متعدد،
نص جاي من ملف، DDL جوّه دالة تانية). الفحص هنا مش نصي، فهو مش بيتفوّت.
المسموح: TEMP (التيستات) والـSELECT/INSERT/UPDATE/PRAGMA/TRIGGERS. ممنوع كذلك ATTACH/DETACH وPRAGMA writable_schema.
المسار الوحيد لإعادة بناء جدول: core.rebuild.rebuild_table (بيفتح privileged مؤقت بنفسه).

ليه القفل مهم: الـALTER TABLE ... RENAME في SQLite ≥3.25 بيعيد كتابة أجسام triggers/views اللي
بتشاور على الجدول، فبعد DROP بيفضلوا بيشاوروا على الاسم المؤقت (no such table: main.rx_offers_old)،
وأي كتابة على الجدول الأصلي تقع؛ والـDROP كمان بيشيل triggers الجدول والصفوف ممكن تضيع لو النسخ
ما كملش. القفل بيمنع العملية نفسها قبل ما تحصل.
"""
import contextlib
import sqlite3

# الأكواد اللي بنمنعها على main (TEMP ليها أكواد منفصلة فمسموحة)
BLOCKED = {
    sqlite3.SQLITE_CREATE_TABLE: "CREATE TABLE",
    sqlite3.SQLITE_DROP_TABLE: "DROP TABLE",
    sqlite3.SQLITE_ALTER_TABLE: "ALTER TABLE",
    sqlite3.SQLITE_CREATE_INDEX: "CREATE INDEX",
    sqlite3.SQLITE_DROP_INDEX: "DROP INDEX",
    sqlite3.SQLITE_CREATE_VIEW: "CREATE VIEW",
}
TEMP_ACTIONS = {sqlite3.SQLITE_CREATE_TEMP_TABLE, sqlite3.SQLITE_CREATE_TEMP_INDEX}


class SchemaLocked(RuntimeError):
    """DDL على الـmain schema من اتصال عادي."""


MSG = ("%s على الـmain schema ممنوعة من اتصال عادي (قفل DDL — قرار المالك 8 ديسمبر 2026).\n"
       "لو عدّت في البرودكشن: الجدول القديم بيتمسح والصفوف بتضيع أو تقعد مركونة في جدول مؤقت، "
       "وأجسام triggers/views بتفضل بتشاور على اسم مش موجود فالسيرفر ما يقومش بعد النشر (crash loop) — "
       "ده بالظبط اللي وقّع /api/admin/prescriptions/<id>/forward-many بـ500 «no such table: main.rx_offers_old».\n"
       "البديل: core.rebuild.rebuild_table(c, \"<table>\", \"<DDL>\", COLUMNS, source={...}) — "
       "هو المسار الوحيد المسموح، وبيمسك النسخ الآمن والعدّ وفحص الـFKs وإرجاع الـtriggers.")


def _allow_all(*_a):
    return sqlite3.SQLITE_OK


def _make_authorizer(conn):
    """الـauthorizer بيرجّع DENY ويسجّل نوع العملية على الاتصال؛ الغلاف (GuardedConnection) بيحوّله
    لاستثناء SchemaLocked برسالة مفهومة — لأن pysqlite بيحوّل أي رفض لـ«not authorized» بلا تفاصيل."""
    def _auth(action, arg1, arg2, dbname, source):
        if action in (sqlite3.SQLITE_ATTACH, sqlite3.SQLITE_DETACH):
            try: conn._denied = "ATTACH/DETACH قاعدة تانية (بيفتح باب DDL باسم مستعار)"
            except Exception: pass
            return sqlite3.SQLITE_DENY
        if action == sqlite3.SQLITE_PRAGMA and str(arg1 or "").lower() in ("writable_schema", "schema_version"):
            try: conn._denied = "PRAGMA %s (بيعدّل السكيما من غير DDL)" % arg1
            except Exception: pass
            return sqlite3.SQLITE_DENY
        if action in TEMP_ACTIONS:
            return sqlite3.SQLITE_OK
        label = BLOCKED.get(action)
        if label and (dbname in (None, "", "main")):
            try: conn._denied = label
            except Exception: pass
            return sqlite3.SQLITE_DENY
        return sqlite3.SQLITE_OK
    return _auth


class GuardedConnection(sqlite3.Connection):
    """اتصال عادي بقفل DDL: بيرمي SchemaLocked برسالة فيها الأثر والبديل."""

    def __init__(self, *a, **k):
        super().__init__(*a, **k)
        self._denied = None

    def _guard(self, fn, *a, **k):
        self._denied = None
        try:
            return fn(*a, **k)
        except sqlite3.DatabaseError:
            if self._denied:
                label, self._denied = self._denied, None
                raise SchemaLocked(MSG % label) from None
            raise

    def execute(self, *a, **k): return self._guard(super().execute, *a, **k)
    def executemany(self, *a, **k): return self._guard(super().executemany, *a, **k)
    def executescript(self, *a, **k): return self._guard(super().executescript, *a, **k)


def install(c):
    """يحط القفل على اتصال عادي. أي محاولة DDL على main بترمي SchemaLocked."""
    try: c._guarded = True
    except Exception: pass
    c.set_authorizer(_make_authorizer(c))
    return c


@contextlib.contextmanager
def privileged(c):
    """فتح مؤقت للقفل — لـcore.rebuild.rebuild_table فقط (ومسار الإقلاع الموثّق في server.init)."""
    try:
        c.set_authorizer(_allow_all)
    except sqlite3.Error:
        pass
    try:
        yield c
    finally:
        try:
            # القفل بيرجع زي ما كان: اتصال الإقلاع بيفضل مفتوح لحد آخر init، والاتصال العادي بيتقفل
            if getattr(c, "_guarded", False) and not getattr(c, "_boot_open", False):
                install(c)
        except sqlite3.Error:
            pass


def allow_boot(c):
    """مسار الإقلاع: server.init هو المكان الموثّق الوحيد اللي بينشئ المخطط/يزوّد أعمدة.
    الاتصال هنا قصير العمر ومش بيتسرب لمعالجة الطلبات (كل طلب بيفتح db() مقفول)."""
    try:
        c._boot_open = True
        c.set_authorizer(_allow_all)
    except sqlite3.Error:
        pass
    return c
