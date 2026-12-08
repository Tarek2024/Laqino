import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""توكن الجهاز لأكتر من حساب (additive): حسابين على نفس الموبايل بياخدوا إشعاراتهم،
وlogout حساب واحد مبيقفلش التاني، والجدول القديم fcm_tokens لسه شغال."""
import json, os, sys, tempfile, time, sqlite3
DB = tempfile.mktemp(prefix="laqino-fcmmulti-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-fcmmulti-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_FCM_ALLOW_ANY"] = "1"
_sa_path = tempfile.mktemp(suffix=".json")
open(_sa_path, "w").write(json.dumps({"client_email": "a@b.example", "private_key": "k", "project_id": "p", "token_uri": "https://oauth2.googleapis.com/token"}))
os.environ["LAQINO_FCM_SERVICE_ACCOUNT"] = _sa_path
import server, fcm
server.init("01000000000", "AdminPass123")
now = int(time.time())
c = server.boot_db()
def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n, flush=True)
    if not cond: sys.exit(1)
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)
def call(user, method, path, body=None):
    c.commit()
    cc = server.db()
    try:
        h = H(body); handled = fcm.handle(h, cc, user, method, path, {})
        assert handled, path
        return h.out
    finally: cc.close()
region = int(c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()["id"])
def add_user(phone, name, role="customer"):
    salt = "ab" * 8
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)", (phone, name, server.hp("password1", salt), salt, role, region, now)).lastrowid
cust = add_user("01090880001", "عميل")
pharm = add_user("01090880002", "صيدلية", "medical_provider")
CUST = {"id": cust, "role": "customer"}; PHARM = {"id": pharm, "role": "medical_provider"}
TOK = "d" * 152  # توكن جهاز واحد مشترك

# ---------- (5) حسابين على نفس التوكن ----------
c.execute("UPDATE settings SET value='1' WHERE key='k'")  # no-op يثبت إن القاعدة شغالة
c.commit()
st1, r1 = call(CUST, "POST", "/api/fcm/register", {"token": TOK})
st2, r2 = call(PHARM, "POST", "/api/fcm/register", {"token": TOK})
ok("الحسابين سجّلوا نفس التوكن (%s/%s)" % (st1, st2), st1 == 200 and st2 == 200)
c.commit()
ok("التوكن موجود للحسابين في الجدول الجديد", c.execute("SELECT COUNT(*) FROM fcm_tokens_user WHERE token=? AND user_id IN (?,?)", (TOK, cust, pharm)).fetchone()[0] == 2)
ok("has_tokens صحيح للحسابين", fcm.has_tokens(c, cust) and fcm.has_tokens(c, pharm))
ok("tokens_of بيرجع نفس التوكن للحسابين", fcm.tokens_of(c, cust) == [TOK] and fcm.tokens_of(c, pharm) == [TOK])

sent = []
orig = fcm.send_one
def fake_send_one(sa, token, kind, ttl, target=None, oid=None, oid_kind=None, timeout=10):
    sent.append((token, kind)); return 200, False
fcm.service_account = lambda: {"project_id": "p"}
fcm.send_one = fake_send_one
try:
    n1 = fcm.send(c, [cust], 60, kind="medical", target="/pharmacy.html", oid=5, oid_kind="prescription")
    n2 = fcm.send(c, [pharm], 60, kind="medical", target="/pharmacy.html", oid=5, oid_kind="prescription")
finally:
    fcm.send_one = orig
ok("العميل بياخد إشعاره على نفس التوكن (%d)" % n1, n1 == 1)
ok("الصيدلية بتاخد إشعارها على نفس التوكن (%d)" % n2, n2 == 1)
ok("الإرسال لكل واحد مرة واحدة", sent == [(TOK, "medical"), (TOK, "medical")])

# ---------- (3) logout حساب واحد ----------
st3, _ = call(CUST, "POST", "/api/fcm/unregister", {"token": TOK})
c.commit()
ok("logout العميل نجح", st3 == 200)
ok("توكن العميل اتشال", not c.execute("SELECT 1 FROM fcm_tokens_user WHERE user_id=? AND token=?", (cust, TOK)).fetchone())
ok("توكن الصيدلية لسه موجود (logout مايقفلش التاني)", bool(c.execute("SELECT 1 FROM fcm_tokens_user WHERE user_id=? AND token=?", (pharm, TOK)).fetchone()))
ok("الصيدلية لسه بتستقبل", fcm.has_tokens(c, pharm) and not fcm.has_tokens(c, cust))

# ---------- توكن ميت يتحذف للحساب صاحبه بس ----------
fcm.service_account = lambda: {"project_id": "p"}
fcm.send_one = lambda sa, token, kind, ttl, target=None, oid=None, oid_kind=None, timeout=10: (404, True)
try:
    fcm.send(c, [pharm], 60, kind="chat")
finally:
    fcm.send_one = orig
ok("التوكن الميت اتحذف للصيدلية", not c.execute("SELECT 1 FROM fcm_tokens_user WHERE user_id=? AND token=?", (pharm, TOK)).fetchone())

# ---------- توافق خلفي: الجدول القديم لسه يشتغل ----------
c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES(?,?, 'android',?,?)", ("e" * 152, cust, now, now)); c.commit()
ok("توكن في الجدول القديم بس لسه بيوصل", fcm.tokens_of(c, cust) == ["e" * 152])
sent.clear(); fcm.service_account = lambda: {"project_id": "p"}; fcm.send_one = fake_send_one
try: n3 = fcm.send(c, [cust], 60, kind="chat")
finally: fcm.send_one = orig
ok("الإرسال بيغطي الجدولين (%d)" % n3, n3 == 1)
# ترحيل: التعبئة الأولية من القديم للجديد
fcm.install(c); c.commit()
ok("install بيعبّي الجدول الجديد من القديم (idempotent)", bool(c.execute("SELECT 1 FROM fcm_tokens_user WHERE user_id=? AND token=?", (cust, "e" * 152)).fetchone()))
print("كل اختبارات التوكن متعدد الحسابات نجحت", flush=True)
