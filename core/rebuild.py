"""إعادة بناء جدول في SQLite بأمان — عيب 8 ديسمبر 2026 (no such table: main.rx_offers_old).

SQLite مابيسمحش بتعديل CHECK أو ترتيب الأعمدة، فإعادة البناء = RENAME للقديم ثم CREATE ثم
INSERT ... SELECT ثم DROP. الخطر اللي ضرب البرودكشن: من SQLite 3.25 الـRENAME بيعيد كتابة
أجسام الـtriggers/views اللي بتشاور على الجدول، فبعد DROP بيفضلوا بيشاوروا على الاسم المؤقت
(no such table: main.<table>_old) وأي INSERT على الجدول الأصلي يقع.

كل الخطوات في مكان واحد:
  • PRAGMA legacy_alter_table=ON حوالين إعادة البناء: الـRENAME يغيّر الاسم بس، ومابيلمسش
    أجسام الـtriggers/views (وبيرجع OFF في finally).
  • معاملة واحدة (BEGIN IMMEDIATE) + rollback صريح عند أي فشل.
  • تنظيف البقايا: <table>_old (الاسم اللي سابه العيب الأصلي) و<table>_legacy و<table>_new — الصفوف
    الناقصة بتتنقل الأول (مع FKs مطفي، فصف يتيم قديم ما يمنعش الدمج) وبعدين الجدول المؤقت
    بيتمسح. لو البقايا بشكل أعمدة مختلف بتتحوّل جانبًا باسم حر (بلا فقدان صف) بدل ما تتعارض
    مع اسم الجدول المؤقت الجديد.
  • triggers الجدول نفسه: بتتسقط قبل الـRENAME وترجع بنفس تعريفها بعد الـDROP (الـDROP بيشيلهم،
    فالسكوت عنهم كان بيفقد مزامنة listings_fts_* بعد ترحيل السوق).
  • فحص عدد الصفوف قبل = بعد.
  • البقايا: لو مش كل صفوف البقايا دخلت (INSERT OR IGNORE تجاهل صفوف موجودة/متعارضة)، الجدول
    بيتحوّل جانبًا لـ<table>_leftover_backup بدل ما يتمسح — مفيش فقد صامت.
  • fk_safe (الافتراضي): PRAGMA foreign_keys=OFF حوالين إعادة البناء، ومقارنة مخالفات
    foreign_key_check **للجدول نفسه** قبل وبعد: صف يتيم قديم ما يمنعش الإقلاع (بيتحفظ زي ما
    هو)، ومخالفة جديدة (عيب في النسخ) تتراجع. الـPRAGMA بترجع ON في finally.
    استثناء: لو الجدول القديم مش معلن فيه أي FK، المخالفات اللي بتظهر بعده بيانات قديمة يتيمة
    مش عيب نسخ — بتتكتب تحذير (error_log) والإقلاع بيكمّل.
    ملاحظة: PRAGMA foreign_keys ما يتغيّرش جوه معاملة، فلو فيه معاملة مفتوحة بتتعمل commit
    قبلها (نفس أسلوب market.migrate / medicine_inquiries في server.py).
لا تستخدمها لجدول ليه أعمدة مولّدة أو FKs داخلية بتشاور على نفسها.
"""
import sqlite3
import sys

from core import guarded_sqlite as _guarded

LEFTOVER_SUFFIXES = ("_old", "_legacy", "_new")  # _new: بقايا محاولة إعادة بناء قديمة انقطعت في النص


def _has_table(c, name):
    return bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)).fetchone())


def _unique_name(c, base):
    name, i = base, 2
    while _has_table(c, name):
        name = "%s_%d" % (base, i); i += 1
    return name


_WARNINGS = []


def _warn(msg, code="REBUILD_LEFTOVER"):
    """تحذير يوصل stderr + سجل الأدمن (error_log) بعد الـcommit — best effort."""
    sys.stderr.write("rebuild: %s\n" % msg)
    _WARNINGS.append((code, msg))


def flush_warnings(c):
    """يكتب التحذيرات المتراكمة في error_log (kind=warning). مفيش فشل لو السجل مش جاهز."""
    msgs = _WARNINGS[:]; del _WARNINGS[:]
    if not msgs: return
    try:
        import errorlog
        if c.in_transaction: c.commit()
        errorlog.install(c)
        for code, m in msgs:
            errorlog.record(c, "server", path="boot:rebuild", kind="warning", code=code,
                            message=m, severity="warning", endpoint="boot:rebuild")
        c.commit()
    except Exception as e:
        sys.stderr.write("rebuild: could not write warning to error_log: %r\n" % (e,))


