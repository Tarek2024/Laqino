import os as _o, sys as _s, re, subprocess, json

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""أصناف المحلات من غير قسم ما تختفيش (قرار المالك 12 ديسمبر 2026).

المشكلة: أصناف كتير في البرودكشن category_id=NULL (المحل 7: 5 أصناف كلهم NULL وقسم
واحد 29)، فاختيار القسم كان بيرجّع صفر والمنيو بيبان فاضي.

الإصلاح في الواجهة بس: زرار «بدون قسم» (MENU_CAT=-1) يظهر لما يكون فيه أصناف من غير
قسم، وبيعرضهم. مفيش أي تغيير في الداتا ولا في استعلامات السيرفر.

الفحص:
1. دالة الفلتر menuRowMatch موجودة ومستخدمة في drawMenu.
2. سلوكها في node: الكل / قسم / بدون قسم / قسم تاني.
3. الزرار بيظهر بس لما فيه أصناف من غير قسم.
4. طلب السيرفر مابيبعتش category_id=-1 (بنفلتر محليًا).
"""

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

js = open(_o.path.join(_R, "static", "js", "shops.js"), encoding="utf-8").read()

ok("دالة الفلتر menuRowMatch موجودة", "function menuRowMatch(x){" in js)
ok("drawMenu بيستخدم menuRowMatch", "all.filter(x=>menuRowMatch(x)&&" in js)
ok("زرار «بدون قسم» موجود", 'data-category="-1"' in js and "بدون قسم</button>" in js)
ok("الزرار بيظهر بس لو فيه أصناف من غير قسم", "all.some(x=>!+x.category_id)" in js)
ok("مفيش category_id=-1 للسيرفر", "if(MENU_CAT>0)params.set('category_id'" in js)

m = re.search(r"function menuRowMatch\(x\)\{[^}]*\}", js)
ok("استخراج دالة الفلتر", bool(m))

prog = (
    "let MENU_CAT=0;\n"
    + m.group(0)
    + "\n"
    "const items=[{id:1,category_id:29},{id:2,category_id:null},{id:3},{id:4,category_id:0}];\n"
    "const pick=()=>items.filter(menuRowMatch).map(x=>x.id);\n"
    "const out={all:pick()};\n"
    "MENU_CAT=29;out.cat29=pick();\n"
    "MENU_CAT=-1;out.nocat=pick();\n"
    "MENU_CAT=99;out.other=pick();\n"
    "process.stdout.write(JSON.stringify(out));\n"
)
r = subprocess.run(["node", "-e", prog], capture_output=True, text=True, timeout=60)
ok("node شغّل دالة الفلتر", r.returncode == 0)
res = json.loads(r.stdout.strip())
print("DEBUG " + json.dumps(res, ensure_ascii=False))
ok("«الكل» بيرجّع كل الأصناف", res["all"] == [1, 2, 3, 4])
ok("قسم 29 بيرجّع أصنافه بس", res["cat29"] == [1])
ok("«بدون قسم» بيرجّع اللي من غير قسم (null أو غايب أو 0)", res["nocat"] == [2, 3, 4])
ok("قسم تاني فاضي مش بيرجّع اللي من غير قسم", res["other"] == [])

print("ALL PASSED")

import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
