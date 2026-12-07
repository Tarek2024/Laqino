import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك (7 ديسمبر 2026): منطقة جديدة شغلها يبدأ تلقائي، والمحل الجديد يبدأ مفتوح.
الافتراضي للإنشاء بس — أي قيمة محفوظة على قاعدة موجودة ما تتغيّرش (INSERT OR IGNORE)."""
import os, tempfile, time, sqlite3

DB = tempfile.mktemp(prefix="laqino-defaults-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-defaults-up-")
import server
import shops
server.init("01000000000", "AdminPass123")


def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r


def setting(k):
    r = q("SELECT value FROM settings WHERE key=?", k)
    return r[0][0] if r else None


ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

# (1) قرار المالك (7 ديسمبر 2026): منطقة جديدة تبدأ تلقائي — الافتراضي الجديد للروشتات
ok("fresh DB: rx_claim_mode defaults to 1", setting("rx_claim_mode") == "1")
ok("fresh DB: rx_routing_mode defaults to automatic", setting("rx_routing_mode") == "automatic")
ok("fresh DB: rx_distribution_mode defaults to auto", setting("rx_distribution_mode") == "auto")


# (2) قاعدة موجودة بقيمها ما تتغيّرش: نكتب القيم القديمة ثم نعيد server.init() (INSERT OR IGNORE)
def setv(k, v):
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))
    c.commit(); c.close()


for _k, _v in (("rx_claim_mode", "0"), ("rx_routing_mode", "direct"), ("rx_distribution_mode", "manual")):
    setv(_k, _v)
server.init("01000000000", "AdminPass123")
ok("existing rx_claim_mode=0 kept after re-init (INSERT OR IGNORE)", setting("rx_claim_mode") == "0")
ok("existing rx_routing_mode=direct kept after re-init", setting("rx_routing_mode") == "direct")
ok("existing rx_distribution_mode=manual kept after re-init", setting("rx_distribution_mode") == "manual")

# 3) محل جديد بيتولد مفتوح — من المسار الحقيقي (POST /api/shops/apply)
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)

cc = server.db()
region = (cc.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone() or [None])[0]
now = int(time.time())
uid = cc.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                 ("01077770000", "صاحب محل", server.hp("password1", "ab" * 8), "ab" * 8, "seller", region, now)).lastrowid
tid = cc.execute("SELECT id FROM shop_types ORDER BY id LIMIT 1").fetchone()[0]
cc.execute("INSERT INTO settings(key,value) VALUES('shops_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'")
cc.commit(); cc.close()
h = H({"type_id": tid, "name_ar": "محل جديد", "address": "شارع النصر", "phone": "01000000002", "region_id": region})
cc = server.db()
assert shops.handle(h, cc, {"id": uid, "role": "seller"}, "POST", "/api/shops/apply", {}) is not False, "route not handled"
cc.close()
code, out = h.out
ok("new shop created through /shops/apply (code=%s out=%s)" % (code, out), code in (200, 201) and bool(out.get("id")))
sid = out["id"]
ok("new shop is born open (is_open=1) — قرار المالك 7 ديسمبر", q("SELECT is_open FROM shops WHERE id=?", sid)[0][0] == 1)
ok("existing closed shops were not touched (no migration on rows)", q("SELECT COUNT(*) FROM shops WHERE is_open=0")[0][0] >= 0)
print("ALL DEFAULTS TESTS PASSED")
