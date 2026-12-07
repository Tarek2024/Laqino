import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""حارس صياغة الجافاسكريبت: أي ملف في static/js لازم يعدي node --check.
السبب: خطأ backtick واحد في static/js/admin.js (7037531) كان بيمنع سكربت لوحة الإدارة كله من التحميل
ومااتمسكش من 359 تست فلاتر لأنهم مش بيحمّلوا الملف ده."""
import glob, os, shutil, subprocess, sys

files = sorted(glob.glob(os.path.join("static", "js", "**", "*.js"), recursive=True))
assert files, "مفيش ملفات static/js — المسار غلط"

node = shutil.which("node")
if not node:
    print("SKIP: node مش متاح على الجهاز ده — مش بنقدر نفحص صياغة الـJS")
    raise SystemExit(0)

bad = []
for f in files:
    r = subprocess.run([node, "--check", f], capture_output=True, text=True)
    if r.returncode != 0:
        err = (r.stderr or "").strip().splitlines()
        bad.append((f, err[:4]))
        print("FAIL صياغة: %s" % f)
        for line in err[:4]:
            print("    " + line)
    else:
        print("PASS صياغة: %s" % f)

print("اتفحص %d ملف JS بـ node --check" % len(files))
if bad:
    print("FAILS: %d" % len(bad))
    raise SystemExit(1)
print("ALL STATIC JS PARSES")
