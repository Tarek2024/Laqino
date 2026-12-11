import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# كادنس تحديث تاب «طلباتي» (11 ديسمبر 2026، مراجعة كريم): كان setInterval كل 8 ثواني بلا أي تست.
# القرار: يبقى 30 ثانية بثابت مسمّى، ويفضل محكوم بإن التاب ظاهر وبلا نافذة تعديل مفتوحة.
# التست ده بيقيس الكادنس الفعلي من الملف، وبيفشل لو رجع لرقم أصغر أو لو الثابت اتشال.
import re, pathlib

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

js = pathlib.Path("static/js/index.js").read_text(encoding="utf-8")

m = re.search(r"MINE_DELIVERY_POLL_MS\s*=\s*(\d+)", js)
ok("ثابت الكادنس معرّف", bool(m))
val = int(m.group(1)) if m else 0
ok("الكادنس 30 ثانية أو أكتر (كان 8) — القيمة الحالية %d مللي" % val, val >= 30000)

i = js.find("setInterval(()=>{if(tab===3")
ok("نداء تحديث «طلباتي» موجود", i > 0)
seg = js[i:i + 500] if i > 0 else ""
ok("setInterval بيستخدم الثابت مش رقم مدفون", "},window.MINE_DELIVERY_POLL_MS)" in seg)
ok("مفيش 8000 مدفونة في نداء التحديث ده", "},8000)" not in seg)
ok("التحديث بيتوقف لو التاب مش ظاهر (document.hidden)", "document.hidden" in seg)
ok("التحديث بيتوقف لو فيه نافذة تعديل مفتوحة", ".market-edit[open]" in seg)
ok("التحديث في تاب «طلباتي» بس (tab===3)", "tab===3" in seg)
print("كل فحوص كادنس تحديث «طلباتي» نجحت")
