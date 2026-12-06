import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""البحث الشامل /api/search بيدوّر في أصناف المحلات والمطاعم (shop_items): عربي + إنجليزي،
وبنفس فلترة المنطقة والحالة المعتمدة، والأصناف برّه المنطقة ما تظهرش."""
import os, json, threading, tempfile, time, sqlite3, urllib.request, urllib.error, urllib.parse

DB = tempfile.mktemp(prefix="laqino-search-shop-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-search-shop-up-")
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8881), server.H).serve_forever, daemon=True).start(); time.sleep(.4)
B = "http://127.0.0.1:8881"
now = int(time.time())
region = 3


def call(m, p, d=None, t=None):
    r = urllib.request.Request(B + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        return json.loads(urllib.request.urlopen(r).read())
    except urllib.error.HTTPError as e:
        raise SystemExit("%s %s -> %s %s" % (m, p, e.code, e.read().decode()[:400]))


c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
c.execute("INSERT OR IGNORE INTO regions(id,parent_id,level,slug,name_ar,is_active) SELECT 99,parent_id,'markaz','eg-search-shop-99','منطقة تانية',1 FROM regions WHERE id=?", (region,))
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('shops_enabled','1')")
ttype = (c.execute("SELECT id FROM shop_types WHERE is_active=1 ORDER BY id LIMIT 1").fetchone() or [None])[0]
if not ttype:
    ttype = c.execute("INSERT INTO shop_types(slug,name_ar,sort,is_active) VALUES('search-shop','مطعم',1,1)").lastrowid
owner = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES('01099990001','مالك','x','y','customer',?,?)", (region, now)).lastrowid
sid = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
                (owner, ttype, "مطعم الشام", "مطعم الشام", "شارع ١", "01099990001", region, now, now)).lastrowid
sid2 = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
                 (owner, ttype, "مطعم برة", "مطعم برة", "شارع ٢", "01099990002", 99, now, now)).lastrowid
ar_item = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (sid, "ساندويتش فراخ", 45, now, now)).lastrowid
en_item = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (sid, "بيتزا مارجريتا", 120, now, now)).lastrowid
c.execute("UPDATE shop_items SET name_en='Margherita Pizza' WHERE id=?", (en_item,))
far_item = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (sid2, "ساندويتش برة", 50, now, now)).lastrowid
c.execute("UPDATE shop_items SET name_en='Outside Sandwich' WHERE id=?", (far_item,))
gone_item = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,status,created_at,updated_at) VALUES(?,?,?,'deleted',?,?)", (sid, "ساندويتش محذوف", 40, now, now)).lastrowid
c.commit(); c.close()


def items(q):
    return call("GET", "/search?region_id=%d&q=%s" % (region, urllib.parse.quote(q))).get("shop_items", [])


def ids(rows):
    return [x["id"] for x in rows]


ar = items("ساندويتش")
en = items("Pizza")
out_region = items("Outside")
print("ar:", [(x["id"], x["name_ar"], x["shop_name"]) for x in ar])
print("en:", [(x["id"], x["name_ar"], x["name_en"]) for x in en])
print("out:", [(x["id"], x["name_ar"]) for x in out_region])
assert ids(ar) == [ar_item], ar                      # العربي يلاقي صنف المنطقة
assert ids(en) == [en_item], en                      # الإنجليزي يلاقي صنف المنطقة
assert out_region == [], out_region                  # صنف منطقة تانية ما يظهرش
assert gone_item not in ids(ar) + ids(en) + ids(out_region)

# باقي الأقسام زي ما هي: البحث بيرجّع نفس المفاتيح
full = call("GET", "/search?region_id=%d&q=%s" % (region, urllib.parse.quote("ساندويتش")))
assert set(["medicines", "pharmacies", "listings", "specialties", "products"]).issubset(set(full.keys())), full.keys()
print("PASS search includes shop items (ar + en, region-scoped)")
print("TOTAL OK")
