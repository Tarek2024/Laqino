import os as _o, sys as _s, re, subprocess, json

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""أصناف المحلات من غير قسم ما تختفيش (قرار هندسي 12 ديسمبر 2026).

المشكلة في البرودكشن: أصناف كتير category_id=NULL (المحل 7: ٥ أصناف كلهم NULL وقسم
واحد 29)، فاختيار القسم كان بيرجّع صفر والمنيو بيبان فاضي.

الإصلاح في الواجهة بس: زرار «بدون قسم» (MENU_CAT=-1) بيعرض الأصناف اللي من غير قسم.
مراجعة كريم/عمرو لقت إن الزرار كان بيتبني من أول صفحة بس (host.dataset.ready بيمنع
إعادة بناء الأزرار)، فلو أول ٤٠ صنف مفيهمش صنف من غير قسم والصنف جه في صفحة تانية،
الزرار ما كانش يظهر. الفحص ده بيغطي الحالتين:
1. دالة الفلتر menuRowMatch (الكل / قسم / بدون قسم / قسم تاني).
2. بناء الأزرار من مجموع الصفحات: صفحة أولى بلا أصناف من غير قسم = مفيش زرار،
   وبعد ضم صفحة تانية فيها صنف من غير قسم = الزرار بيظهر.
3. إعادة بناء الشريط لما حالة «فيه أصناف من غير قسم» تتغيّر.
4. مفيش category_id=-1 بيروح للسيرفر.
"""

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

js = open(_o.path.join(_R, "static", "js", "shops.js"), encoding="utf-8").read()

ok("دالة الفلتر menuRowMatch موجودة", "function menuRowMatch(x){" in js)
ok("drawMenu بيستخدم menuRowMatch", "all.filter(x=>menuRowMatch(x)&&" in js)
ok("بناء شريط الأقسام في دالة مستقلة menuCatsHtml", "function menuCatsHtml(cats,all){" in js)
ok("drawMenu بيبني الشريط من menuToolsHtml", "const tools=menuToolsHtml(cats,all,swipeHint);" in js)
ok("الشريط بيتبني تاني لما حالة «بدون قسم» تتغيّر",
   "host.dataset.uncat!==uncatKey" in js and "host.dataset.uncat=uncatKey" in js)
ok("مفيش category_id=-1 للسيرفر", "if(MENU_CAT>0)params.set('category_id'" in js)

m_row = re.search(r"function menuRowMatch\(x\)\{[^}]*\}", js)
m_cats = re.search(r"function menuCatsHtml\(cats,all\)\{.*?\n\}", js, re.S)
ok("استخراج دالة الفلتر", bool(m_row))
ok("استخراج دالة بناء الأزرار", bool(m_cats))

prog = (
    "let MENU_CAT=0;\n"
    "const esc=s=>String(s).replace(/[&<>\"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','\"':'&quot;',\"'\":'&#39;'}[c]));\n"
    "const nm=o=>(o&&(o.name_ar||o.name))||'';\n"
    + m_row.group(0) + "\n"
    + m_cats.group(0) + "\n"
    "const cats=[{id:29,name_ar:'عروض'}];\n"
    "const items=[{id:1,category_id:29},{id:2,category_id:null},{id:3},{id:4,category_id:0}];\n"
    "const pick=()=>items.filter(menuRowMatch).map(x=>x.id);\n"
    "const out={};\n"
    "out.all=pick();\n"
    "MENU_CAT=29;out.cat29=pick();\n"
    "MENU_CAT=-1;out.nocat=pick();\n"
    "MENU_CAT=99;out.other=pick();\n"
    "MENU_CAT=0;\n"
    "// صفحة أولى: كل الأصناف في قسم 29 → مفيش زرار «بدون قسم»\n"
    "const page1=[{id:1,category_id:29},{id:5,category_id:29}];\n"
    "out.html_page1=menuCatsHtml(cats,page1);\n"
    "// بعد ضم صفحة تانية فيها صنف من غير قسم (زي مسار loadMoreMenu)\n"
    "const page2=[{id:6,category_id:null}];\n"
    "out.html_paged=menuCatsHtml(cats,page1.concat(page2));\n"
    "MENU_CAT=-1;out.html_paged_selected=menuCatsHtml(cats,page1.concat(page2));\n"
    "process.stdout.write(JSON.stringify(out));\n"
)
r = subprocess.run(["node", "-e", prog], capture_output=True, text=True, timeout=60)
ok("node شغّل الدوال", r.returncode == 0)
if r.returncode != 0:
    print(r.stderr[-800:])
res = json.loads(r.stdout.strip())
print("DEBUG filter=" + json.dumps({k: res[k] for k in ("all", "cat29", "nocat", "other")}, ensure_ascii=False))

ok("«الكل» بيرجّع كل الأصناف", res["all"] == [1, 2, 3, 4])
ok("قسم 29 بيرجّع أصنافه بس", res["cat29"] == [1])
ok("«بدون قسم» بيرجّع اللي من غير قسم (null أو غايب أو 0)", res["nocat"] == [2, 3, 4])
ok("قسم تاني فاضي مش بيرجّع اللي من غير قسم", res["other"] == [])
ok("أول صفحة بلا أصناف من غير قسم: مفيش زرار «بدون قسم»", "بدون قسم" not in res["html_page1"])
ok("بعد صفحة تانية فيها صنف من غير قسم: الزرار ظهر", "بدون قسم" in res["html_paged"] and 'data-category="-1"' in res["html_paged"])
ok("الزرار بيتعلّم كـمختار لما MENU_CAT=-1",
   'data-category="-1" class="on"' in res["html_paged_selected"] and 'aria-pressed="true"' in res["html_paged_selected"])

print("ALL PASSED")

import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
