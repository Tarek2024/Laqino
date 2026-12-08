"""إصلاحات 8 ديسمبر 2026 من الدورة الفعلية (حراسات مصدرية سريعة):
1) سويتش «التوصيل لمحلك» في الوضع الحي بقى بادج «مفتوح/مقفول» مش سويتش معطّل.
2) «ردك الحالي» بيعرض السعر بنفس تقريب الشاشة (_money) مش قيمة السيرفر الخام.
3) كارت «مش لاقي دواك؟» ما يظهرش على استعلام قسم تاني (مطعم/محل/سوق).
"""
import os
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


dash = read("screens/pharmacy_dashboard.dart")
chk("سويتش التوصيل مبقاش معطّل في الوضع الحي", "onChanged: _liveMode" not in dash)
chk("الوضع الحي بيعرض بادج حالة", "ph_delivery_state_badge" in dash)
chk("السويتش لسه شغال في وضع الديمو", "Switch(" in dash)

rx = read("screens/rx_pharmacy.dart")
chk("«ردك الحالي» ما بيطبعش سعر السيرفر خام", "rx['my_price']}" not in rx)
chk("«ردك الحالي» بيستخدم _money", rx.count("_money(rx['my_price'] as num)") == 2,
    rx.count("_money(rx['my_price'] as num)"))

search = read("screens/search_live.dart")
chk("كارت الاستفسار بيستثني أقسام تانية", "_otherKindQuery(_lastQ)" in search)
chk("قايمة الأقسام التانية فيها مطعم/محل/سوق",
    all(w in search for w in ("'مطعم'", "'محل'", "'سوق'")))

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
