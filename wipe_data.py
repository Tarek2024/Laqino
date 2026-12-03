"""لاقينو — مسح كامل لبيانات قاعدة البيانات قبل إطلاق نسخة نظيفة (idempotent).
يمسح كل الصفوف من كل الجداول (الأقسام تفضل فاضية فعلًا: لا مستخدمين ولا طلبات ولا إعلانات
ولا صور)، ويعيد ضبط العدّادات، ثم يزرع إعدادات الإطلاق المطلوبة فقط:
  products_enabled=1 (قسم المنتجات ظاهر) و labs_enabled=1 (قسم المعامل ظاهر).
حساب المدير لا يُحفَظ في القاعدة هنا: يُعاد إنشاؤه تلقائيًا عند إقلاع السيرفر من
LAQINO_ADMIN_PHONE / LAQINO_ADMIN_PASSWORD إن كانا مضبوطين (server.init).
بعد المسح شغّل setup_initial.py لإضافة المنطقة والرسوم والعمولة الحقيقية.

تشغيل يدوي:   python3 wipe_data.py --yes
تشغيل عند الإقلاع: اضبط LAQINO_WIPE_ON_BOOT=1 لمرة نشر واحدة ثم أزله.
"""
import os, shutil, sys

DEPLOY_SETTINGS = (("products_enabled", "1"), ("labs_enabled", "1"))


def wipe(c, uploads=None, community_dir=None, log=print):
    tables = [r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").fetchall()]
    c.commit()  # PRAGMA foreign_keys لا يعمل داخل معاملة مفتوحة
    c.execute("PRAGMA foreign_keys=OFF")
    for t in tables:
        c.execute('DELETE FROM "%s"' % t.replace('"', '""'))
    try:
        c.execute("DELETE FROM sqlite_sequence")
    except Exception:
        pass
    for k, v in DEPLOY_SETTINGS:
        c.execute("INSERT INTO settings(key,value) VALUES(?,?)", (k, v))
    c.commit()
    c.execute("PRAGMA foreign_keys=ON")
    log("wiped %d tables; seeded: %s" % (len(tables), ", ".join("%s=%s" % kv for kv in DEPLOY_SETTINGS)))
    for path, label in ((uploads, "uploads"), (community_dir, "community_private")):
        if path and os.path.isdir(path):
            for name in os.listdir(path):
                p = os.path.join(path, name)
                try:
                    shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)
                except OSError as e:
                    log("warn: %s: %s" % (p, e))
            log("cleared %s dir: %s" % (label, path))


def activate_roots(c):
    """بعد إعادة الزرع: الأقسام الجذرية (سوق/دليفري/طبي) تظهر فاضية بدل ما تكون مخفية (نفس ما يفعله setup_initial)؛ الخدمات تبقى مخفية."""
    c.execute("UPDATE categories SET is_active=1 WHERE parent_id IS NULL AND section IN ('souq','delivery','medical')"); c.commit()


def main():
    if "--yes" not in sys.argv and os.environ.get("LAQINO_WIPE_CONFIRM") != "1":
        sys.exit("أعد التشغيل مع --yes للتأكيد. هذا يمسح كل البيانات نهائيًا.")
    import server
    server.init(os.environ.get("LAQINO_ADMIN_PHONE"), os.environ.get("LAQINO_ADMIN_PASSWORD"))
    c = server.db()
    wipe(c, uploads=os.environ.get("LAQINO_UPLOADS", "uploads"),
         community_dir=os.environ.get("LAQINO_COMMUNITY_PRIVATE_DIR", os.environ.get("COMMUNITY_PRIVATE_DIR")))
    c.close()
    # أعد إنشاء حساب المدير من متغيرات البيئة بعد المسح (نفس منطق الإقلاع)
    if os.environ.get("LAQINO_ADMIN_PHONE") and os.environ.get("LAQINO_ADMIN_PASSWORD"):
        server.init(os.environ.get("LAQINO_ADMIN_PHONE"), os.environ.get("LAQINO_ADMIN_PASSWORD"))
        print("admin account re-created from env")
    c = server.db(); activate_roots(c); c.close()
    print("done. next: python3 setup_initial.py --region <id> --fee <f> --commission-type <t> --commission-value <v>")


if __name__ == "__main__":
    main()
