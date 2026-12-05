import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""عميل dart (design-previews/laqino_api): _call بيضيف البادئة /api بنفسه، فأي مسار جواه
بيبدأ بـ/api/ بينتج /api/api/... ويفشل بـ404. الاختبار ثابت (مفيش dart في بيئة الاختبار)."""
import os, sys, re
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
F = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
DART = os.path.join(ROOT, "design-previews")
files = []
for base, _d, names in os.walk(DART):
    for n in names:
        if n.endswith(".dart"): files.append(os.path.join(base, n))
ok("لقينا ملفات dart نفحصها (%d)" % len(files), len(files) > 0)
bad = []
for f in files:
    src = open(f, encoding="utf-8").read()
    for m in re.finditer(r"_call\(\s*'[A-Z]+'\s*,\s*'(/api/[^']*)'", src):
        bad.append((os.path.relpath(f, ROOT), m.group(1)))
ok("مفيش _call بمسار بيبدأ بـ/api (كان بيطلع /api/api) %s" % bad, not bad)
client = open(os.path.join(DART, "laqino_api", "lib", "laqino_api.dart"), encoding="utf-8").read()
ok("_call لسه بيضيف البادئة /api", "Uri.parse('$base/api$path')" in client)
ok("providerIdentityInfo بيستخدم /provider/identity", "_call('GET', '/provider/identity')" in client)
ok("providerIdentity بيستخدم /provider/identity", "_call('POST', '/provider/identity', body)" in client)
ok("مسار صورة الهوية لسه كامل (بيتبني من غير _call)", "'$base/api/provider/identity/images/$fileId'" in client)
print(("FAILED: %s" % F) if F else "ALL PASSED")
sys.exit(1 if F else 0)
