import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""اسم الصنف لمحل/مندوب/صيدلية بالعربي دايمًا (عيب 10 ديسمبر 2026).

السبب الحقيقي: سطر السلة (items_json) كان بيتخزن فيه name = الاسم الإنجليزي لو موجود،
وname_en الخام، ومفيش name_ar خالص. يعني مش لغة التطبيق ولا ترجمة في الويب — الاسم
الإنجليزي نفسه هو اللي متخزّن كـ«name»، فأي واجهة بترسم name بتطلع إنجليزي لصاحب محل مصري.

الاختبار ده بيمشي على مسار الإنتاج الحقيقي:
1. صنف باسم عربي وإنجليزي → يتحط في السلة → المحل يقرا محطاته: لازم يلاقي name_ar عربي،
   وname_en محفوظ، وname نفسه زي ما هو (شاشة العميل ما اتغيرتش).
2. طلب قديم (اتخزنت سطوره قبل الإصلاح، مفيش name_ar) → المحل برضه يلاقي name_ar،
   من غير أي كتابة على الطلب القديم.
3. الملف اللي السيرفر بيوزّعه فعلًا (/js/shop.js) بيرسم العربي أول والاسم اللي العميل
   شافه بعده بخط أصغر.
"""
import os, sys, json, sqlite3, tempfile, threading, time, socket, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
from testutil import seed_zones

server.init("01000000000", "AdminPass123")
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)
DB = os.environ["LAQINO_DB"]
F = []
RESULTS = []

AR = "فول وفلافل"
EN = "Foul and falafel sandwich"


def call(m, p, d=None, t=None):
    r = urllib.request.Request(
        BASE + "/api" + p,
        json.dumps(d).encode() if d is not None else None,
        {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})},
        method=m,
    )
    try:
        with urllib.request.urlopen(r, timeout=20) as x:
            return x.status, json.loads(x.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        body = e.read().decode()
        try:
            return e.code, json.loads(body or "{}")
        except Exception:
            return e.code, {"raw": body[:200]}


def raw_get(path):
    try:
        with urllib.request.urlopen(BASE + path, timeout=20) as x:
            return x.status, x.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c:
        F.append(n)


def user(ph, region=3):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": region}, t)
    return t


def sql(q, a=()):
    c = sqlite3.connect(DB)
    r = c.execute(q, a).fetchall()
    c.commit()
    c.close()
    return r


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)

own = user("01077770001")
sid = call(
    "POST",
    "/shops/apply",
    {"type_id": 1, "name_ar": "مطعم الفول", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2},
    own,
)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, own)
st, item_body = call(
    "POST",
    "/owner/shops/%d/items" % sid,
    {"name_ar": AR, "name_en": EN, "price": 20},
    own,
)
ok("shop item created with an Arabic and an English name", st in (200, 201) and item_body.get("id"), (st, item_body))
item = item_body["id"]

cust = user("01077770002")
st, add_body = call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 2}, cust)
ok("customer added the item to the cart", st == 200, (st, add_body))
st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-name-1"}, cust)
ok("customer checked out so a real cart stop exists", st in (200, 201), (st, co))
new_oid = co.get("id") if isinstance(co, dict) else None

st, stops = call("GET", "/cart/shop/%d/stops" % sid, None, own)
ok("shop reads its cart stops", st == 200 and isinstance(stops, list) and stops, (st, stops))
line = (stops[0]["items"] or [{}])[0] if stops else {}
ok("item line carries the Arabic name (name_ar)", line.get("name_ar") == AR, line)
ok("item line keeps the customer's English name (name_en)", line.get("name_en") == EN, line)
ok(
    "name itself is unchanged so the customer screen is untouched",
    line.get("name") == EN,
    line,
)

print("--- طلب قديم: سطور متخزنة قبل الإصلاح (مفيش name_ar) ---", flush=True)
now = int(time.time())
cid = sql("SELECT id FROM users WHERE phone='01077770002'")[0][0]
sql(
    "INSERT INTO cart_orders(customer_id,region_id,dropoff_text,items_total,status,delivery_code,search_started_at,created_at,updated_at)"
    " VALUES(?,?,'عنوان قديم',40,'searching','1234',?,?,?)",
    (cid, 3, now, now, now),
)
old_oid = sql("SELECT MAX(id) FROM cart_orders")[0][0]
old_items = json.dumps([{"id": item, "name": EN, "name_en": EN, "price": 20, "qty": 2}])
sql(
    "INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,stop_status,created_at)"
    " VALUES(?,1,'shop',?,?,40,'new',?)",
    (old_oid, sid, old_items, now),
)
st, stops2 = call("GET", "/cart/shop/%d/stops" % sid, None, own)
old_row = [x for x in (stops2 or []) if x.get("order_id") == old_oid]
ok("old order still shows in the shop panel", st == 200 and len(old_row) == 1, (st, len(old_row)))
old_line = (old_row[0]["items"] or [{}])[0] if old_row else {}
ok("old order line gets the Arabic name at read time", old_line.get("name_ar") == AR, old_line)
ok("old order line keeps the customer's English name", old_line.get("name_en") == EN, old_line)
ok(
    "nothing was written back on the old order row",
    sql("SELECT items_json FROM cart_stops WHERE cart_order_id=?", (old_oid,))[0][0] == old_items,
)

print("--- نفس الحقل في مسار المندوب/الإدارة ---", flush=True)
st, ov = call("GET", "/cart/orders/%d" % old_oid, None, cust)
ok("cart order view is readable", st == 200, st)
ov_items = []
for sp in (ov.get("stops") if isinstance(ov, dict) else []) or []:
    if sp.get("stop_type") == "shop":
        ov_items = sp.get("items") or []
        break
ok("shared order view (courier/admin/pharmacy) carries the Arabic name too", ov_items and ov_items[0].get("name_ar") == AR, ov_items[:1])

print("--- الملف اللي السيرفر بيوزّعه فعلًا ---", flush=True)
st, shopjs = raw_get("/js/shop.js")
ok("served /js/shop.js is reachable", st == 200, st)
ok("cart card draws the Arabic name first", "i.name_ar||i.name" in shopjs)
ok("and shows the customer's name smaller under it", "cust-name" in shopjs)

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F:
        print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
