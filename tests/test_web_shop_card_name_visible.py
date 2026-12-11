import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""اسم المحل في قايمة «محلات في منطقتك» كان بيتورّث لونه من `button{color:#fff}` في app.css،
والكارت نفسه زر وخلفيته بيضا — فالاسم كان بيتكتب أبيض على أبيض ومش باين للعميل (11 ديسمبر 2026).
الحارس ده بيثبت إن قاعدة .sb b فيها لون صريح مش أبيض، وإن الماركب لسه بيرسم الاسم.
ده عيب منفصل عن قايمة الـ١٥، موجود على main من قبل الفرع، واتصلح بقرار المالك."""
import re, pathlib

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
html = pathlib.Path("static/shops.html").read_text(encoding="utf-8")

m = re.search(r"\.sb b\{([^}]*)\}", html)
ok("قاعدة .sb b موجودة في shops.html", bool(m))
decl = m.group(1) if m else ""
cm = re.search(r"color:\s*([^;}\s]+)", decl)
ok("قاعدة .sb b بتحدد لون صريح (مش وارث من button{color:#fff})", bool(cm))
col = (cm.group(1) if cm else "").lower()
ok("اللون مش أبيض ولا #fff (%s)" % col, col not in ("#fff", "#ffffff", "white") and col != "")

css = pathlib.Path("static/app.css").read_text(encoding="utf-8")
ok("سبب العيب لسه موجود (button{color:#fff} في app.css) — يعني الحارس بيقيس الحاجة الصح",
   bool(re.search(r"button\{[^}]*color:#fff", css)))

js = pathlib.Path("static/js/shops.js").read_text(encoding="utf-8")
ok("ماركب الكارت لسه بيرسم اسم المحل من name_ar", "<b>${esc(s.name_ar)}</b>" in js)
print("كل فحوص اسم المحل في قايمة المحلات نجحت")
