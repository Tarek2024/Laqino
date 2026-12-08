# -*- coding: utf-8 -*-
"""تسريب النطاق في البحث الشامل وتوزيع الروشتات (عطل 2026-12-08).

العطل: domains/gsearch._related كانت نسخة مكرّرة من شجرة المناطق بتضم صف الدولة (الجذر)،
فصيدلية مسجّلة على «مصر» كانت تظهر لأي عميل في أي محافظة، في /api/search وفي مرشحي توزيع الروشتة.

القاعدة (region_scope.scope): المنطقة + فروعها + أسلافها حتى المحافظة، وصف الدولة مستثنى.

التست بيفشل على الكود القديم وبينجح على المصلَّح:
  - صيدلية على صف الدولة متظهرش في بحث عميل في مركز.
  - صيدلية نفس المركز تظهر.
  - صيدلية محافظة تانية متظهرش.
  - مرشحي توزيع الروشتة نفس الحكم.
  - التوجيه المباشر: صيدلية في النطاق والتوزيع مقفول تفضل مرشح (مفيش تغيير سلوك).
  - لوحة التبادل: مطابقة المنطقة بالحرف (إعلان المحافظة التانية متظهرش).
"""
import os, sys, json, time, socket, sqlite3, tempfile, threading, urllib.request, urllib.error, urllib.parse

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
_s = socket.socket(); _s.bind(("127.0.0.1", 0)); PORT = _s.getsockname()[1]; _s.close()
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
B = "http://127.0.0.1:%d" % PORT
DB = os.environ["LAQINO_DB"]
NOW = int(time.time())


