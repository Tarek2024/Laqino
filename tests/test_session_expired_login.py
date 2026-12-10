import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# جلسة منتهية: توكن صالح بيتم إلغاؤه من السيرفر فعلاً (logout) وبعدها نفتح التابات.
# fake-DOM في node (ليس متصفحًا) — الدليل بالنقر في المتصفح بيتسجل في تقرير التسليم.
from pagesrc import page_text
import os, re, json, threading, urllib.request, urllib.error, urllib.parse, tempfile, time, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8792), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8792"; D = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); HN = os.path.join(D, "test_ui_page_harness.js")
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + urllib.parse.quote(p, safe="/?=&"), json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def page(tok, steps):
    o = subprocess.run(["node", HN, "index", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=90); return json.loads(o.stdout)

call("POST", "/register", {"phone": "01012345678", "name": "سارة", "password": "password1"})
tok = call("POST", "/login", {"phone": "01012345678", "password": "password1"})[1]["token"]
ok("توكن صالح بيشتغل قبل الإلغاء", call("GET", "/me", None, tok)[0] == 200)
ok("إلغاء الجلسة من السيرفر نجح", call("POST", "/logout", {}, tok)[0] == 200)
ok("السيرفر بيرفض التوكن الملغي فعلاً (401)", call("GET", "/me", None, tok)[0] == 401)

# ١) تبويب «حسابي» بتوكن ملغي — الحالة اللي كانت بتطلع صفحة فاضية.
# ME متعبّى عن قصد عشان نتخطى بوابة /me السريعة ونوصل لنفس مسار Promise.all اللي كان بيوقع الصفحة.
r = page(tok, [{"js": "ME={id:1}"}, {"js": "go(3)", "snap": "v", "wait": 1500},
               {"js": "document.getElementById('diag').innerHTML='T_EMPTY='+(T?'NO':'YES')", "snap": "diag"}])
v = r["v"]
ok("جلسة منتهية: فورم الدخول ظهر بدل الشاشة الفاضية", "تسجيل الدخول" in v and v.count('class="sk') == 0)
ok("جلسة منتهية: فيه سطر واضح للمستخدم", "انتهت الجلسة" in v)
ok("جلسة منتهية: التوكن القديم اتشال من الذاكرة", "T_EMPTY=YES" in r.get("diag", ""))
ok("جلسة منتهية: مفيش أخطاء سكريبت", not r["errs"])

# ١-ب) نفس الحالة على مسار «شوف المزيد» (apiX) — لازم يمسك 401 بنفس الطريقة.
# نرجّع نفس التوكن الملغي في الذاكرة لأن التحميل الأول بيصفّيه قبل الخطوة دي
_set_tok = "T=" + json.dumps(tok) + ";"
r2 = page(tok, [{"js": _set_tok + "apiX('/me').then(function(){document.getElementById('dx').innerHTML='NO_THROW'},"
                      "function(e){document.getElementById('dx').innerHTML='CODE='+(e&&e.code)+'|T='+(T?'SET':'EMPTY')})",
                "snap": "dx", "wait": 900}])
ok("apiX: 401 بيرفع خطأ الجلسة المنتهية ويمسح التوكن", "CODE=SESSION_EXPIRED|T=EMPTY" in r2.get("dx", ""))

# ٢) نفس الجلسة المنتهية على كل تاب — ما ينفعش أي تاب يطلع فاضي.
for t in (0, 1, 2, 3, 4):
    r = page(tok, [{"js": "ME={id:1}"}, {"js": "go(%d)" % t, "snap": "v", "wait": 1500}])
    ok("جلسة منتهية — التاب %d مش فاضي ومفيش أخطاء" % t, len(r["v"]) > 200 and not r["errs"])
print("DONE session expired")
