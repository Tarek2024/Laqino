import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# المرحلة 12 / المرحلة 3: كروت الأقسام والمحتوى المتغير في الرئيسية. fake-DOM في node، ليس متصفحًا.
# البيانات هنا بيانات اختبار داخل قاعدة مؤقتة فقط.
from pagesrc import page_text
import os, re, json, threading, urllib.request, urllib.error, urllib.parse, tempfile, time, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8790), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8790"; D = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); HN = os.path.join(D, "test_ui_page_harness.js")
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + urllib.parse.quote(p, safe="/?=&"), json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def page(tok, steps):
    o = subprocess.run(["node", HN, "index", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=60); return json.loads(o.stdout)
call("POST", "/register", {"phone": "01012345678", "name": "سارة", "password": "password1"}); cu = call("POST", "/login", {"phone": "01012345678", "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
# منذ مرحلة 105 الزائر لا يرى أقسامًا افتراضية صامتة؛ الإدارة تحفظ الإعدادات أولًا.
st, secs = call("GET", "/home-sections")
ok("guest gets explicit not-configured before admin saves sections", st == 503 and secs.get("error") == "home_sections_not_configured")
st, secs = call("GET", "/home-sections", None, at)
call("POST", "/home-sections", {"sections": secs}, at)
# --- بدون أي بيانات: الأقسام المستقلة الأربعة، لا محتوى متغير وهمي
r = page("", [{"js": "go(0)", "snap": "v", "wait": 900}]); v = r["v"]; tiles = r.get("tiles", "")
heads = re.findall(r'<span class="h">(.*?)</span>', tiles)
ok("four independent section cards in the required order, no script errors", not r["errs"] and heads == ["الخدمات الطبية", "سوق لاقينو", "الخدمات المحلية", "التوصيل"])
ok("each card has an icon, a short description and an open indicator (except the disabled one)", tiles.count('class="ti"') == 4 and tiles.count('class="d"') == 4 and tiles.count("svg class=\"i go\"") == 3)
ok("cards route to the right sections", "mt=" in tiles and all(x in tiles for x in ("go(4)", "go(1)", "go(2)")))
ok("no dynamic section without real content (no ads, no service types)", "خدمات متاحة" not in r.get("services", "") and 'home-latest-empty' in v)
ok("search first, managed promo second, and section cards after the hero", v.index('id="gq"') < v.index('class="home-promo"') < v.index('class="tiles"') and 'class="home-hero"' in v and "تدور على إيه النهارده؟" not in v)
# --- إعلان حقيقي معتمد + مزوّد خدمة منشور
cid = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "furn", "name_ar": "أثاث", "is_active": True}, at)[1]["id"]
call("POST", f"/admin/categories/{cid}/fields", {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
lid = call("POST", "/listings", {"category_id": cid, "region_id": 3, "title": "كنبة ثلاثية", "description": "x", "fields": {"price": 3500}}, cu)[1]["id"]
r = page("", [{"js": "go(0)", "snap": "v", "wait": 900}])
ok("pending ad is not shown in the latest-ads section", "كنبة ثلاثية" not in r.get("homeLatestAds", "") and "كنبة ثلاثية" not in r.get("promo", ""))
call("POST", f"/admin/listings/{lid}/review", {"status": "approved"}, at)
# منذ مرحلة 105 إعلانات السوق تظهر في قسم «أحدث الإعلانات»، والبرومو مخصص لحملات الإدارة فقط.
r = page("", [{"js": "go(0)", "snap": "homeLatestAds", "wait": 1000}])
ok("approved market ad appears in the latest-ads section with its price", not r["errs"] and "كنبة ثلاثية" in r.get("homeLatestAds", "") and any(x in r.get("homeLatestAds", "") for x in ("3,500", "٣٬٥٠٠", "3٬500", "٣,٥٠٠")))
ok("promo keeps the managed-campaigns fallback, never user market ads", "كنبة ثلاثية" not in r.get("promo", "") and "منكم وليكم" in r.get("promo", ""))
t1 = call("POST", "/admin/service-types", {"name_ar": "سباكة"}, at)[1]["id"]
s1 = call("POST", "/admin/services", {"name_ar": "الأسطى محمود", "type_id": t1, "region_id": 3, "description": "x", "address": "y", "phone": "01012340000"}, at)[1]["id"]
r = page("", [{"js": "go(0)", "snap": "v", "wait": 2600}]); ok("unpublished provider: services card stays disabled, no chips", "soon" in r.get("tiles","") and "خدمات متاحة" not in r.get("services",""))
call("POST", f"/admin/services/{s1}/publish", {"published": True}, at)
r = page("", [{"js": "go(0)", "snap": "v", "wait": 2600}]); v = r["v"]
ok("published provider: services card becomes a link and a type chip appears", not r["errs"] and "soon" not in r.get("tiles","") and "SV={q:'',t:0};go(6)" in r.get("tiles","") and "خدمات متاحة" in r.get("services","") and f"svt({t1})" in r.get("services","") and "الأسطى محمود" not in v)
r = page("", [{"js": f"svt({t1})", "snap": "v", "wait": 1000}]); ok("type chip opens the filtered services list", "الأسطى محمود" in r["v"])
# --- فشل الشبكة لا يكسر الرئيسية
r = page("", [{"js": "var _f=fetch;fetch=(u,o)=>String(u).includes('/api/listings')||String(u).includes('/service-types')?Promise.reject(new Error('x')):_f(u,o);go(0)", "snap": "v", "wait": 3400}])
ok("dynamic content failing leaves search, promo, and cards intact and logs the failed API", not r["errs"] and r.get("tiles", "").count('class="ti"') == 4 and 'id="gq"' in r["v"] and 'class="home-promo"' in r["v"] and 'api:market-listings' in str(r.get('diagnostics',[])))
# Product catalogue remains available inside the medical section only.
source = page_text("index")
ok("products remain accessible from the medical tabs (only when the admin flag is on)", "MT('pr','prod'" in source and "FT.products" in source and "const tabs=`" in source)
ok("no standalone products homepage card or config key", "prod:()=>card('prod'" not in source and "{key:'prod',name:'المنتجات'" not in source)
print("ALL PASSED")