def _key_cols(c, table):
    pk = [r[1] for r in sorted(c.execute('PRAGMA table_info("%s")' % table), key=lambda r: r[5]) if r[5]]
    return pk or ["id"]


def merge_leftover(c, table, columns, defaults=None):
    """ينقل صفوف البقايا (<table>_old و/أو <table>_legacy) اللي مش موجودة في <table> ثم يمسحهم.
    الدمج بالأعمدة المشتركة (بقايا أقدم ناقصها عمود زي state بتاخد قيمة الـDEFAULT)؛ لو مفيش
    عمود id مشترك الجدول بيتحوّل جانبًا باسم حر (الصفوف بتتحفظ). لازم FKs مطفي (شوف rebuild_table)."""
    moved = 0
    target = {r[1] for r in c.execute('PRAGMA table_info("%s")' % table)}
    for suffix in LEFTOVER_SUFFIXES:
        legacy = table + suffix
        if not _has_table(c, legacy): continue
        have = {r[1] for r in c.execute('PRAGMA table_info("%s")' % legacy)}
        defaults = defaults or {}
        common = [x for x in columns if x in have and x in target]
        fill = [x for x in columns if x in target and x not in have and x in defaults]
        unfillable = [r[1] for r in c.execute('PRAGMA table_info("%s")' % table)
                      if r[1] not in have and r[1] not in defaults and r[3] and r[4] is None and not r[5]]
        if not all(k in common for k in _key_cols(c, table)) or unfillable:
            aside = _unique_name(c, table + "_leftover_backup")
            c.execute("ALTER TABLE %s RENAME TO %s" % (legacy, aside))
            _warn("leftover %s cannot be merged (no key columns or missing %s) — moved aside to %s, rows kept"
                  % (legacy, ",".join(unfillable) or "key", aside))
            continue
        ins = ", ".join(common + fill)
        sel = ", ".join(common + [defaults[x] for x in fill])
        keys = [k for k in _key_cols(c, table) if k in have]
        if not keys:  # من غير عمود مفتاح الشرط بيبقى فاضي وSQL يطلع «WHERE )» ويرمي وقت الإقلاع
            aside = _unique_name(c, table + "_leftover_backup")
            c.execute("ALTER TABLE %s RENAME TO %s" % (legacy, aside))
            _warn("leftover %s: مفيش أعمدة مفتاح مشتركة للدمج — اتحوّل جانبًا لـ%s، الصفوف محفوظة" % (legacy, aside))
            continue
        where = " AND ".join("t.%s=l.%s" % (k, k) for k in keys)
        missing = c.execute("SELECT COUNT(*) FROM %s l WHERE NOT EXISTS (SELECT 1 FROM %s t WHERE %s)" % (legacy, table, where)).fetchone()[0]
        n = c.execute("INSERT OR IGNORE INTO %s(%s) SELECT %s FROM %s" % (table, ins, sel, legacy)).rowcount
        moved += n
        if n < missing:  # فيه صفوف ما دخلتش — ما نمسحش البقايا (فقد صامت)؛ بنحوّلها جانبًا
            aside = _unique_name(c, table + "_leftover_backup")
            c.execute("ALTER TABLE %s RENAME TO %s" % (legacy, aside))
            _warn("leftover %s: دخل %d من %d صف — اتحوّل جانبًا لـ%s بدل المسح، الصفوف محفوظة"
                  % (legacy, n, missing, aside))
            continue
        _warn("leftover %s merged into %s (%d row(s))%s" % (legacy, table, n,
              ", older shape missing %s (defaults used)" % ",".join(fill) if fill else ""))
        c.execute("DROP TABLE %s" % legacy)
    return moved


def merge_leftover_safe(c, table, columns, defaults=None):
    """نفس merge_leftover لكن بمعاملة مستقلة وFKs مطفي — للاستخدام خارج rebuild_table
    (مثال: جدول مترحّل بالفعل وباقي عليه بقايا من محاولة قديمة)."""
    if not c.in_transaction: c.commit()
    c.execute("PRAGMA foreign_keys=OFF")
    try:
        if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
        moved = merge_leftover(c, table, columns, defaults)
        c.commit()
        flush_warnings(c)
        return moved
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    finally:
        c.execute("PRAGMA foreign_keys=ON")


