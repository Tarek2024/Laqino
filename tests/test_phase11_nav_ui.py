import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# المرحلة 11 / A-2 + المرحلة 4: التنقل الأفقي بعد استبدال تبويب الخدمات بمدخل المحلات.
# اختبارات fake-DOM في node، وليست اختبار متصفح حقيقي.
from pagesrc import page_text
import os, re, json, threading, urllib.request, urllib.error, tempfile, time, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8783), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8783"; D = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); HN = os.path.join(D, "test_ui_page_harness.js")
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def page(tok, steps):
    o = subprocess.run(["node", HN, "index", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=60)
    return json.loads(o.stdout)
html = page_text("index")
nav = re.search(r"<nav>(.*?)</nav>", html, re.S).group(1)
buttons = re.findall(r'<button id="t\d".*?</button>', nav, re.S)
labels = [re.sub(r"<[^>]+>", "", re.findall(r"<span>[^<]+</span>", b)[-1]) for b in buttons]
ok("nav has exactly 5 destinations with the new shops label", labels == ["الرئيسية", "الطبي", "السوق", "محلات", "حسابي"])
ok("old services label is removed from horizontal navigation", "خدمات لاقينو" not in nav)
ok("shops tab uses the existing 3D storefront symbol and opens shops page directly", 'id="t6" onclick="location.href=\'/shops.html\'"' in nav and '<use href="#i3-shop"/>' in nav)
ok("shops destination page exists", os.path.isfile(os.path.join(D, "static", "shops.html")))
ok("other four navigation destinations and their handlers are unchanged", all(x in nav for x in ('id="t0" onclick="go(0)"', 'id="t4" onclick="go(4)"', 'id="t1" onclick="go(1)"', 'id="t3" onclick="go(3)"')))
ok("delivery and sub-sections are not separate nav items", len(labels) == 5 and not any(x in labels for x in ("دليفري", "التوصيل", "الأطباء", "المعامل", "العقارات")))
ok("no stale طلباتي nav label", "طلباتي" not in labels)
g = page("", [{"js": "go(3)", "snap": "v"}])
ok("guest account tab asks to sign in, no script errors", not g["errs"] and "تسجيل الدخول" in g["v"] and "تسجيل الخروج" not in g["v"])
call("POST", "/register", {"phone": "01011111111", "name": "سارة", "password": "password1"}); tk = call("POST", "/login", {"phone": "01011111111", "password": "password1"})[1]["token"]
h = page(tk, [{"js": "go(0)", "snap": "v", "wait": 900}])
ok("home greets user, no change-password form / logout there", not h["errs"] and "أهلًا سارة" in h.get("account","") and 'id="cpo"' not in h["v"] and "تسجيل الخروج" not in h["v"])
a = page(tk, [{"js": "go(3)", "snap": "v", "wait": 900}])
ok("account tab: name, phone, logout, orders section", not a["errs"] and "حسابي" in a["v"] and "سارة" in a["v"] and "01011111111" in a["v"] and "تسجيل الخروج" in a["v"] and "طلباتي" in a["v"])
c = page(tk, [{"js": "CP=1;go(3)", "snap": "v", "wait": 900}])
ok("account tab shows change-password form once", 'id="cpo"' in c["v"] and c["v"].count('id="cpo"') == 1)
for i in (1, 2, 4):
    r = page(tk, [{"js": f"go({i})", "snap": "v", "wait": 900}]); ok(f"internal view {i} still renders without errors", not r["errs"] and len(r["v"]) > 50)
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
