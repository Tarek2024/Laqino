import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# حماية من حلقة accept/release في السلة (cart.py): نفس المندوب ما يقبلش نفس الطلب تاني خلال RELEASE_COOLDOWN ثانية
# بعد ما يتخلى عنه، وإشعار «مندوب قبل طلبك» يتبعت مرة واحدة لكل (طلب، مندوب) بدل كل قبول.
# ده اللي كان بيغرق العميل بإشعارات متكررة كل 18 ثانية على laqino-test.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, cart
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8993; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if n else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/cart", {"enabled": True}, at); call("POST", "/admin/shops-settings", {"enabled": True}, at)
cust, cid = user("01092000003"); cr_tok, cr_uid = user("01092000005")
apply_docs(call, cr_tok); call("POST", f"/admin/couriers/{cr_uid}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFCOOL1"}, cr_tok)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, cr_tok)
st, uid1 = user("01092000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الحماية", "address": "شارع 9", "phone": "01012340000", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
s, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 7 شقة 2"}, cust); assert s == 201, co
oid = co["id"]
notifs = lambda: sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='cart.accepted'", cid)[0][0]

# ---- 1) أول قبول: 200 + إشعار واحد
ok("أول قبول للمندوب نجح", call("POST", f"/cart/courier/{oid}/accept", None, cr_tok)[0] == 200)
ok("وإشعار cart.accepted اتبعت مرة واحدة", notifs() == 1)

# ---- 2) تخلّي ثم قبول فوري: مرفوض (حلقة accept/release)
ok("التخلي عن الطلب نجح", call("POST", f"/cart/courier/{oid}/release", None, cr_tok)[0] == 200)
st2, body = call("POST", f"/cart/courier/{oid}/accept", None, cr_tok)
ok("قبول تاني فورًا بعد التخلي مرفوض 429", st2 == 429)
ok("ورسالة الرفض بتقولها صريح", "قبل لحظات" in (body.get("error") or ""))
ok("وإشعار تاني ما اتبعتش", notifs() == 1)
ok("والطلب رجع searching زي ما هو", sql("SELECT status FROM cart_orders WHERE id=?", oid)[0][0] == "searching")

# ---- 3) بعد ما المهلة تعدّي (بنأخّر حدث التخلي ساعة): القبول يرجع يشتغل، والإشعار لسه مرة واحدة
sql("UPDATE cart_events SET at=at-3600 WHERE cart_order_id=? AND actor_id=? AND event='released'", oid, cr_uid)
ok("بعد انتهاء المهلة القبول رجع 200", call("POST", f"/cart/courier/{oid}/accept", None, cr_tok)[0] == 200)
ok("وإشعار cart.accepted لسه مرة واحدة بس (مش لكل قبول)", notifs() == 1)
ok("وفيه قبولين مسجّلين في الأحداث", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND actor_id=? AND event='accepted'", oid, cr_uid)[0][0] == 2)

# ---- 4) مندوب تاني مش متأثر بالحماية (الحماية لكل مندوب على حدة)
ok("الطلب اتحرر من المندوب الأول", call("POST", f"/cart/courier/{oid}/release", None, cr_tok)[0] == 200)
cr2_tok, cr2_uid = user("01092000006")
apply_docs(call, cr2_tok); call("POST", f"/admin/couriers/{cr2_uid}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFCOOL2"}, cr2_tok)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, cr2_tok)
ok("مندوب تاني يقدر يقبل فورًا (الحماية مش على الطلب نفسه)", call("POST", f"/cart/courier/{oid}/accept", None, cr2_tok)[0] == 200)
ok("وإشعار العميل اتبعت للمندوب الجديد (مرة لكل مندوب)", notifs() == 2)

print("كل اختبارات حماية قبول السلة نجحت")
