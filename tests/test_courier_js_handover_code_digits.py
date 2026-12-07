import os as _o, sys as _s, re, subprocess
_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""قرار المالك (7 ديسمبر 2026): كود التسليم في لوحة المندوب لازم يقبل الأرقام
العربية-الهندية (٦٩٩٥٢٢) والإنجليزية (699522)، والاتنين يوصلوا للسيرفر ASCII.
الفحص ده بيتأكد من نسخة الويب (static/js/courier.js): الدالة موجودة، والمساريـن
(تسليم التوصيل + تسليم طلب السلة) بيستخدموها، والتحويل نفسه صح في node."""

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

js = open(_o.path.join(_R, "static", "js", "courier.js"), encoding="utf-8").read()

ok("normCode موجودة في courier.js", "const normCode=" in js)
ok("تسليم التوصيل بيوحّد الكود", "const c=normCode(document.getElementById('hc'+id).value)" in js)
ok("تسليم طلب السلة بيوحّد الكود", "code:normCode(X('chc'+id).value)" in js)
ok("مفيش إرسال خام للكود", ".value.trim()" not in js.split("async function hov")[1].split("\n")[0])

m = re.search(r"(const normCode=[^\n]+)", js)
ok("استخراج دالة التحويل", bool(m))
prog = (m.group(1) + "\n"
        "console.log(JSON.stringify(['٦٩٩٥٢٢','699522','۶۹۹۵۲۲','٦٩٩-٥٢٢','abc٦٩'].map(normCode)));")
out = subprocess.run(["node", "-e", prog], capture_output=True, text=True, timeout=30)
ok("node شغّل التحويل", out.returncode == 0)
import json
vals = json.loads(out.stdout.strip() or "[]")
ok("عربي-هندي → ASCII", vals[:1] == ["699522"])
ok("إنجليزي زي ما هو", vals[1:2] == ["699522"])
ok("فارسي → ASCII", vals[2:3] == ["699522"])
ok("بيشيل الفواصل", vals[3:4] == ["699522"])
ok("بيشيل الحروف", vals[4:5] == ["69"])
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
