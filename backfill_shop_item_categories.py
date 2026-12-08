"""يربط أصناف المحلات اللي category_id بتاعها NULL بالقسم الوحيد للمحل.

عيب إنتاج 8 ديسمبر 2026: محل «الإيمان للمخبوزات الفلاحي» (id=7) عنده قسم واحد
«قسم الفطير» (id=29) وخمسة أصناف كلهم category_id = NULL، فتاب القسم بيرجع
«مفيش أصناف». السكربت ده بيصلّح الداتا الموجودة، والإصلاح البرمجي في
shops.py بيمنع تكرارها في الأصناف الجديدة.

الاستخدام (افتراضيًا dry-run — مفيش كتابة):
    python3 backfill_shop_item_categories.py            # عرض بس
    python3 backfill_shop_item_categories.py --apply    # كتابة فعلية
قاعدة البيانات: نفس متغير البيئة LAQINO_DB اللي السيرفر بيستخدمه.
"""
import os, sqlite3, sys

db = os.environ.get("LAQINO_DB") or "laqino.db"
apply_ = "--apply" in sys.argv
if not os.path.exists(db):
    sys.exit("مفيش قاعدة بيانات على المسار: " + db)
c = sqlite3.connect(db)
c.row_factory = sqlite3.Row
rows = c.execute("""
  SELECT i.id AS item_id, i.name_ar, s.id AS shop_id, s.name_ar AS shop_name,
         (SELECT COUNT(*) FROM shop_categories sc WHERE sc.shop_id = s.id AND sc.is_active = 1) AS n_cats,
         (SELECT sc.id FROM shop_categories sc WHERE sc.shop_id = s.id AND sc.is_active = 1 ORDER BY sc.sort, sc.id LIMIT 1) AS only_cat
  FROM shop_items i JOIN shops s ON s.id = i.shop_id
  WHERE i.status = 'active' AND i.category_id IS NULL
  ORDER BY s.id, i.id
""").fetchall()
todo = [r for r in rows if r["n_cats"] == 1]
skip = [r for r in rows if r["n_cats"] != 1]
print("أصناف من غير قسم: %d — هتتصلّح: %d — هتتساب (محل بأكتر من قسم أو صفر): %d" % (len(rows), len(todo), len(skip)))
for r in todo:
    print("  محل %s (%s) → صنف %s (%s) → قسم %s" % (r["shop_id"], r["shop_name"], r["item_id"], r["name_ar"], r["only_cat"]))
for r in skip:
    print("  سايب: محل %s (%s) صنف %s — عدد أقسامه %d" % (r["shop_id"], r["shop_name"], r["item_id"], r["n_cats"]))
if not apply_:
    print("dry-run: مفيش كتابة. زوّد --apply للتنفيذ.")
    sys.exit(0)
import time
now = int(time.time())
c.executemany("UPDATE shop_items SET category_id = ?, updated_at = ? WHERE id = ?",
              [(r["only_cat"], now, r["item_id"]) for r in todo])
c.commit()
print("اتحدّث %d صنف." % len(todo))
