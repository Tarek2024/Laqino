import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# جرد مسارات إيقاظ المندوب: كل مدخل بيولّد إيقاظ لازم يحمل رقم الطلب ونوعه (oid/oid_kind=delivery)،
# وإلا التطبيق بيفتح تاب «متاح» العام بدل الطلب. مسار واحد لكل مصدر في السيرفر:
#   1) طلب توصيل مباشر (اطلب دليفري)   2) إعادة إسناد من الإدارة   3) إعادة بحث (retry)
#   4) تحرير الطلب من المندوب           5) استئناف البحث بعد restart   6) انتهاء نافذة البحث
#   7) طلب متجر/مطعم                     8) طلب توصيل من صيدلية (روشتة) — تحقق بنيوي على نقطة النداء
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8891), server.H).serve_forever, daemon=True).start()
DB = server.DB
def call(m, p, d=None, t=None):
    r = urllib.request.Request("http://127.0.0.1:8891/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
FAILS = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n)
    if not c: FAILS.append(n)
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
def user(ph, nm="u"):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

# سجّلنا كل إيقاظ خارجي بدل ما نبعته فعلًا: الوحدة اللي بنختبرها هي بيانات الإيقاظ.
CALLS = []
server._push_to_users = lambda c, uids, ttl, **kw: (CALLS.append(dict(uids=list(uids), **kw)) or 0)
def wakes(oid):
    return [x for x in CALLS if x.get("oid") == oid]
def payload_ok(oid, tmo=3.0):
    # الإيقاظ بيتبعت من ثريد تاني بعد الرد — بنستنى شوية بدل ما نقرأ مرة واحدة (كان بيطلع FAIL متقطّع)
    t0 = time.time()
    while time.time() - t0 < tmo:
        w = wakes(oid)
        if w and all(x.get("oid_kind") == "delivery" for x in w): return True
        time.sleep(0.05)
    return False

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = [r["id"] for r in call("GET", "/regions?parent_id=3")[1]]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
# إيقاظ واحد لكل طلب (بدون حلقة تكرار) — التست بيراقب الحمولة مش التوقيت.
call("POST", "/admin/settings", {"push_repeat_secs": 0}, at)
cust, cid = user("01080000001", "عميل")
cr, cri = user("01080000002", "مندوب")
apply_docs(call, cr)
call("POST", f"/admin/couriers/{cri}/review", {"status": "approved"}, at)
q("UPDATE couriers SET region_id=3 WHERE user_id=?", cri)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "RCOURIER"}, cr)
tp = [x for x in call("GET", "/admin/topups", None, at)[1] if x["transfer_ref"] == "RCOURIER"][0]["id"]
call("POST", f"/admin/topups/{tp}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, cr)
# جهاز مسجّل للمندوب + متاح: شروط push_targets الحقيقية (النداء نفسه متبدَّل بسجّل).
q("INSERT OR IGNORE INTO push_subs(endpoint,user_id,created_at) VALUES(?,?,?)",
  "https://fcm.googleapis.com/fcm/send/device", cri, int(time.time()))
q("UPDATE couriers SET is_available=1, region_id=3 WHERE user_id=?", cri)

def new_delivery_order():
    st, b = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "من المحل", "dropoff_text": "عمارة 5"}, cust)
    assert st == 201, (st, b)
    return b["id"]

# ---- 1) طلب توصيل مباشر (اطلب دليفري)
o1 = new_delivery_order()
time.sleep(0.4)
ok("1) طلب دليفري مباشر: الإيقاظ بيحمل رقم الطلب ونوعه", payload_ok(o1))

# ---- 2) إعادة إسناد من الإدارة (بحث جديد)
before = len(wakes(o1))
call("POST", f"/courier/orders/{o1}/accept", {}, cr)  # إعادة الإسناد بتشتغل على طلب مُسنَد بس
st, _ = call("POST", f"/admin/orders/{o1}/reassign", {}, at)
time.sleep(0.4)
ok("2) إعادة إسناد: إيقاظ جديد بنفس رقم الطلب", st == 200 and len(wakes(o1)) > before and payload_ok(o1))

# ---- 3) إعادة بحث من العميل (retry)
before = len(wakes(o1))
st, _ = call("POST", f"/delivery/orders/{o1}/retry", {}, cust)
time.sleep(0.4)
ok("3) إعادة بحث: إيقاظ جديد بنفس رقم الطلب", st == 200 and len(wakes(o1)) > before and payload_ok(o1))

