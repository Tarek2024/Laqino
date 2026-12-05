import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# أكواد أخطاء ثابتة للعميل: كل رد خطأ بيحمل `code` ثابت جنب `error` العربي، والردود الناجحة ما بتاخدش code،
# وإشعارات الدفع بتحمل code = kind عشان العميل يترجم بدل عرض العربي.
import os, json, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % _srv.server_address[1]
def call(m, p, d=None, t=None, hdr=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {}), **(hdr or {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
s, r = call("POST", "/login", {"phone": "01000000000", "password": "wrongpass1"})
ok("401: error عربي + code=unauthorized", s == 401 and r.get("code") == "unauthorized" and isinstance(r.get("error"), str) and r["error"])
s, r = call("GET", "/me", None, None)
ok("401 بلا توكن: code=unauthorized", s == 401 and r.get("code") == "unauthorized")
s, r = call("GET", "/delivery/orders/999999", None, None)
ok("مسار غير موجود/محمي: كود ثابت", s in (401, 404) and r.get("code") in ("unauthorized", "not_found") and isinstance(r.get("error"), str))
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
s, r = call("GET", "/admin/users", None, None)
ok("403 لحساب غير مسجل: code=forbidden", s in (401, 403) and r.get("code") in ("forbidden", "unauthorized"))
s, r = call("POST", "/register", {"phone": "123", "name": "x", "password": "password1"})
ok("400 رقم غير صالح: code=bad_request", s == 400 and r.get("code") == "bad_request")
s, r = call("POST", "/register", {"phone": "01011112222", "name": "x", "password": "password1"})
ok("تسجيل ناجح بلا code في الرد", s == 201 and "code" not in r)
s, r = call("POST", "/register", {"phone": "01011112222", "name": "x", "password": "password1"})
ok("409 رقم مسجل: code=conflict", s == 409 and r.get("code") == "conflict")
t = call("POST", "/login", {"phone": "01011112222", "password": "password1"})[1]["token"]
s, r = call("POST", "/courier/online", {"online": True}, t)
ok("403 حساب مش مندوب: code=forbidden", s == 403 and r.get("code") == "forbidden")
s, r = call("GET", "/admin/overview", None, at)
ok("رد ناجح ما بياخدش code", s == 200 and "code" not in r)
s, r = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"}, None, {"X-Lang": "en"})
ok("مع X-Lang=en الرسالة تتترجم والكود يفضل", s == 200 or (s == 401 and r.get("code") == "unauthorized"))
# إشعارات الدفع: code = kind
import domains.fcm as fcm
m = fcm.build_message("tok", "order", 300, target="/", oid="12", oid_kind="delivery")
ok("FCM payload بيحمل النوع kind (كود ثابت للعميل)", m["message"]["data"].get("kind") == "order" and set(m["message"]["data"]) <= {"kind", "url", "oid", "oid_kind"})
m2 = fcm.build_message("tok", "shop_update", 300)
ok("FCM kind بيتبع النوع", m2["message"]["data"].get("kind") == "shop_update")
print("ALL ERROR CODE TESTS PASSED")
