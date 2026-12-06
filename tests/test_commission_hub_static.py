import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""شاشة العمولة الموحّدة (6 ديسمبر): الإعدادات الأربعة في جدول واحد، بإضافة فقط.
القواعد اللي الاختبار ده بيحرسها:
1) الشاشة محمّلة في لوحة الإدارة بعد admin.js (عشان تستعمل api/esc/okm/fail).
2) الشاشة ما بتكلّمش أي endpoint غير التلاتة الموجودة أصلًا: /admin/settings و/admin/shop-delivery
   و/admin/provider-delivery. أي endpoint جديد = مخالفة لقرار «صفر تغيير في السلوك».
3) كل الإعدادات الأربعة موجودة فيها بالنص (العامة، المطاعم، المحل يطلب مندوب، الصيدلية تطلب مندوب).
4) صفر إلغاء: الكروت القديمة الأربعة لسه موجودة في admin.js وpdelivery-admin.js بنفس النصوص."""
import os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLOWED = {"/admin/settings", "/admin/shop-delivery", "/admin/provider-delivery"}

html = open(os.path.join(ROOT, "static", "admin.html"), encoding="utf-8").read()
hub = open(os.path.join(ROOT, "static", "commission-hub.js"), encoding="utf-8").read()
admin = open(os.path.join(ROOT, "static", "js", "admin.js"), encoding="utf-8").read()
pdel = open(os.path.join(ROOT, "static", "pdelivery-admin.js"), encoding="utf-8").read()

# 1) التحميل والترتيب
assert '<script src="/commission-hub.js"></script>' in html, "شاشة العمولة مش محمّلة في admin.html"
assert html.index('/js/admin.js') < html.index('/commission-hub.js'), "الشاشة لازم تتحمّل بعد admin.js"

# 2) مفيش endpoint جديد ولا كتابة على أي حاجة تانية
used = set(re.findall(r"api\('([^']+)'", hub))
assert used, "الشاشة مش بتكلّم أي endpoint — يبقى مش هتقرأ ولا تحفظ"
extra = sorted(used - ALLOWED)
assert not extra, "الشاشة بتكلّم endpoints بره التلاتة الموجودة: %s" % extra
assert used == ALLOWED, ("الشاشة لازم تقرا وتكتب على التلاتة كلهم", sorted(used))

# 3) الأربعة إعدادات موجودة
for needle in ("commission_type", "commission_value", "restaurant_commission_type",
               "restaurant_commission_value", "المحل يطلب مندوب", "الصيدلية تطلب مندوب",
               "فارغ = 0"):
    assert needle in hub, "ناقص في الشاشة: %s" % needle
# بتتحقن جوه تبويب «العمولة والرسوم» بعد كارت العمولة العامة (اللي فيه #ct)
assert "getElementById('ct')" in hub, "الشاشة مش متثبتة على كارت العمولة العامة"

# 4) صفر إلغاء: الكروت القديمة زي ما هي
for needle in ("عمولة السلة والمسارات العامة (اطلب دليفري · منتجات الصيدلية · توصيل الروشتة)", "عمولة المندوب على طلبات العملاء من المطاعم (فارغ = 0)",
               "عمولة طلب «المحل يطلب مندوب» على المندوب (ج، 0 = مجانية)"):
    assert needle in admin, "كارت قديم اتشال من admin.js: %s" % needle
assert "عمولة الطلب على المندوب (ج، 0 = مجانية)" in pdel, "كارت عمولة طلب المندوب من الصيدلية اتشال"

print("OK commission_hub: 4 إعدادات في شاشة واحدة، endpoints = %s، والكروت القديمة زي ما هي" % sorted(used))