# ---- 4) تحرير الطلب من المندوب
st, _ = call("POST", f"/courier/orders/{o1}/accept", {}, cr)
before = len(wakes(o1))
st2, b2 = call("POST", f"/courier/orders/{o1}/release", {}, cr)
time.sleep(0.4)
ok("4) تحرير الطلب من المندوب: إيقاظ جديد بنفس رقم الطلب",
   st == 200 and st2 == 200 and len(wakes(o1)) > before and payload_ok(o1))

# ---- 5) استئناف البحث بعد restart (push_resume)
o5 = new_delivery_order()
q("UPDATE delivery_orders SET status='searching', courier_id=NULL, search_started_at=? WHERE id=?", int(time.time()), o5)
CALLS.clear()
resumed = server.push_resume()
time.sleep(0.5)
ok("5) استئناف بعد restart: الطلب المعلّق اترجع وإيقاظه بيحمل رقمه",
   o5 in resumed and payload_ok(o5))

# ---- 6) انتهاء نافذة البحث: إلغاء + إشعار عميل، ومفيش إيقاظ مندوب لطلب ملغي
o6 = new_delivery_order()
q("UPDATE delivery_orders SET status='searching', courier_id=NULL, search_started_at=? WHERE id=?", int(time.time()) - 3600, o6)
server.expire_stuck_searches(oid=o6)
ok("6) انتهاء النافذة: الطلب اتلغى", q("SELECT status FROM delivery_orders WHERE id=?", o6)[0][0] == "cancelled")
ok("6) انتهاء النافذة: العميل اتبعتله إشعار", q("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_id=?", cid, o6)[0][0] >= 1)
# حتمية: حلقة الإرسال المتكرر (كل 5 ثواني) ممكن تكون بدأت جولة قبل الإلغاء وتسجّل إيقاظًا بعد المسح.
# نوقف الحلقة للطلب، نستنى جولة كاملة (6 ثواني > PUSH_MIN_GAP=5)، نمسح، وبعدين نتأكد إن مفيش جديد.
server.push_stop_order(o6)
time.sleep(6)
CALLS.clear()
time.sleep(5.5)  # دورة كاملة كمان بعد ما الحلقة اتوقفت: لو رجعت تشتغل، الإيقاظ هيبان
ok("6) انتهاء النافذة: مفيش إيقاظ مندوب على طلب ملغي", wakes(o6) == [])

# ---- 7) طلب متجر/مطعم (المطعم نوع محل 1): نفس مسار push_new_order
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 2}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
own, ownid = user("01080000003", "صاحب المطعم")
sh = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الجرد", "address": "شارع النصر",
                                   "phone": "01012345678", "region_id": Z[0]}, own)[1]["id"]
call("POST", f"/admin/shops/{sh}/review", {"status": "approved"}, at)
call("POST", f"/owner/shops/{sh}/open", {}, own)
it = call("POST", f"/owner/shops/{sh}/items", {"name_ar": "كشري", "price": 35.5}, own)[1]["id"]
q("UPDATE shops SET delivery_enabled=1")
st, b7 = call("POST", f"/shops/{sh}/order", {"items": [{"item_id": it, "qty": 2}], "dropoff_text": "عمارة 5"}, cust)
time.sleep(0.5)
o7 = b7.get("id") if isinstance(b7, dict) else None
ok("7) طلب مطعم: الإيقاظ بيحمل رقم الطلب ونوعه", st == 201 and o7 is not None and payload_ok(o7))

# ---- 8) طلب توصيل من صيدلية (روشتة): نقطة النداء نفسها push_new_order
ok("8) توصيل الروشتة (provider_delivery) بيعدّي من push_new_order",
   server.provider_delivery._H.get("push") is server.push_new_order)
ok("8) توصيل المتجر (shop_delivery) بيعدّي من push_new_order",
   server.shop_delivery._H.get("push") is server.push_new_order)

# 8b) نفس المسار بالكامل بالبيانات: العميل يطلب توصيل روشتة من رد صيدلية معتمد.
call("POST", "/admin/provider-delivery", {"enabled": True, "commission": 2}, at)
call("POST", "/admin/rx/distribution-mode", {"mode": "auto"}, at)
pt, pid = user("01066660011")
call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": 3, "address": "عنوان الصيدلية"}, pt)
call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)
call("POST", "/admin/providers/%d/settings" % pid, {"region_id": 3, "distribution_enabled": True}, at)
call("POST", "/admin/provider-delivery/%d/toggle" % pid, {"enabled": True}, at)
from imgutil import png
fid = call("POST", "/files", {"data": png()}, cust)[1]["id"]
rxid = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, cust)[1]["id"]
call("POST", "/provider/prescriptions/%d/accept" % rxid, {}, pt)
call("POST", "/provider/prescriptions/%d/quote" % rxid, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 2, "unit_price": 20}]}, pt)
st, dl = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rxid, "provider_id": pid, "dropoff_text": "عمارة 9"}, cust)
o8 = (dl or {}).get("id") if st == 201 else None
ok("8b) توصيل روشتة عبر /medical/delivery: الإيقاظ بيحمل رقم الطلب ونوعه (%s %s)" % (st, dl), st == 201 and o8 is not None and payload_ok(o8))

