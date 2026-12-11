import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""GET /api/admin/db/indexes — تشخيص فهارس المسار الساخن (11 ديسمبر 2026).

السبب: بعد نشر 82f167a1 اتطلب تأكيد إن الفهارس الستة (core/indexes.py) موجودة فعليًا في
قاعدة الإنتاج، ومكانش فيه أي طريق للقراءة من بره. الإضافة تشخيصية بحتة: قراءة واحدة على
sqlite_master، صفر كتابة، وصفر تغيير في أي مسار موجود.

الفحوص:
1. من غير تسجيل دخول -> 401.
2. حساب عادي (عميل) -> 403.
3. أدمن -> 200، والستة متوقعين وموجودين، ومفيش ناقص.
4. لو فهرس اتحذف من القاعدة -> يظهر في missing، وباقي الخمسة يفضلوا في present.
5. مفيش أي كتابة: القيمة اللي في settings ما بتتغيرش، وعدد الفهارس ما بيزيدش بعد النداء.
"""
import os, sys, json, tempfile, threading, time, socket, sqlite3, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

DB = os.environ["LAQINO_DB"]
ADMIN = ("01000000000", "AdminPass123")

F = []
N = [0]


def ok(name, cond, note=""):
    N[0] += 1
    print(("PASS " if cond else "FAIL ") + name + (" :: " + str(note) if note and not cond else ""), flush=True)
    if not cond:
        F.append(name)


server.init(*ADMIN)
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)


def call(method, path, data=None, tok=None):
    body = json.dumps(data).encode() if data is not None else None
    r = urllib.request.Request(BASE + path, body, {"Content-Type": "application/json", **({"Authorization": "Bearer " + tok} if tok else {})}, method=method)
    try:
        x = urllib.request.urlopen(r, timeout=10)
        return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def login(phone, pw):
    st, j = call("POST", "/api/login", {"phone": phone, "password": pw})
    return j.get("token") if st == 200 else None


EXPECTED = ["ix_cart_items_cart", "ix_carts_customer", "ix_files_owner", "ix_notif_kind_ref", "ix_users_role", "ix_delivery_origin"]

at = login(*ADMIN)
ok("admin can log in", bool(at))
call("POST", "/api/register", {"phone": "01066660007", "name": "diag", "password": "password1"})
ut = login("01066660007", "password1")
ok("customer can log in", bool(ut))

st, j = call("GET", "/api/admin/db/indexes")
ok("anonymous -> 401", st == 401, (st, j))
st, j = call("GET", "/api/admin/db/indexes", tok=ut)
ok("customer -> 403", st == 403, (st, j))
st, j = call("POST", "/api/admin/db/indexes", {}, tok=at)
ok("POST -> 404 (read-only endpoint)", st == 404, (st, j))

before_total = sqlite3.connect(DB).execute("SELECT COUNT(*) FROM sqlite_master WHERE type='index'").fetchone()[0]
st, j = call("GET", "/api/admin/db/indexes", tok=at)
ok("admin -> 200", st == 200, (st, j))
ok("expected lists exactly the six hot-path indexes", j.get("expected") == EXPECTED, j.get("expected"))
ok("all six are present after boot", j.get("present") == EXPECTED and j.get("missing") == [], (j.get("present"), j.get("missing")))
after_total = sqlite3.connect(DB).execute("SELECT COUNT(*) FROM sqlite_master WHERE type='index'").fetchone()[0]
ok("the call itself creates/drops nothing (index count unchanged)", before_total == after_total, (before_total, after_total))

# فهرس ناقص لازم يبان — من غير ما نلمس باقي الفهارس.
c = sqlite3.connect(DB)
c.execute("DROP INDEX ix_users_role")
c.commit()
c.close()
st, j = call("GET", "/api/admin/db/indexes", tok=at)
ok("a dropped index shows up in missing", st == 200 and j.get("missing") == ["ix_users_role"], j.get("missing"))
ok("the other five stay in present", j.get("present") == [n for n in EXPECTED if n != "ix_users_role"], j.get("present"))

# الإعدادات ما اتلمستش: النداء التشخيصي ما بيكتبش أي مفتاح.
vals = {k: v for k, v in sqlite3.connect(DB).execute("SELECT key, value FROM settings").fetchall()}
ok("settings table untouched by the diagnostic call", "community_enabled" not in vals or str(vals.get("community_enabled")).lower() in ("0", "false"), vals.get("community_enabled"))

print("== %d checks, %d failed ==" % (N[0], len(F)))
if F:
    print("FAILED:", "; ".join(F))
    raise SystemExit(1)
print("ALL PASSED")
