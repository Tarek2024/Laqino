import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# زر «اطلب دليفري/مندوب» لكل كيان : delivery_enabled على providers و shops افتراضيًا مفتوح (سلوك الإنتاج: main ما فيهوش البوابة دي)،
# الأدمن يقفله/يفتحه لكل صيدلية/محل من /toggle، والمفتاح العام (provider_delivery_enabled/shop_delivery_enabled) يظل سيد الموقف.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8957; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ph, pid = user("01070000001"); own, _ = user("01070000002")
call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": 3, "address": "شارع البحر"}, ph)
call("POST", f"/admin/providers/{pid}/review", {"status": "approved"}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
S = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": 3}, own)[1]["id"]
call("POST", "/admin/shops/%d/review" % S, {"status": "approved"}, at)
call("POST", "/admin/provider-delivery", {"enabled": True, "commission": 0}, at)
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0}, at)

# الافتراضي مفتوح لكل كيان (سلوك الإنتاج)، والأدمن يقفله بالـtoggle
ok("pharmacy: global on and per-entity default OPEN (production parity) -> GET enabled True", call("GET", "/provider/delivery-requests", None, ph)[1]["enabled"] is True)
ok("shop: global on and per-entity default OPEN (production parity) -> GET enabled True", call("GET", f"/owner/shops/{S}/delivery-requests", None, own)[1]["enabled"] is True)
call("POST", f"/admin/provider-delivery/{pid}/toggle", {"enabled": False}, at); call("POST", f"/admin/shop-delivery/{S}/toggle", {"enabled": False}, at)
ok("pharmacy: closed by admin -> GET enabled False", call("GET", "/provider/delivery-requests", None, ph)[1]["enabled"] is False)
ok("pharmacy: create blocked per-entity (403)", call("POST", "/provider/delivery-request", {}, ph)[0] == 403)
ok("shop: closed by admin -> GET enabled False", call("GET", f"/owner/shops/{S}/delivery-requests", None, own)[1]["enabled"] is False)
ok("shop: create blocked per-entity (403)", call("POST", f"/owner/shops/{S}/delivery-request", {}, own)[0] == 403)

# صلاحيات وتحقق التوجل
ok("toggle is admin-only", call("POST", f"/admin/provider-delivery/{pid}/toggle", {"enabled": True}, ph)[0] == 403 and call("POST", f"/admin/shop-delivery/{S}/toggle", {"enabled": True}, own)[0] == 403)
ok("toggle rejects non-bool", call("POST", f"/admin/provider-delivery/{pid}/toggle", {"enabled": "yes"}, at)[0] == 400)
ok("toggle 404 for unknown ids", call("POST", "/admin/provider-delivery/99999/toggle", {"enabled": True}, at)[0] == 404 and call("POST", "/admin/shop-delivery/99999/toggle", {"enabled": True}, at)[0] == 404)

# الأدمن يفتح لكل كيان على حدة
ok("admin enables the pharmacy", call("POST", f"/admin/provider-delivery/{pid}/toggle", {"enabled": True}, at)[1]["delivery_enabled"] is True)
ok("pharmacy: GET enabled now True", call("GET", "/provider/delivery-requests", None, ph)[1]["enabled"] is True)
ok("pharmacy: create works after toggle", call("POST", "/provider/delivery-request", {}, ph)[0] == 201)
ok("admin enables the shop", call("POST", f"/admin/shop-delivery/{S}/toggle", {"enabled": True}, at)[1]["delivery_enabled"] is True)
ok("shop: GET enabled now True", call("GET", f"/owner/shops/{S}/delivery-requests", None, own)[1]["enabled"] is True)
ok("shop: create works after toggle", call("POST", f"/owner/shops/{S}/delivery-request", {}, own)[0] == 201)

# القفل مرة أخرى يمنع فورًا
ok("admin disables the pharmacy", call("POST", f"/admin/provider-delivery/{pid}/toggle", {"enabled": False}, at)[1]["delivery_enabled"] is False)
ok("pharmacy: blocked again", call("POST", "/provider/delivery-request", {}, ph)[0] == 403)

# المفتاح العام سيد الموقف: كيان مفعّل + عام مقفول = ممنوع
call("POST", f"/admin/shop-delivery/{S}/toggle", {"enabled": True}, at)
call("POST", "/admin/shop-delivery", {"enabled": False, "commission": 0}, at)
ok("global stays master: entity on + global off -> 403", call("POST", f"/owner/shops/{S}/delivery-request", {}, own)[0] == 403)
ok("and GET shows disabled", call("GET", f"/owner/shops/{S}/delivery-requests", None, own)[1]["enabled"] is False)
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
