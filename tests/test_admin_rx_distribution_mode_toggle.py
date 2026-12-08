import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك (7 ديسمبر 2026): «أنا عندي الوضعين يدوي وتلقائي في روشتات» —
الأدمن لازم يبدّل وضع توزيع الروشتات (manual/auto) من اللوحة، والتبديل يتحفظ فعلاً
ويظهر بعد الـreload. الفحص ده بيغطي الحفظ والقراءة في الاتجاهين، والرفض للقيمة الغلط،
وإن الحفظ من غير الحقل ما يغيّرش القيمة الحالية."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3

DB = tempfile.mktemp(prefix="laqino-distmode-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-distmode-up-")
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
PORT = 8977
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(.3)


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())


def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r


ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or exit(1))

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
mk = q("SELECT id FROM regions WHERE level='markaz' AND is_active=1 LIMIT 1")
ok("markaz region exists for automatic routing", bool(mk))
mkz = mk[0][0]
stored = lambda: q("SELECT value FROM settings WHERE key='rx_distribution_mode'")[0][0]

# 1) الافتراضي ما اتغيّرش: auto
ok("default is auto", call("GET", "/admin/rx/routing-settings", None, at)[1]["settings"].get("rx_distribution_mode") == "auto")
ok("default stored as auto", stored() == "auto")

# 2) auto -> manual من نفس مسار الحفظ، وبان بعد الـreload
c, r = call("POST", "/admin/rx/routing-settings",
            {"routing_mode": "automatic", "claim_mode": 1, "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
             "distribution_regions": [mkz], "distribution_mode": "manual"}, at)
ok("save manual accepted", c == 200)
ok("manual saved in DB", stored() == "manual")
ok("manual shows after reload", call("GET", "/admin/rx/routing-settings", None, at)[1]["settings"].get("rx_distribution_mode") == "manual")

# 3) manual -> auto
c, r = call("POST", "/admin/rx/routing-settings",
            {"routing_mode": "automatic", "claim_mode": 1, "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
             "distribution_regions": [mkz], "distribution_mode": "auto"}, at)
ok("save auto accepted", c == 200)
ok("auto saved in DB", stored() == "auto")
ok("auto shows after reload", call("GET", "/admin/rx/routing-settings", None, at)[1]["settings"].get("rx_distribution_mode") == "auto")

# 4) قيمة غلط -> 400 والقيمة الحالية ما بتتغيّرش
c, r = call("POST", "/admin/rx/routing-settings",
            {"routing_mode": "automatic", "claim_mode": 1, "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
             "distribution_regions": [mkz], "distribution_mode": "banana"}, at)
ok("invalid distribution_mode rejected 400", c == 400)
ok("invalid save leaves value untouched", stored() == "auto")

# 5) حفظ من غير الحقل ما يقلبش الوضع (باقي الحفظ شغال عادي)
call("POST", "/admin/rx/routing-settings",
     {"routing_mode": "automatic", "claim_mode": 1, "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
      "distribution_regions": [mkz], "distribution_mode": "manual"}, at)
c, r = call("POST", "/admin/rx/routing-settings",
            {"routing_mode": "automatic", "claim_mode": 1, "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
             "distribution_regions": [mkz]}, at)
ok("save without the field keeps manual", c == 200 and stored() == "manual")

# 6) الحفظ مسجّل في audit_log بالوضع الجديد
d = q("SELECT detail FROM audit_log WHERE action='settings.rx_routing' ORDER BY id DESC LIMIT 1")[0][0]
ok("audit_log carries distribution_mode", json.loads(d).get("distribution_mode") == "manual")
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
