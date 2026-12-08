"""إعادة بناء جدول في SQLite بأمان — عيب 8 ديسمبر 2026 (no such table: main.rx_offers_old).

SQLite مابيسمحش بتعديل CHECK أو ترتيب الأعمدة، فإعادة البناء = RENAME للقديم ثم CREATE ثم
INSERT ... SELECT ثم DROP. الخطر اللي ضرب البرودكشن: من SQLite 3.25 الـRENAME بيعيد كتابة
أجسام الـtriggers/views اللي بتشاور على الجدول، فبعد DROP بيفضلوا بيشاوروا على الاسم المؤقت
(no such table: main.<table>_old) وأي INSERT على الجدول الأصلي يقع.

الدالة دي بتعزل الخطر في مكان واحد:
  • PRAGMA legacy_alter_table=ON حوالين إعادة البناء: الـRENAME يغيّر الاسم بس، ومابيلمسش
    أجسام الـtriggers/views (وبيرجع OFF في finally).
  • كل الخطوات في معاملة واحدة (BEGIN IMMEDIATE) + rollback صريح عند أي فشل.
  • بتنضّف بقايا <table>_legacy من محاولة قديمة: بتنقل صفوفها الناقصة الأول (بلا حذف صف
    موجود) وبعدين تمسح الجدول المؤقت.
  • بتتأكد إن عدد الصفوف قبل = بعد، وإلا ترمي وتتراجع.
لا تستخدمها لجدول ليه أعمدة مولّدة أو FKs داخلية بتشاور على نفسها.
"""
import sqlite3


def merge_leftover(c, table, columns):
    """لو <table>_legacy لسه موجود من محاولة سابقة: انقل صفوفه اللي مش موجودة ثم امسحه. بلا فقدان صفوف."""
    legacy = table + "_legacy"
    if not c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (legacy,)).fetchone():
        return 0
    cols = ", ".join(columns)
    moved = c.execute("INSERT OR IGNORE INTO %s(%s) SELECT %s FROM %s" % (table, cols, cols, legacy)).rowcount
    c.execute("DROP TABLE %s" % legacy)
    return moved


def rebuild_table(c, table, ddl, columns):
    """يعيد بناء table بـddl الجديد وينسخ columns بالاسم. يرجّع عدد الصفوف بعد البناء."""
    cols = ", ".join(columns)
    legacy = table + "_legacy"
    if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
    c.execute("PRAGMA legacy_alter_table=ON")
    try:
        merge_leftover(c, table, columns)
        before = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        c.execute("ALTER TABLE %s RENAME TO %s" % (table, legacy))
        c.execute(ddl)
        c.execute("INSERT INTO %s(%s) SELECT %s FROM %s" % (table, cols, cols, legacy))
        after = c.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0]
        if after != before:
            raise sqlite3.IntegrityError("%s rebuild lost rows: %d -> %d" % (table, before, after))
        c.execute("DROP TABLE %s" % legacy)
        c.commit()
        return after
    except BaseException:
        if c.in_transaction: c.rollback()
        raise
    finally:
        c.execute("PRAGMA legacy_alter_table=OFF")
