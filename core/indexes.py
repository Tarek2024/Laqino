"""فهارس ناقصة على أعمدة بتتسأل كتير — إضافة فقط، بلا أي تغيير في البيانات.

سبب الوجود: قايمة نقاط التعليق (١٠ ديسمبر ٢٠٢٦). استعلامات المسار الساخن كانت بتسأل أعمدة
مش مفهرسة، فكل نداء بيمسح الجدول كله، والزمن بيزيد خطيًا مع البيانات لحد ما الشاشة تفضل معلقة.

الاستخدام: من `server.init` بس (اتصال الإقلاع) — إنشاء فهرس محتاج قفل كتابة، وممنوع على مسار الطلب.
التكلفة: أول تشغيل بس (CREATE INDEX IF NOT EXISTS بيعمل لا شيء بعد كده). على قاعدة كبيرة
الفهرسة الأولى بتاخد وقت وقفل كتابة مرة واحدة، وده مقصود ومكتوب في تقرير الفرع.
"""
import sqlite3
import sys

INDEXES = (
    # السلة: كل عملية سلة/طلب بتسأل cart_id و customer_id
    ("ix_cart_items_cart", "cart_items(cart_id)"),
    ("ix_carts_customer", "carts(customer_id)"),
    # الملفات: حذف الحساب/تنظيف الملفات بيسأل owner_id
    ("ix_files_owner", "files(owner_id)"),
    # الإشعارات: فحص «إشعار من نفس النوع لنفس المرجع» في مسار الوصفات
    ("ix_notif_kind_ref", "notifications(kind, ref_type, ref_id)"),
    # المستخدمون: قوايم الأدمن/الموظفين واختيار مستقبلي الإشعارات بيسألوا role
    ("ix_users_role", "users(role)"),
    # لوحات وتصدير الدليفري بتفلتر origin_type وترتّب بالمعرّف
    ("ix_delivery_origin", "delivery_orders(origin_type, id DESC)"),
)


def ensure(c):
    """ينشئ الفهارس الناقصة (idempotent) ويرجّع أسماء اللي اتعملت.

    لو جدول أو عمود مش موجود في نسخة قديمة من القاعدة، بيتخطى بتسجيل تحذير بدل ما يوقف الإقلاع.
    """
    made = []
    for name, target in INDEXES:
        try:
            c.execute("CREATE INDEX IF NOT EXISTS %s ON %s" % (name, target))
            made.append(name)
        except sqlite3.Error as e:
            print("index %s skipped (%s): %r" % (name, target, e), file=sys.stderr)
    c.commit()
    return made
