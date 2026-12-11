import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ٤٠ من المتوسط (11 ديسمبر 2026): توكن الجهاز كان بيفضل مربوط بكل حساب دخل عليه،
فالحساب القديم لسه بيستلم إشعاراته على نفس الجهاز. التست بيثبت إن التسجيل الجديد بيشيل
التوكن من الحساب القديم، وإن تسجيل الخروج بيمسح حساب واحد بس."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server, domains.fcm as fcm
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]
fcm.enabled = lambda: True  # من غير مفاتيح FCM: بنختبر ربط التوكن بس

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

a = user("01090000701"); b = user("01090000702")
aid = call("GET", "/me", None, a)[1]["id"]; bid = call("GET", "/me", None, b)[1]["id"]
TOK = "tok-" + "x" * 40
ok("الحساب الأول يسجّل التوكن", call("POST", "/fcm/register", {"token": TOK}, a)[0] == 200)
ok("التوكن مربوط بالحساب الأول", sqlv("SELECT COUNT(*) FROM fcm_tokens_user WHERE token=? AND user_id=?", TOK, aid)[0][0] == 1)
ok("الحساب التاني يسجّل نفس التوكن (نفس الجهاز)", call("POST", "/fcm/register", {"token": TOK}, b)[0] == 200)
ok("التوكن اتشال من الحساب الأول", sqlv("SELECT COUNT(*) FROM fcm_tokens_user WHERE token=? AND user_id=?", TOK, aid)[0][0] == 0)
ok("التوكن بقى للحساب التاني بس", sqlv("SELECT COUNT(*) FROM fcm_tokens_user WHERE token=?", TOK)[0][0] == 1)
ok("الجدول القديم كمان للحساب التاني بس", sqlv("SELECT user_id FROM fcm_tokens WHERE token=?", TOK)[0][0] == bid)
ok("الحساب الأول مش هيستلم على التوكن ده", fcm.tokens_of(server.db(), aid) == [])
ok("الحساب التاني بيستلم", fcm.tokens_of(server.db(), bid) == [TOK])
ok("تسجيل الخروج بيمسح حساب واحد بس", call("POST", "/fcm/unregister", {"token": TOK}, b)[0] == 200 and sqlv("SELECT COUNT(*) FROM fcm_tokens_user WHERE token=?", TOK)[0][0] == 0)
print("كل اختبارات ربط توكن الجهاز نجحت")
