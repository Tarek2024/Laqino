import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""الويب: قرار المالك 8 ديسمبر 2026 بدل تحذير region_mismatch القديم — طلب التوصيل ما يوصلش لمنطقة مش منطقة العميل.
الصفحة مابتخلّيش الطلب يتعمل لو GPS العميل في منطقة تانية، وبتعرض رسالة الرفض من السيرفر. GPS جوه منطقة الطلب بيمشي عادي.
DOM وهمي في node، مش متصفح."""
import os, sys, json, threading, time, tempfile, subprocess, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
RIYAD = 3  # مركز الرياض المزروع في server.init — منطقة العميل في الاختبار
legacy_zone(RIYAD, "wr-here", "قرية جوه المنطقة", 1, 30.0, 31.0)      # GPS جوه منطقة العميل
G = call("POST", "/admin/regions", {"parent_id": call("GET", "/regions")[1][0]["id"], "level": "governorate", "slug": "wr-gov2", "name_ar": "محافظة بعيدة", "is_active": True}, at)[1]["id"]
M2 = call("POST", "/admin/regions", {"parent_id": G, "level": "markaz", "slug": "wr-far", "name_ar": "مركز بعيد", "is_active": True, "lat": 31.5, "lng": 32.5}, at)[1]["id"]
legacy_zone(M2, "wr-far-zone", "قرية بعيدة", 1, 31.5, 32.5)           # GPS في منطقة تانية
call("POST", "/register", {"phone": "01197000201", "name": "عميل الويب", "password": "password1"})
tok = call("POST", "/login", {"phone": "01197000201", "password": "password1"})[1]["token"]
ok("منطقة العميل اتحفظت (مركز الرياض)", call("POST", "/me/region", {"region_id": RIYAD}, tok)[0] == 200)
HN = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_page_harness.js")
def page(steps):
    o = subprocess.run(["node", HN, "index", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    if o.returncode != 0: print(o.stdout[-800:], o.stderr[-800:], flush=True)
    return json.loads(o.stdout)
fill = ("document.getElementById('vt').value='motorcycle';document.getElementById('pk').value='شارع الاستلام';"
        "document.getElementById('dr').value='عنوان التسليم';crypto={randomUUID:()=>'rk-wr-web-'+Math.random()};")
def orders(): return call("GET", "/delivery/orders", None, tok)[1]
here = page([{"js": "go(2)", "wait": 700},
             {"js": fill + "window.LaqLoc={pinFields:()=>({dropoff_lat:30.0,dropoff_lng:31.0})};", "wait": 200},
             {"js": "order()", "wait": 2500, "snap": "v"}])
out = here.get("v") or ""
ok("GPS جوه منطقة العميل: الطلب اتعمل فعلاً", "تم إنشاء الطلب" in out)
ok("ومفيش تحذير اختلاف منطقة قديم", "تنبيه" not in out)
n = len(orders())
far = page([{"js": "go(2)", "wait": 700},
            {"js": fill + "window.LaqLoc={pinFields:()=>({dropoff_lat:31.5,dropoff_lng:32.5})};", "wait": 200},
            {"js": "order()", "wait": 2500, "snap": "v"},
            {"snap": "deliv-region-box"}])  # صندوق رسالة رفض المنطقة — الرسالة بتتبني بـcreateElement جواه
box2 = far.get("deliv-region-box") or ""
out2 = (far.get("v") or "") + box2
ok("GPS في منطقة تانية: الطلب اترفض ورسالة الرفض ظاهرة للعميل", "منطقتك" in out2)
ok("وتلميح تصحيح الموقع ظاهر (كود GPS مالوش زرار «اختار منطقتك» بالتصميم)", "شيل دبوس الموقع" in box2)
ok("ومفيش طلب جديد اتسجل", len(orders()) == n)
print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