# ---- بقية نقاط نداء صف 7: رفض الأجرة (2144)، رفض الأجرة لعدم كفاية الرصيد (2325)، تحرير طلب مندوب غير معتمد في sweep (231)
# مندوب تاني متاح: في المسارات دي المندوب اللي عمل الحركة مستبعَد من العرض بطبيعته، فلازم مندوب تاني يستقبل الإيقاظ.
ct2, cri2 = user("01066660022")
apply_docs(call, ct2)
call("POST", "/admin/couriers/%d/review" % cri2, {"status": "approved"}, at)
_st2, _b2 = call("POST", "/courier/topups", {"amount": 900, "transfer_ref": "RC2TOPUP"}, ct2)
tp2 = [x for x in call("GET", "/admin/topups", None, at)[1] if x["transfer_ref"] == "RC2TOPUP"][0]["id"]
call("POST", "/admin/topups/%d/review" % tp2, {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, ct2)
q("INSERT OR IGNORE INTO push_subs(endpoint,user_id,created_at) VALUES(?,?,?)", "https://fcm.googleapis.com/fcm/send/device2", cri2, int(time.time()))
q("UPDATE couriers SET is_available=1, region_id=3 WHERE user_id=?", cri2)

# عميل تاني للطلبات الجديدة: حد الطلبات المفتوحة لكل عميل (check_limit) بيتحسب على العميل الأول.
cust2, cust2id = user("01066660033")

# 9) العميل رفض أجرة المندوب → الطلب يرجع للبحث ويوقّظ بقية المناديب برقمه
st, b9 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "من المحل", "dropoff_text": "عمارة 6"}, cust2)
o9 = b9["id"]
call("POST", "/courier/orders/%d/accept" % o9, {}, cr)
call("POST", "/courier/orders/%d/fare" % o9, {"fee": 20}, cr)
st9, r9 = call("POST", "/delivery/orders/%d/fare/reject" % o9, {"fee": 20}, cust2)
ok("9) رفض الأجرة: إيقاظ جديد بيحمل رقم الطلب (%s %s)" % (st9, r9), st9 == 200 and payload_ok(o9))

# 10) أول أجرة اترفضت لعدم كفاية الرصيد → الطلب اتحرر واتنادى push_new_order برقمه.
#     بنخلي عمولة الطلب نفسه 500 (زي ما الإدارة بترفع العمولة والطلب شغّال) عشان الحالة تبقى قابلة للوصول.
st, b10 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "من المحل", "dropoff_text": "عمارة 7"}, cust2)
o10 = b10["id"]
call("POST", "/courier/orders/%d/accept" % o10, {}, cr)
q("UPDATE delivery_orders SET comm_type='fixed', comm_value=500 WHERE id=?", o10)
st10, r10 = call("POST", "/courier/orders/%d/fare" % o10, {"fee": 20}, cr)
ok("10) رفض الأجرة لعدم كفاية الرصيد: الطلب اتحرر وإيقاظ بقية المناديب برقمه (%s)" % st10, st10 == 402 and payload_ok(o10))

# 11) sweep: طلب مُسنَد لمندوب اتشال اعتماده → يتحرر ويوقّظ بقية المناديب برقمه
st, b11 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "من المحل", "dropoff_text": "عمارة 8"}, cust2)
o11 = b11["id"]
call("POST", "/courier/orders/%d/accept" % o11, {}, cr)
q("UPDATE couriers SET status='suspended' WHERE user_id=?", cri)
q("UPDATE delivery_orders SET updated_at=? WHERE id=?", int(time.time()) - 7200, o11)
c0 = server.db(); server.sweep(c0); c0.close()
q("UPDATE couriers SET status='approved' WHERE user_id=?", cri)
ok("11) تحرير طلب مندوب غير معتمد (sweep): إيقاظ بقية المناديب برقم الطلب", payload_ok(o11))

if FAILS:
    print("FAILED %d من المسارات: %s" % (len(FAILS), " | ".join(FAILS))); exit(1)
print("ALL WAKE PATH TESTS PASSED")
