import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# ترقية تكلفة PBKDF2: حساب قديم (200k) بيدخل عادي وبيتعاد تخزين هاشه (600k)، والجديد بيتخزن 600k من الأول
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, hmac, secrets
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8793), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8793"; DB = os.environ["LAQINO_DB"]
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r

LEGACY = getattr(server, "PBKDF2_PW_ITERS_LEGACY", 200_000)
CURRENT = getattr(server, "PBKDF2_PW_ITERS", 200_000)
ok("التكلفة الحالية 600k والقديمة 200k", CURRENT == 600_000 and LEGACY == 200_000)

# حساب "قديم": هاش 200k زي كل الحسابات اللي على البرودكشن
PH, PW = "01099990001", "password1"
sl = secrets.token_hex(16)
q("INSERT INTO users(phone,name,pw_hash,salt,created_at) VALUES(?,?,?,?,?)", PH, "قديم", server.hp(PW, sl, LEGACY), sl, int(time.time()))
before = q("SELECT pw_hash,salt FROM users WHERE phone=?", PH)[0]

# ١) الدخول بالتكلفة القديمة لازم ينجح (مفيش قفل لأي حساب موجود)
st, r = call("POST", "/login", {"phone": PH, "password": PW})
ok("حساب قديم بيدخل عادي (%s)" % st, st == 200 and r.get("token"))
tok = r.get("token")

# ٢) وبعد الدخول بيتعاد تخزين الهاش بالتكلفة الجديدة
after = q("SELECT pw_hash,salt FROM users WHERE phone=?", PH)[0]
ok("الهاش اتغير بعد الدخول", after[0] != before[0])
ok("الملح اتغير كمان", after[1] != before[1])
ok("الهاش الجديد بيتحقق بـ600k", hmac.compare_digest(server.hpw(PW, after[1]), after[0]))
ok("الهاش الجديد مش هاش قديم", not hmac.compare_digest(server.hp(PW, after[1], LEGACY), after[0]))

# ٣) الدخول التاني شغال بعد الترقية (مفيش قفل ولا إعادة ترقية لا نهائية)
before2 = after
st2, r2 = call("POST", "/login", {"phone": PH, "password": PW})
ok("الدخول التاني شغال (%s)" % st2, st2 == 200 and r2.get("token"))
after2 = q("SELECT pw_hash,salt FROM users WHERE phone=?", PH)[0]
ok("مفيش إعادة تخزين تانية لما الهاش أصلاً جديد", after2[0] == before2[0] and after2[1] == before2[1])

# ٤) كلمة مرور غلط ما بتفتحش وما بتغيّرش الهاش
st3, _ = call("POST", "/login", {"phone": PH, "password": "wrongpass1"})
ok("كلمة مرور غلط مرفوضة (%s)" % st3, st3 in (401, 429))
ok("الهاش ما اتغيّرش بكلمة مرور غلط", q("SELECT pw_hash FROM users WHERE phone=?", PH)[0][0] == after2[0])

# ٥) التسجيل الجديد بيتخزن بالتكلفة الحالية من الأول
NP, NPW = "01099990002", "password1"
call("POST", "/register", {"phone": NP, "name": "جديد", "password": NPW})
nh = q("SELECT pw_hash,salt FROM users WHERE phone=?", NP)[0]
ok("حساب جديد هاشه بيتحقق بـ600k", hmac.compare_digest(server.hpw(NPW, nh[1]), nh[0]))
ok("حساب جديد مش متخزن بـ200k", not hmac.compare_digest(server.hp(NPW, nh[1], LEGACY), nh[0]))
st4, _ = call("POST", "/login", {"phone": NP, "password": NPW})
ok("الحساب الجديد بيدخل (%s)" % st4, st4 == 200)

# ٦) تغيير كلمة المرور من داخل الحساب بيخزّن بالتكلفة الحالية
st5, _ = call("POST", "/me/password", {"old_password": PW, "new_password": "newpass123"}, tok)
ok("تغيير كلمة المرور شغال (%s)" % st5, st5 == 200)
ch = q("SELECT pw_hash,salt FROM users WHERE phone=?", PH)[0]
ok("بعد التغيير الهاش بـ600k", hmac.compare_digest(server.hpw("newpass123", ch[1]), ch[0]))
ok("الدخول بكلمة المرور الجديدة شغال", call("POST", "/login", {"phone": PH, "password": "newpass123"})[0] == 200)
print("ALL PASSED")
