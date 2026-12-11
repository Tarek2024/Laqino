import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# حذف الحساب (11 ديسمبر 2026): آخر موقع GPS للمندوب وتوكنات الإشعارات وحجوزات الروشتات لازم تروح مع الحساب،
# وفشل خطوة ما ينفعش يتبلع في السكوت ويقول للمستخدم «تم».
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
import domains.account as account
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 9012; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def q(sql, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r

zone = q("SELECT id FROM regions LIMIT 1")[0]["id"]
call("POST", "/register", {"phone": "01085550001", "name": "مندوب", "password": "password1"})
t = call("POST", "/login", {"phone": "01085550001", "password": "password1"})[1]["token"]
uid = call("GET", "/me", None, t)[1]["id"]
now = int(time.time())
c = sqlite3.connect(DB)
c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'approved',?,1,?)", (uid, zone, now))
c.execute("INSERT INTO courier_locations(courier_id,lat,lng,updated_at) VALUES(?,30.1,31.2,?)", (uid, now))
c.execute("INSERT INTO fcm_tokens_user(user_id,token,platform,created_at,updated_at) VALUES(?,'tok-abc','android',?,?)", (uid, now, now))
c.execute("INSERT INTO fcm_tokens(token,user_id,created_at,updated_at) VALUES('tok-old',?,?,?)", (uid, now, now))
c.execute("INSERT INTO prescriptions(customer_id,status,region_id,created_at) VALUES(?, 'pending', ?, ?)", (uid, zone, now))
rxid = c.execute("SELECT max(id) FROM prescriptions").fetchone()[0]
c.execute("INSERT INTO rx_reservations(prescription_id,provider_id,status,created_at,expires_at) VALUES(?,?,'active',?,?)", (rxid, uid, now, now + 600))
c.commit(); c.close()
ok("البيانات اتحضّرت قبل الحذف",
   len(q("SELECT 1 FROM courier_locations WHERE courier_id=?", uid)) == 1 and
   len(q("SELECT 1 FROM fcm_tokens_user WHERE user_id=?", uid)) == 1 and
   len(q("SELECT 1 FROM fcm_tokens WHERE user_id=?", uid)) == 1 and
   len(q("SELECT 1 FROM rx_reservations WHERE provider_id=?", uid)) == 1)

s, b = call("POST", "/me/delete", {"password": "password1"}, t)
ok("الحذف نجح", s == 200)
ok("آخر موقع GPS اتمسح", len(q("SELECT 1 FROM courier_locations WHERE courier_id=?", uid)) == 0)
ok("توكن الإشعارات الجديد اتمسح", len(q("SELECT 1 FROM fcm_tokens_user WHERE user_id=?", uid)) == 0)
ok("توكن الإشعارات القديم اتمسح", len(q("SELECT 1 FROM fcm_tokens WHERE user_id=?", uid)) == 0)
ok("حجز الروشتة اتمسح", len(q("SELECT 1 FROM rx_reservations WHERE provider_id=?", uid)) == 0)
ok("الحساب نفسه مخفي الهوية", q("SELECT name FROM users WHERE id=?", uid)[0]["name"] == account.DELETED_NAME)

# فشل حقيقي ما ينفعش يتبلع
class _Cur:
    def __init__(self, msg): self.msg = msg
    def execute(self, *a, **k): raise sqlite3.OperationalError(self.msg)
ok("خطأ «جدول مش موجود» بيتخطى (قاعدة قديمة)", account._x(_Cur("no such table: x"), "SELECT 1") is None)
try:
    account._x(_Cur("database is locked"), "SELECT 1"); ok("خطأ قفل القاعدة لازم يطلع", False)
except sqlite3.OperationalError:
    ok("خطأ قفل القاعدة بيطلع للأعلى مش بيتبلع", True)
print("كل اختبارات حذف الحساب نجحت", flush=True)
