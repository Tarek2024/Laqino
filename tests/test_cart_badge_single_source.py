"""بادج السلة: مصدر واحد (CartModel.totalCount) + مرآة محطات الروشتات متزامنة من
كل مسار إضافة/إزالة (مش مسار واحد).

الفحص بيلف على كل lib/ ويلاقي كل نداء cartRxReply / cartRxReplyRemove، ويتأكد إن
بعده تحديث للمرآة (syncRxCartMirror أو setRxReplies أو _checkCart أو
_loadServerCart). أي مسار جديد من غير تحديث = فشل.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, "design-previews", "concept-a", "lib")
fails = []
MUT = ("live.client.cartRxReply(", "live.client.cartRxReplyRemove(")
OK_TOKENS = ("syncRxCartMirror()", "setRxReplies", "_checkCart();", "_loadServerCart();")


def chk(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  << %r" % (extra,)))
    if not cond:
        fails.append(name)


def read(rel):
    return open(os.path.join(APP, rel), encoding="utf-8").read()


cart = read("cart.dart")
chk("CartModel.totalCount موجود", "int get totalCount => count + rxCount;" in cart)

nav = read("app_nav_bar.dart")
chk("الشريط السفلي بيستخدم totalCount", "badge: cart.totalCount" in nav)
chk("الشريط السفلي ما بيرجعش لـ cart.count", "badge: cart.count" not in nav)

home = read("screens/home.dart")
chk("هيدر الرئيسية بيستخدم totalCount", "badge: cart.totalCount" in home)
chk("هيدر الرئيسية ما بيرجعش لـ cart.count", "badge: cart.count" not in home)
chk("المرآة بتتحمّل عند فتح الرئيسية", "_loadRxCartMirror();" in home)

bar = read("cart_bar.dart")
chk("الشريط العايم بيستخدم totalCount", "cart.totalCount" in bar)
chk("الشريط العايم ما بيحسبش لوحده", "cart.count + cart.rxCount" not in bar)

# جرد كل مسارات الإضافة/الإزالة في كل lib/
sites, bad = [], []
for dirpath, _dirs, files in os.walk(APP):
    for fn in files:
        if not fn.endswith(".dart"):
            continue
        full = os.path.join(dirpath, fn)
        rel = os.path.relpath(full, APP)
        lines = open(full, encoding="utf-8").read().split("\n")
        for i, line in enumerate(lines):
            if any(m in line for m in MUT):
                sites.append("%s:%d" % (rel, i + 1))
                window = "\n".join(lines[i:i + 25])
                if not any(t in window for t in OK_TOKENS):
                    bad.append("%s:%d" % (rel, i + 1))

print("مسارات الإضافة/الإزالة (%d): %s" % (len(sites), ", ".join(sites)))
chk("كل مسار إضافة/إزالة بيتلوه تحديث للمرآة", not bad, bad)
chk("عدد المسارات زي المتوقع (6) — مسار جديد لازم يتراجع", len(sites) == 6, sites)

flow = read("rx_cart_flow.dart")
chk("مسار «اطلب توصيل/المتاح» بيزامن المرآة",
    re.search(r"await syncRxCartMirror\(\);\s*\n\s*if \(!context\.mounted\)", flow) is not None)

live = read("screens/live_screens.dart")
chk("إتمام الطلب بيصفّر مرآة الروشتات", "setRxReplies(const [])" in live)

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
