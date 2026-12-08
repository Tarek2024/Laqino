"""قايمة الألقاب/الأنواع مكررة في مكانين: Q_TITLES في core/helpers.py و _qTitles في
lib/screens/search_live.dart. التست ده بيمنع الانحراف بينهم: بيقرا الاتنين ويقارنهم.

لو ضفت لقب جديد في واحد بس، التست بيفشل ويقولك الناقص فين.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

from core.helpers import Q_TITLES  # noqa: E402

DART = os.path.join(ROOT, "design-previews", "concept-a", "lib", "screens", "search_live.dart")
fails = []


def chk(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  << %r" % (extra,)))
    if not cond:
        fails.append(name)


src = open(DART, encoding="utf-8").read()
m = re.search(r"_qTitles\s*=\s*\{(.*?)\}", src, re.S)
chk("_qTitles موجودة في search_live.dart", bool(m), DART)
dart = set(re.findall(r"'([^']*)'", m.group(1))) if m else set()
py = set(Q_TITLES)

chk("نفس الألقاب في الاتنين", dart == py,
    "ناقص في Dart: %r — ناقص في Python: %r" % (sorted(py - dart), sorted(dart - py)))
chk("مفيش تكرار/فراغات في Dart", all(t == t.strip() and t for t in dart), sorted(dart))
chk("عدد الألقاب زي بعض", len(dart) == len(py), (len(dart), len(py)))

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
