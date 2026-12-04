"""تغطية الأسماء الإنجليزية: كام صف في كل جدول ليه name_en/title_en وكام لسه ناقص.

قراءة فقط، مبيغيّرش أي حاجة. الاستخدام:
    python3 tools/en_name_coverage.py [مسار قاعدة البيانات]
(أو متغير البيئة LAQINO_DB). مفيد قبل ما تقرر تفتح وضع الإنجليزي للعملاء:
أي صف ناقص بيظهر بالعربي زي ما هو، فالناقص معناه واجهة إنجليزية فيها أسماء عربية.
"""
import os, sqlite3, sys

TABLES = (  # (الجدول, العمود الإنجليزي, اسم العمود العربي, وصف)
    ("providers", "name_en", "name_ar", "صيدليات"),
    ("shops", "name_en", "name_ar", "محلات"),
    ("shop_items", "name_en", "name_ar", "أصناف المحلات"),
    ("shop_categories", "name_en", "name_ar", "أقسام المحلات"),
    ("shop_types", "name_en", "name_ar", "أنواع المحلات"),
    ("categories", "name_en", "name_ar", "تصنيفات"),
    ("product_offers", "title_en", "title", "عروض منتجات الصيدليات"),
    ("listings", "title_en", "title", "إعلانات السوق"),
)


def main():
    path = (sys.argv[1] if len(sys.argv) > 1 else os.environ.get("LAQINO_DB", "laqino.db"))
    if not os.path.exists(path):
        print("مفيش قاعدة بيانات على المسار: %s" % path)
        return 2
    c = sqlite3.connect(path, timeout=10)
    print("قاعدة البيانات: %s\n" % path)
    print("%-18s %-28s %7s %7s %7s" % ("الجدول", "الوصف", "الكل", "بإنجليزي", "ناقص"))
    total_all = total_have = 0
    for table, col, ar, label in TABLES:
        cols = {r[1] for r in c.execute("PRAGMA table_info(%s)" % table)}
        if not cols:
            print("%-18s %-28s %7s %7s %7s" % (table, label + " (الجدول مش موجود)", "-", "-", "-"))
            continue
        if col not in cols:
            print("%-18s %-28s %7s %7s %7s" % (table, label + " (العمود لسه ما اتضافش)", "-", "-", "-"))
            continue
        where = ""
        if table in ("shop_items", "listings"):
            where = " WHERE status NOT IN ('deleted')" if table == "shop_items" else " WHERE status!='deleted'"
        if table == "shop_categories":
            where = " WHERE is_active=1"
        if table == "categories":
            where = " WHERE is_active=1"
        total = c.execute("SELECT COUNT(*) FROM %s%s" % (table, where)).fetchone()[0]
        have = c.execute("SELECT COUNT(*) FROM %s%s AND %s IS NOT NULL AND TRIM(%s)<>''" % (table, where, col, col) if where else
                         "SELECT COUNT(*) FROM %s WHERE %s IS NOT NULL AND TRIM(%s)<>''" % (table, col, col)).fetchone()[0]
        total_all += total
        total_have += have
        print("%-18s %-28s %7d %7d %7d" % (table, label, total, have, total - have))
    c.close()
    print("\nالإجمالي: %d صف، منهم %d بإنجليزي و%d ناقص." % (total_all, total_have, total_all - total_have))
    return 0


if __name__ == "__main__":
    sys.exit(main())
