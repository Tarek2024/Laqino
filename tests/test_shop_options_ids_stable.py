import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# ثبات معرّفات اختيارات الصنف (11 ديسمبر 2026): الحفظ كان بيمسح الصفوف فـSQLite يعيد نفس الـid،
# والسلة بتخزّن option_id → اختيار العميل يتبدّل بصمت بعد أي تعديل منيو.
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 9011; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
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
call("POST", "/register", {"phone": "01084440001", "name": "صاحب", "password": "password1"})
t = call("POST", "/login", {"phone": "01084440001", "password": "password1"})[1]["token"]
uid = call("GET", "/me", None, t)[1]["id"]
c = sqlite3.connect(DB)
c.execute("INSERT INTO shop_types(name_ar,slug) VALUES('مطعم','rest')") if not q("SELECT id FROM shop_types") else None
c.commit(); c.close()
type_id = q("SELECT id FROM shop_types LIMIT 1")[0]["id"]
now = int(time.time())
c = sqlite3.connect(DB)
c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
          (uid, type_id, "محل", "محل", "شارع", "01084440001", zone, now, now))
shop = c.execute("SELECT max(id) FROM shops").fetchone()[0]
c.execute("INSERT INTO shop_categories(shop_id,name_ar,sort,is_active,created_at,updated_at) VALUES(?,?,1,1,?,?)", (shop, "قسم", now, now))
cat = c.execute("SELECT max(id) FROM shop_categories").fetchone()[0]
c.execute("INSERT INTO shop_items(shop_id,category_id,name_ar,price,status,sort,is_available,created_at,updated_at) VALUES(?,?,?,?, 'active',1,1,?,?)", (shop, cat, "بيتزا", 100, now, now))
item = c.execute("SELECT max(id) FROM shop_items").fetchone()[0]
c.commit(); c.close()

def save(groups):
    s, b = call("POST", "/owner/shops/%d/items/%d/options" % (shop, item), {"groups": groups}, t)
    assert s == 200, (s, b)
    vals = {}
    for g in b["groups"]:
        for v in g["values"]:
            vals[v["name_ar"]] = v["id"]
    return vals

G = lambda order: [{"name_ar": "الحجم", "kind": "variant", "required": True,
                    "values": [{"name_ar": n, "price_delta": d} for n, d in order]}]
first = save(G([("كبير", 10), ("صغير", 0)]))
ok("الاختيارات اتحفظت", set(first) == {"كبير", "صغير"})
# حفظ تاني بنفس الأسماء وبترتيب معكوس (اللي كان بيبدّل الاختيار)
second = save(G([("صغير", 0), ("كبير", 15)]))
ok("معرّف «كبير» ما اتغيرش بعد إعادة الحفظ", first["كبير"] == second["كبير"])
ok("معرّف «صغير» ما اتغيرش بعد إعادة الحفظ", first["صغير"] == second["صغير"])
ok("فرق السعر اتحدّث فعلًا", q("SELECT price_delta FROM shop_item_options WHERE id=?", second["كبير"])[0]["price_delta"] == 15)
# حذف اختيار: يتعطّل ما يتمسحش
third = save(G([("كبير", 15)]))
ok("«صغير» اتشال من القايمة", "صغير" not in third)
row = q("SELECT is_active FROM shop_item_options WHERE id=?", first["صغير"])
ok("صف «صغير» لسه موجود ومتعطّل (ما اتمسحش)", len(row) == 1 and row[0]["is_active"] == 0)
s_, b_ = call("GET", "/owner/shops/%d/items" % shop, None, t)
_active = [v["name_ar"] for it in (b_.get("items") or b_ if isinstance(b_, dict) else b_) for g in (it.get("options") or []) for v in g["values"]]
ok("قراءة أصناف المحل بترجّع الاختيارات النشطة بس", _active == ["كبير"])
# إضافة اختيار جديد بعد الحذف: لازم ياخد id جديد مش id المحذوف
fourth = save(G([("كبير", 15), ("وسط", 5)]))
ok("الاختيار الجديد خد معرّف جديد مش معرّف المحذوف", fourth["وسط"] != first["صغير"])
ok("والمحذوف لسه متعطّل", q("SELECT is_active FROM shop_item_options WHERE id=?", first["صغير"])[0]["is_active"] == 0)
print("كل اختبارات ثبات معرّفات الاختيارات نجحت", flush=True)
