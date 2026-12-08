"""إعادة بناء جدول في SQLite بأمان — عيب 8 ديسمبر 2026 (no such table: main.rx_offers_old).

SQLite مابيسمحش بتعديل CHECK أو ترتيب الأعمدة، فإعادة البناء = RENAME للقديم ثم CREATE ثم
INSERT ... SELECT ثم DROP. الخطر اللي ضرب البرودكشن: من SQLite 3.25 الـRENAME بيعيد كتابة
أجسام الـtriggers/views اللي بتشاور على الجدول، فبعد DROP بيفضلوا بيشاوروا على الاسم المؤقت
(no such table: main.<table>_old) وأي INSERT على الجدول الأصلي يقع.

كل الخطوات في مكان واحد:
  • PRAGMA legacy_alter_table=ON حوالين إعادة البناء: الـRENAME يغيّر الاسم بس، ومابيلمسش
    أجسام الـtriggers/views (وبيرجع OFF في finally).
  • معاملة واحدة (BEGIN IMMEDIATE) + rollback صريح عند أي فشل.
  • تنظيف البقايا: <table>_old (الاسم اللي سابه العيب الأصلي) و<table>_legacy — الصفوف
    الناقصة بتتنقل الأول وبعدين الجدول المؤقت بيتمسح، بلا حذف صف موجود.
  • حارس: لو على الجدول نفسه triggers، الدالة بترفض (الـDROP بيشيلهم في صمت) — استخدم
    إسقاط الـtriggers قبل وإعادة إنشائها بعد، زي medicine_inquiries في server.py.
  • فحص عدد الصفوف قبل = بعد.
  • fk_safe=True: PRAGMA foreign_keys=OFF حوالين النسخ + مقارنة عدد مخالفات foreign_key_check
    قبل وبعد — صف يتيم قديم ما يمنعش الإقلاع، ومخالفة جديدة (عيب في النسخ) تتراجع.
لا تستخدمها لجدول ليه أعمدة مولّدة أو FKs داخلية بتشاور على نفسها.
"""
import sqlite3
import sys

LEFTOVER_SUFFIXES = ("_old", "_legacy")


def _has_table(c, name):
    return bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)).fetchone())


def merge_leftover(c, table, columns):
    """ينقل صفوف البقايا (<table>_old و/أو <table>_legacy) اللي مش موجودة في <table> ثم يمسحهم.
    بلا فقدان صف: INSERT OR IGNORE بمفاتيح الجدول. لو البقايا بشكل أعمدة مختلف (نسخة أقدم) بتتخطى
    مع تحذير على stderr بدل ما توقف الإقلاع."""
    moved = 0
    for suffix in LEFTOVER_SUFFIXES:
        legacy = table + suffix
        if not _has_table(c, legacy): continue
        have = {r[1] for r in c.execute('PRAGMA table_info("%s")' % legacy)}
        if not set(columns) <= have:
            sys.stderr.write("rebuild: leftover %s has a different shape (%s) — left in place\n"
                             % (legacy, ",".join(sorted(set(columns) - have))))
            continue
        cols = ", ".join(columns)
        moved += c.execute("INSERT OR IGNORE INTO %s(%s) SELECT %s FROM %s" % (table, cols, cols, legacy)).rowcount
        c.execute("DROP TABLE %s" % legacy)
    return moved


def rebuild_table(c, table, ddl, columns, fk_safe=False):
    """يعيد بناء table بـddl الجديد وينسخ columns بالاسم. يرجّع عدد الصفوف بعد البناء."""
    own_triggers = [r[0] for r in c.execute(
        "SELECT name FROM sqlite_master WHERE type='trigger' AND tbl_name=?", (table,))]
    if own_triggers:
        raise RuntimeError("rebuild_table(%s): الجدول عليه triggers (%s) — الـDROP هيشيلهم. "
                           "أسقطهم قبل إعادة البناء وأعد إنشاءهم بعده." % (table, ", ".join(own_triggers)))
    cols = ", ".join(columns)
    legacy = table + "_legacy"
    if fk_safe:
        if c.in_transaction: c.commit()  # PRAGMA foreign_keys ما يتغيّرش جوه معاملة
        c.execute("PRAGMA foreign_keys=OFF")
    if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
    c.execute("PRAGMA legacy_alter_table=ON")
    try:
        merge_leftover(c, table, columns)
        before = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        fk_before = len(c.execute("PRAGMA foreign_key_check").fetchall()) if fk_safe else 0
        c.execute("ALTER TABLE %s RENAME TO %s" % (table, legacy))
        c.execute(ddl)
        c.execute("INSERT INTO %s(%s) SELECT %s FROM %s" % (table, cols, cols, legacy))
        after = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        if after != before:
            raise sqlite3.IntegrityError("%s rebuild lost rows: %d -> %d" % (table, before, after))
        if fk_safe:
            fk_after = len(c.execute("PRAGMA foreign_key_check").fetchall())
            if fk_after > fk_before:  # مخالفة جديدة = عيب في النسخ؛ اليتيم القديم ما يمنعش الإقلاع
                raise sqlite3.IntegrityError("%s rebuild added %d foreign-key violation(s)" % (table, fk_after - fk_before))
        c.execute("DROP TABLE %s" % legacy)
        c.commit()
        return after
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    finally:
        c.execute("PRAGMA legacy_alter_table=OFF")
        if fk_safe:
            c.execute("PRAGMA foreign_keys=ON")
