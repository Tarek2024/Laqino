import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# عدّاد أقسام الصيدلية من السيرفر: بيعدّ كل المنشور مش الصفحة المحمّلة.
# سبب الوجود: الشاشة كانت بتطلب limit=200 عشان تعرف عدّد كل قسم، وده غلط.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8997; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n)
    if not c: raise SystemExit(1)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def setting(k, v): sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
call("POST", "/admin/products/seed-categories", {}, at)
cats = [r[0] for r in sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")]
setting("products_enabled", "1")
t, uid = user("01093000001")
call("POST", "/providers/apply", {"name_ar": "صيدلية العدّاد", "region_id": 3, "address": "شارع"}, t)
call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at)
def offer(title, cat, approve=True):
    st_, r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": 10}, t)
    if "id" not in r: print("OFFER ERR", st_, r, "cat", cat)
    if approve: call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at)
    return r["id"]
offer("كريم مرطب", cats[0]); offer("شامبو اطفال", cats[0]); offer("فيتامين د", cats[1] if len(cats) > 1 else cats[0])
offer("منتج مرفوض", cats[0], approve=False)

st, r = call("GET", f"/medical/pharmacies/{uid}/category-counts?region_id=3")
ok("العدّاد بيرجّع 200", st == 200)
ok("الإجمالي بيعدّ المنشور بس (٣)", r.get("total") == 3)
c0 = [i for i in r["items"] if i["category_id"] == cats[0]][0]
ok("القسم الأول عدده ٢", c0["count"] == 2)
ok("اسم القسم جاي مع العدّاد", bool(c0["name"]))
if len(cats) > 1:
    ok("القسم التاني عدده ١", [i for i in r["items"] if i["category_id"] == cats[1]][0]["count"] == 1)

st, page = call("GET", f"/medical/pharmacies/{uid}?limit=1&region_id=3")
ok("الصفحة بـlimit=1 بترجّع صنف واحد", st == 200 and len(page["items"]) == 1)
ok("لكن total لسه ٣ (العدّاد مش من الصفحة)", page["total"] == 3)

st, off = call("GET", f"/medical/pharmacies/{uid}/category-counts?region_id=3")
setting("products_enabled", "0")
st, off = call("GET", f"/medical/pharmacies/{uid}/category-counts?region_id=3")
ok("المنتجات مطفية: عدّاد فاضي", st == 200 and off == {"items": [], "total": 0})
st, nf = call("GET", "/medical/pharmacies/999999/category-counts")
ok("صيدلية مش موجودة: 404", st == 404)
print("ALL PASS")
