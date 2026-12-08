"""بادج السلة: مصدر واحد (CartModel.totalCount) في الشريط السفلي وهيدر الرئيسية
والشريط العايم — ومنع رجوع العيب القديم (الأيقونة كانت بتعدّ سطور المحلات بس
والروشتة ما بتحسبش).

كمان: أي إضافة/إزالة للروشتة من شاشة الرد لازم تنادي syncRxCartMirror()، وإلا البادج
يفضل صفر لحد ما السلة تتفتح.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, "design-previews", "concept-a", "lib")
fails = []


def chk(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  << %r" % (extra,)))
    if not cond:
        fails.append(name)


def read(rel):
    return open(os.path.join(APP, rel), encoding="utf-8").read()


cart = read("cart.dart")
chk("CartModel.totalCount موجود", "int get totalCount => count + rxCount;" in cart)

nav = read("app_nav_bar.dart")
chk("الشريط السفلي بيستخدم totalCount", "badge: cart.totalCount" in nav, nav.count("badge:"))
chk("الشريط السفلي ما بيرجعش لـ cart.count", "badge: cart.count" not in nav)

home = read("screens/home.dart")
chk("هيدر الرئيسية بيستخدم totalCount", "badge: cart.totalCount" in home)
chk("هيدر الرئيسية ما بيرجعش لـ cart.count", "badge: cart.count" not in home)

bar = read("cart_bar.dart")
chk("الشريط العايم بيستخدم totalCount", "cart.totalCount" in bar)
chk("الشريط العايم ما بيحسبش لوحده", "cart.count + cart.rxCount" not in bar)

# كل نداء إضافة/إزالة روشتة من شاشة الرد لازم يتلوه تحديث المرآة (syncRxCartMirror
# مباشرة، أو _checkCart اللي بيزامنها جواه).
rx = read("screens/rx_customer.dart").split("\n")
bad = []
for i, line in enumerate(rx):
    if "live.client.cartRxReply(" in line or "live.client.cartRxReplyRemove(" in line:
        window = "\n".join(rx[i:i + 25])
        if "syncRxCartMirror()" not in window and "setRxReplies" not in window and "_checkCart();" not in window:
            bad.append((i + 1, line.strip()[:80]))
chk("كل إضافة/إزالة في شاشة الرد بتحدّث مرآة السلة", not bad, bad)

flow = read("rx_cart_flow.dart")
chk("مسار «اطلب توصيل» بيحدّث المرآة قبل فتح السلة",
    re.search(r"await syncRxCartMirror\(\);\s*\n\s*if \(!context\.mounted\)", flow) is not None)

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
