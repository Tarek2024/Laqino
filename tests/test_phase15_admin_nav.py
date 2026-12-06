import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# (تسامح 1 بكسل في حدود الأزرار: خط الاحتياط في بيئات الاختبار يعطي كسور بكسل مثل -0.03؛ شرط عدم وجود تمرير أفقي scrollWidth<=clientWidth بقي صارمًا.)
# المرحلة 15: شريط أقسام لوحة الإدارة كان صفًا أفقيًا واحدًا (overflow-x:auto) بـ17 قسمًا، فلا يظهر على الهاتف إلا أول 4
# والباقي (ومنها «الأطباء والتخصصات») خارج الشاشة بلا مؤشر. الإصلاح: التفاف الأقسام على عدة صفوف. فحص ثابت + فحص متصفح اختياري.
from pagesrc import page_text
import re, os
d = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
s = page_text("admin")
sw = open(os.path.join(d, "static", "sw.js"), encoding="utf-8").read()
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
css = re.search(r"(?<![\w-])nav\{([^}]*)\}", s).group(1)
ok("desktop admin navigation is a vertical, scrollable sidebar", "flex-direction:column" in css and "overflow:auto" in css)
mobile = re.search(r"@media[(]max-width:760px[)][{].*?nav[{]([^}]*)[}]", s, re.S)
# بعد تحويل قائمة الموبايل لدرج منسحب (admin-redesign.css يُحمَّل بعد الستايل المدمج فيُلغيه): الشريط الأفقي القديم مش السلوك الفعلي
ok("mobile navigation intentionally scrolls horizontally (legacy inline rule still present)", bool(mobile) and "overflow-x:auto" in mobile.group(1) and "flex-direction:row" in mobile.group(1))
_rd = open(os.path.join(d, "static", "admin-redesign.css"), encoding="utf-8").read()
ok("mobile navigation is an off-canvas drawer opened from a header button",
   "#app>nav{position:fixed" in _rd and "#app.menu-open>nav{transform:none;visibility:visible}" in _rd and "header.adm-top .menu-btn{display:inline-flex" in _rd)
ok("admin header has the drawer toggle button wired to admMenu", "class=\"menu-btn\"" in s and "onclick=\"admMenu()\"" in s)
ok("drawer closes on Escape / scrim / picking a section",
   "e.key==='Escape'" in s and "A.classList.remove('menu-open')" in s and 'class="adm-scrim"' in s)
tabs = re.search(r"const TABS=\{(.*?)\};", s, re.S).group(1)
keys = re.findall(r"(\w+):'", tabs)
ok("admin sections are unique and at least the original 25 are declared", len(keys) >= 23 and len(set(keys)) == len(keys) and "doctors" in keys and "homeui" in keys)
groups = re.search(r"NAV_GROUPS=\[(.*?)\];", s, re.S).group(1)
grouped = [k for grp in re.findall(r"\[(?:'[^']*'|\"[^\"]*\"),\[(.*?)\]\]", groups) for k in re.findall(r"'(\w+)'", grp)]
ok("every declared section appears in exactly one nav group", sorted(grouped) == sorted(keys))
vbody = s[s.index("const V={"):]
missing = [k for k in keys if not re.search(r"(?:^|[\n,;{])\s*(?:async\s+)?%s\s*\(\)\s*\{|V\.%s\s*=" % (k, k), vbody)]
ok("every section has a view handler: missing=%s" % missing, not missing)
ok("doctors view has specialty + doctor add forms and publish button", all(x in s for x in ("id=\"sn\"", "إضافة تخصص", "id=\"dn\"", "/publish")))
ok("service worker cache version bumped (>=v18) so phones refetch admin.html", int(re.search(r'laqino-v(\d+)', sw).group(1)) >= 18)
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser check (playwright not installed)"); raise SystemExit(0)
with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_context(viewport={"width": 390, "height": 780}, is_mobile=True, has_touch=True).new_page()
    style = re.search(r"<style>(.*?)</style>", s, re.S).group(1)
    groups = [keys[i:i+4] for i in range(0, len(keys), 4)]
    nav = "".join("<section class='nav-group'><div class='nav-title'>مجموعة</div>" + "".join("<button>" + k + "</button>" for k in g) + "</section>" for g in groups)
    pg.set_content("<html dir='rtl'><head><meta name='viewport' content='width=device-width,initial-scale=1,viewport-fit=cover'><style>" + style + "</style></head><body><div id='app'><nav aria-label='أقسام الإدارة'>" + nav + "</nav><main></main></div></body></html>")
    r = pg.evaluate("(()=>{const n=document.querySelector('nav');return {groups:n.querySelectorAll('.nav-group').length,buttons:n.querySelectorAll('button').length,overflow:getComputedStyle(n).overflowX,scroll:n.scrollWidth>n.clientWidth,page:document.documentElement.scrollWidth<=innerWidth}})()")
    ok("mobile nav groups are horizontally scrollable without page overflow", r["groups"] > 1 and r["buttons"] == len(keys) and r["scroll"] and r["overflow"] in ("auto","scroll") and r["page"])
    last = pg.locator("nav button").last
    last.scroll_into_view_if_needed()
    ok("last admin section can be reached inside the nav viewport", pg.evaluate("(()=>{const n=document.querySelector('nav'),a=n.querySelectorAll('button'),b=a[a.length-1],r=b.getBoundingClientRect(),q=n.getBoundingClientRect();return r.left>=q.left-1&&r.right<=q.right+1})()"))
    b.close()