def call(m, p, d=None, t=None):
    r = urllib.request.Request(B + "/api" + urllib.parse.quote(p, safe="/?=&"), json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def ok(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + (("   << " + str(extra)) if not cond else ""))
    if not cond: sys.exit(1)


def db():
    c = sqlite3.connect(DB, timeout=10); c.row_factory = sqlite3.Row; return c


def ins(q, *a):
    c = db(); cur = c.execute(q, a); c.commit(); i = cur.lastrowid; c.close(); return i


def region(parent, level, name, slug):
    return ins("INSERT INTO regions(parent_id,level,slug,name_ar,is_active,sort) VALUES(?,?,?,?,1,0)", parent, level, slug, name)


def setting(k, v):
    ins("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, str(v))


def user(phone, role, rid, name):
    import hashlib, secrets
    salt = secrets.token_hex(8)
    return ins("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
               phone, name, server.hp("password1", salt), salt, role, rid, NOW)


def tok(uid):
    import hashlib, secrets
    t = secrets.token_hex(16)
    ins("INSERT INTO sessions(token_hash,user_id,expires) VALUES(?,?,?)", hashlib.sha256(t.encode()).hexdigest(), uid, NOW + 86400)
    return t


def pharmacy(phone, name, rid, dist=1, open_=1):
    uid = user(phone, "medical_provider", rid, name)
    ins("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled,is_open) VALUES(?,?,'pharmacy',?,?,'approved',?,?,?)",
        uid, name, rid, "شارع " + name, NOW, dist, open_)
    return uid


# ---------- شجرة: دولة → محافظة أ → مركز أ → حي أ | محافظة ب → مركز ب
country = 1  # صف الدولة الحقيقي هو الجذر (region_id=1)
gov_a = region(1, "governorate", "محافظة أ", "t-gov-a")
cen_a = region(gov_a, "markaz", "مركز أ", "t-cen-a")
zone_a = region(cen_a, "zone", "حي أ", "t-zone-a")
gov_b = region(1, "governorate", "محافظة ب", "t-gov-b")
cen_b = region(gov_b, "markaz", "مركز ب", "t-cen-b")
# نتأكد إن الجذر مستواه country فعلًا
c = db(); c.execute("UPDATE regions SET level='country' WHERE id=1"); c.commit(); c.close()

setting("shops_enabled", "1")
setting("rx_distribution_mode", "auto"); setting("rx_claim_mode", "1")
setting("rx_distribution_regions", "[%d]" % cen_a)

p_country = pharmacy("01097710001", "صيدلية صف مصر", country)
p_same = pharmacy("01097710002", "صيدلية مركز أ", cen_a)
p_zone = pharmacy("01097710003", "صيدلية حي أ", zone_a)
p_other = pharmacy("01097710004", "صيدلية مركز ب", cen_b)

cust = user("01098810001", "customer", cen_a, "عميل مركز أ")
t = tok(cust)

# ---------- 1) البحث الشامل
st, r = call("GET", "/search?q=صيدلية&region_id=%d" % cen_a, None, t)
names = [x.get("name_ar") for x in (r.get("pharmacies") or [])] if isinstance(r, dict) else []
ok("صيدلية على صف الدولة مش ظاهرة في بحث المركز", "صيدلية صف مصر" not in names, names)
ok("صيدلية محافظة تانية مش ظاهرة في بحث المركز", "صيدلية مركز ب" not in names, names)
ok("صيدلية نفس المركز ظاهرة في البحث", "صيدلية مركز أ" in names, names)
ok("صيدلية الحي اللي تحت المركز ظاهرة في البحث", "صيدلية حي أ" in names, names)

# ---------- 2) مرشحي توزيع الروشتة
fid = ins("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", cust, "rx.png", "image/png", 10, NOW)
rxid = ins("INSERT INTO prescriptions(customer_id,file_id,region_id,status,created_at) VALUES(?,?,?,'pending',?)", cust, fid, cen_a, NOW)
cands = set(int(x) for x in server.rx._claim_candidates(server.db(), rxid))
ok("مرشحي الروشتة: صيدلية صف الدولة مش مرشحة", p_country not in cands, cands)
ok("مرشحي الروشتة: صيدلية محافظة تانية مش مرشحة", p_other not in cands, cands)
ok("مرشحي الروشتة: صيدلية النطاق مرشحة", p_same in cands, cands)

# ---------- 3) التوجيه المباشر: التوزيع المقفول مش سبب للاستبعاد (سلوك قائم)
p_nodist = pharmacy("01097710005", "صيدلية بلا توزيع", cen_a, dist=0, open_=0)
setting("rx_distribution_mode", "manual"); setting("rx_claim_mode", "0")
setting("rx_routing_mode", "direct"); setting("rx_direct_provider_id", str(p_nodist))
direct = server.rx._claim_candidates(server.db(), rxid)
ok("التوجيه المباشر: صيدلية في النطاق والتوزيع مقفول تفضل مرشحة (مفيش تغيير سلوك)", p_nodist in direct, direct)
setting("rx_routing_mode", "automatic")

# ---------- 4) لوحة التبادل: مطابقة المنطقة بالحرف
def provider(phone, name, rid):
    uid = user(phone, "seller", rid, "مالك " + name)
    ins("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled,is_open) VALUES(?,?,'pharmacy',?,?,'approved',?,1,1)",
        uid, name, rid, "شارع", NOW)
    return uid

pv = provider("01096010001", "صيدلية اللوحة", cen_a)
ins("INSERT INTO exchange_deals(provider_id,title,details,qty,expiry_date,orig_price,price,status,created_at,updated_at) VALUES(?,?,?,1,?,100,80,'approved',?,?)",
    pv, "صنف قريب", "تفاصيل", (time.strftime("%Y-%m-%d", time.localtime(NOW + 86400 * 40))), NOW, NOW)
pv2 = provider("01096010002", "صيدلية محافظة أ", gov_a)
ins("INSERT INTO exchange_deals(provider_id,title,details,qty,expiry_date,orig_price,price,status,created_at,updated_at) VALUES(?,?,?,1,?,100,80,'approved',?,?)",
    pv2, "صنف في المحافظة", "تفاصيل", (time.strftime("%Y-%m-%d", time.localtime(NOW + 86400 * 40))), NOW, NOW)
tp = tok(pv)
st, r = call("GET", "/provider/exchange", None, tp)
titles = [x.get("title") for x in (r.get("items") if isinstance(r, dict) else r) or []]
ok("لوحة التبادل بترجّع إعلان نفس المنطقة", "صنف قريب" in titles, titles)
ok("لوحة التبادل ما بتتوسّعش للمحافظة (مطابقة بالحرف)", "صنف في المحافظة" not in titles, titles)

print("ALL PASSED")
