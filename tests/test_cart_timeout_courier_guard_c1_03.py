import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# C1-03 (قرار المالك 7 ديسمبر 2026): أول ما مندوب يقبل الطلب، مهلة رد المحل ما تلغيش الطلب خلاص.
# سيناريو 1: مندوب قبل → المحل سكت لحد ما المهلة عدّت → الطلب لسه مفتوح بمندوبه، مفيش إلغاء، مفيش نص «اعتذرت».
# سيناريو 2: مفيش مندوب → المحل سكت → الطلب بيتلغي زي السلوك القديم بالظبط (الرجوع السلوكي ممنوع).
# ملاحظة: الحماية دي موجودة في cart.py (_sweep: hold على courier_id) من كوميت c3f10ab؛ التست ده بيثبتها من بره بالسيناريوهين المطلوبين.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8998; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01090000003"); c1, u1 = user("01090000005"); c2, u2 = user("01090000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
tA, uidA = user("01090000001"); SID = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, tA)[1]["id"]
call("POST", "/admin/shops/%d/review" % SID, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % SID, {}, tA)
ITEM = call("POST", "/owner/shops/%d/items" % SID, {"name_ar": "صنف تجريبي", "price": 20}, tA)[1]["id"]

def mkorder(tok, rk):
    """طلب سلة من محل واحد (محطة واحدة new) ويرجع رقمه."""
    ok("checkout %s created" % rk, call("POST", "/cart/items", {"shop_id": SID, "item_id": ITEM, "qty": 1}, tok)[0] == 200)
    st, o = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 7 شقة 2", "request_key": rk}, tok)
    ok("checkout %s is 201" % rk, st == 201)
    return o["id"]
def age_stop(oid):
    """يرجّع created_at بتاع المحطة ساعة للخلف = المهلة (دقيقة) عدت."""
    sqlv("UPDATE cart_stops SET created_at=created_at-3600 WHERE cart_order_id=?", oid)
def sweep():
    """أي نداء سلة بينفّذ _sweep قبل المعالجة."""
    call("GET", "/cart/orders", None, cust)
def order_row(oid):
    return sqlv("SELECT status,fare_status,items_total,courier_id FROM cart_orders WHERE id=?", oid)[0]
def stop_states(oid):
    return [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)]

call("POST", "/admin/cart", {"stop_reply_minutes": 1}, at)  # مهلة دقيقة واحدة عشان الاختبار يعديها بسرعة

def notif_bodies(oid):
    return [(r[0], (r[1] or "") + " " + (r[2] or "")) for r in sqlv("SELECT kind, title, body FROM notifications WHERE ref_id=? AND ref_type='cart_order'", oid)]

def events(oid):
    return [r[0] for r in sqlv("SELECT event FROM cart_events WHERE cart_order_id=? ORDER BY id", oid)]

# ================= سيناريو 1: مندوب قبل → المهلة ما تلغيش الطلب
O1 = mkorder(cust, "rk-c103-a")
ok("(1) courier accepts before the shop replies", call("POST", f"/cart/courier/{O1}/accept", {}, c1)[1]["fare_status"] == "draft")
shop_notes_before = notif_bodies(O1)
age_stop(O1); sweep(); sweep()  # مرتين: لو فيه أي إعادة محاولة في نفس النداء
row = order_row(O1)
ok("(1) order stays assigned with the same courier (no cancellation)", row[0] == "assigned" and row[3] == u1)
ok("(1) the shop stop is still waiting for the shop, not rejected", stop_states(O1) == ["new"])
ok("(1) items total unchanged (order not zeroed)", row[2] == 20.0)
ok("(1) no cancellation event was written", "cancelled" not in events(O1))
ok("(1) no stop_rejected event was written", "stop_rejected" not in events(O1))
after = notif_bodies(O1)
ok("(1) no «اعتذرت» notification anywhere", not any("اعتذرت" in b for _, b in after))
ok("(1) no cart.cancelled notification", not any(k == "cart.cancelled" for k, _ in after))
ok("(1) the shop notification about the waiting order is untouched", after == shop_notes_before)

# الطلب لسه مفتوح ومندوبه زي ما هو بعد محاولة استلام المحطة.
# ملاحظة مقصودة: استلام المحطة بيفضل مستني قبول المحل — دي حالة السؤال المفتوح عند المالك
# (المحل ساكت والمندوب واقف)، فالتست مابيفترضش سلوك جديد فيها، بس بيثبت إن مفيش إلغاء.
ST1 = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=?", O1)[0][0]
call("POST", f"/cart/courier/{O1}/stops/{ST1}/picked", {}, c1)
ok("(1) after the pickup attempt the order is still assigned to the same courier and not cancelled",
   order_row(O1)[0] == "assigned" and order_row(O1)[3] == u1)
ok("(1) the shop stop is still new — no auto-reject after the timeout", stop_states(O1) == ["new"])

# ================= سيناريو 2: مفيش مندوب → نفس السلوك القديم
O2 = mkorder(cust, "rk-c103-b")
age_stop(O2); sweep()
row2 = order_row(O2)
ok("(2) silent stop with no courier is auto-rejected (old behavior kept)", stop_states(O2) == ["rejected"])
ok("(2) the order is cancelled and zeroed exactly like before", row2[0] == "cancelled" and row2[2] == 0)
ok("(2) a cancellation event is written like before", "cancelled" in events(O2))
ok("(2) the customer still gets the cart.cancelled notification", any(k == "cart.cancelled" for k, _ in notif_bodies(O2)))
print("ALL C1-03 CART TIMEOUT GUARD TESTS PASSED")