def rebuild_table(c, table, ddl, columns, fk_safe=True, defaults=None, source=None):
    """يعيد بناء table بـddl الجديد وينسخ columns. يرجّع عدد الصفوف بعد البناء.
    source: تعبير SQL لكل عمود بدل اسمه (ترحيل بيحوّل قيم، زي status 'answered'→'closed')؛
    أي عمود مش في source بيتنسخ بالاسم. triggers الجدول نفسه بتتسقط وتترجع زي ما هي."""
    own_triggers = c.execute("SELECT name, sql FROM sqlite_master WHERE type='trigger' AND tbl_name=? AND sql IS NOT NULL",
                             (table,)).fetchall()
    cols = ", ".join(columns)
    sel = ", ".join(source.get(x, x) for x in columns) if source else cols
    with _guarded.privileged(c):  # المكان الوحيد المسموح فيه DDL: شوف core/guarded_sqlite.py
        return _rebuild_locked(c, table, ddl, columns, cols, sel, fk_safe, defaults, own_triggers)


def _rebuild_locked(c, table, ddl, columns, cols, sel, fk_safe, defaults, own_triggers):
    legacy = table + "_legacy"
    if fk_safe:
        if c.in_transaction: c.commit()  # PRAGMA foreign_keys ما يتغيّرش جوه معاملة
        c.execute("PRAGMA foreign_keys=OFF")
    if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
    c.execute("PRAGMA legacy_alter_table=ON")
    try:
        merge_leftover(c, table, columns, defaults)
        old_fks = c.execute("PRAGMA foreign_key_list(%s)" % table).fetchall()  # قبل الـRENAME: الجدول القديم
        before = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        # مخالفات الجدول نفسه (مش القاعدة كلها) — الجدول المؤقت لسه موجود فمخالفات القاعدة كلها بتتحسب مرتين
        fk_before = len(c.execute("PRAGMA foreign_key_check(%s)" % table).fetchall()) if fk_safe else 0
        for _n, _sql in own_triggers: c.execute('DROP TRIGGER IF EXISTS "%s"' % _n)  # الـDROP هيشيلهم، فبنرجعهم بعده
        if fk_before:  # صف يتيم قديم بيتحفظ زي ما هو؛ بنسجّله عشان يبان في سجل الأدمن بدل ما يفضل صامت
            _warn("%s: %d مرجع قديم مخالف لـFK محفوظ زي ما هو (صف يتيم قديم، مش عيب في النسخ)" % (table, fk_before),
                  code="REBUILD_ORPHAN")
        c.execute("ALTER TABLE %s RENAME TO %s" % (table, legacy))
        c.execute(ddl)
        c.execute("INSERT INTO %s(%s) SELECT %s FROM %s" % (table, cols, sel, legacy))
        after = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        if after != before:
            raise sqlite3.IntegrityError("%s rebuild lost rows: %d -> %d" % (table, before, after))
        if fk_safe:
            fk_after = len(c.execute("PRAGMA foreign_key_check(%s)" % table).fetchall())
            if fk_after > fk_before:  # مخالفة جديدة = عيب في النسخ؛ اليتيم القديم ما يمنعش الإقلاع
                if old_fks:
                    raise sqlite3.IntegrityError("%s rebuild added %d foreign-key violation(s)" % (table, fk_after - fk_before))
                # الجدول القديم ماكانش معلن فيه FKs خالص: المخالفات دي بيانات قديمة يتيمة، مش عيب نسخ
                _warn("%s: %d صف يتيم ظهر بعد إعلان FKs (الجدول القديم ماكانش معلن فيه FKs) — الصفوف اتحفظت"
                      % (table, fk_after - fk_before))
        c.execute("DROP TABLE %s" % legacy)
        for _n, _sql in own_triggers: c.execute(_sql)
        c.commit()
        flush_warnings(c)
        return after
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    finally:
        c.execute("PRAGMA legacy_alter_table=OFF")
        if fk_safe:
            c.execute("PRAGMA foreign_keys=ON")
