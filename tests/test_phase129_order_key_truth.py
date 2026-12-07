import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# مفتاح طلب الصيدلية (product_orders.py) — الحقيقة عند التعارض، والترتيب ما يفرقش.
# العطل اللي التست ده بيحرسه (لقطه مراجع مستقل): العميل بيبعت الطلب، الرد بيضيع، يعدّل كمية ويعيد الإرسال بنفس المفتاح
# ⇒ 409 أعمى ما بيقولش إن الطلب الأول موجود، والتطبيق بيقول «ما اتبعتش» ⇒ العميل بيبعت بإيده تاني = الطلب المكرر
# اللي المفتاح أصلاً موجود عشان يمنعه. وكمان مقارنة الأصناف كانت نصية فالترتيب المختلف كان بيطلّع 409 كاذب.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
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
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z2 = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cuid = user("01298700003"); call("POST", "/me/region", {"region_id": Z2}, cust)
t, uid = user("01298700008"); call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": Z2, "address": "شارع النور"}, t); call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at)
P = {"t": t, "uid": uid}
call("POST", "/admin/products/seed-categories", {}, at)
cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
def offer(title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, P["t"])[1]
    call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at); return r["id"]
o1 = offer("كريم مرطب", 120); o2 = offer("شامبو أطفال", 45.5)
sql("INSERT INTO settings(key,value) VALUES('products_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'")
ADDR = "عمارة 5 شقة 3"
def PO(items, key): return call("POST", f"/medical/pharmacies/{uid}/order", {"items": items, "dropoff_text": ADDR, "request_key": key}, cust)
cnt = lambda: sql("SELECT COUNT(*) FROM product_orders")[0][0]

# ---- 1) نفس الأصناف بترتيب مختلف = نفس الطلب (مافيش 409 كاذب)
A = [{"offer_id": o1, "qty": 2}, {"offer_id": o2, "qty": 1}]
st, r1 = PO(A, "key-order-1")
ok("الطلب الأول اتعمل", st == 201 and r1["status"] == "new")
st, r2 = PO(list(reversed(A)), "key-order-1")
ok("نفس الأصناف بترتيب معاكس = duplicate (مش 409)", st == 200 and r2.get("duplicate") is True and r2["id"] == r1["id"])
ok("مافيش طلب تاني اتعمل", cnt() == 1)

# ---- 2) كمية متغيّرة بنفس المفتاح = 409 صادق بيسمّي الطلب الأول
st, r3 = PO([{"offer_id": o1, "qty": 5}, {"offer_id": o2, "qty": 1}], "key-order-1")
ex = r3.get("existing") or {}
ok("الكمية المتغيّرة بترفض (409) ومش بتتبلع في صمت", st == 409 and r3.get("duplicate") is not True)
ok("الرد بيقول إن الطلب الأول موجود ورقمه", ex.get("id") == r1["id"] and str(r1["id"]) in r3.get("error", ""))
ok("الرد فيه الحالة والإجمالي", ex.get("status") == "new" and ex.get("items_total") == 285.5)
ok("كلام العميل ما فيهوش «مفتاح»", "مفتاح" not in r3.get("error", ""))
ok("مافيش طلب مكرر اتعمل من التعارض", cnt() == 1)
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
