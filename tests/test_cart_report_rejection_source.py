import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# حقن الفخ: تقرير «اعتذارات المحلات» لو قرا cart_stops.reject_reason بيطلع رقم غلط، لأن إلغاء الطلب
# بيقفل المحطات الحية في نفس العمود (reject_reason='الإدارة لغت الطلب') — فكل إلغاء إداري كان بيتحسب اعتذار محل.
# القراءة الصح من cart_events (حدث stop_rejected) اللي بيتكتب بس لما المحل/الصيدلية تعتذر فعلًا.
# التست بيبني الحالتين مع بعض، ويثبت بالأرقام إن المصدرين مختلفين، وإن التقرير بيطابق المصدر الصح.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
Z = {x["name_ar"]: x["id"] for x in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def mkshop(ph, tid, nm):
    t, uid = user(ph); sid = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/{sid}/open", {}, t)
    it = call("POST", f"/owner/shops/{sid}/items", {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "sid": sid, "item": it}
A = mkshop("01090000021", 1, "مطعم الأمل"); B = mkshop("01090000022", 2, "سوبر النور")
cust, cid = user("01090000023")
def add(t, s, qty=1): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, t)

# ١) طلب فيه محلين: محل B يعتذر عن محطته (اعتذار حقيقي، الحدث stop_rejected، الطلب يفضل بيدوّر)
add(cust, A); add(cust, B); st, o1 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5", "request_key": "rk-1"}, cust); O1 = o1["id"]
SB = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=? AND shop_id=?", O1, B["sid"])[0][0]
ok("shop B apologises for its stop (real rejection event)", call("POST", f"/cart/shop/{B['sid']}/stops/{SB}/reject", {"reason": "خلص"}, B["t"])[1]["stop_status"] == "rejected")
ok("the order is still searching (shop A's stop is alive)", sqlv("SELECT status FROM cart_orders WHERE id=?", O1)[0][0] == "searching")

# ٢) طلب تاني: الإدارة تلغيه ← المحطة تتقفل بنفس عمود reject_reason وبسبب مختلف تمامًا (مفيش حدث اعتذار)
add(cust, A); st, o2 = call("POST", "/cart/checkout", {"dropoff_text": "شارع المدرسة", "request_key": "rk-2"}, cust); O2 = o2["id"]
ok("admin cancels the second order with a reason", call("POST", f"/admin/cart/orders/{O2}/cancel", {"reason": "عنوان غلط"}, at)[0] == 200)

# ---- الفخ: نفس العمود فيه النوعين، والحدث الحقيقي في جدول تاني
naive_count = sqlv("SELECT COUNT(*) FROM cart_stops WHERE stop_status='rejected'")[0][0]
naive_rows = sqlv("SELECT COALESCE(NULLIF(reject_reason,''),'—') r, COUNT(*) n FROM cart_stops WHERE stop_status='rejected' GROUP BY 1 ORDER BY n DESC, r")
real_rows = sqlv("SELECT COUNT(*) FROM cart_events WHERE event='stop_rejected'")[0][0]
ok("the trap data exists: 2 closed stops but only 1 real shop apology", naive_count == 2 and real_rows == 1)
ok("reading cart_stops.reject_reason mixes the admin cancel into shop apologies (the wrong answer)",
   [{"reason": r, "n": n} for r, n in naive_rows] == [{"reason": "الإدارة لغت الطلب", "n": 1}, {"reason": "خلص", "n": 1}])
ok("the admin cancel wrote NO rejection event (cart_events is the honest source)",
   sqlv("SELECT COUNT(*) FROM cart_events WHERE event='stop_rejected' AND detail LIKE '%الإدارة لغت الطلب%'")[0][0] == 0)

# ---- التقرير لازم يطابق المصدر الصح: اعتذار محل واحد بس، والإلغاء بيتحسب في مكانه (أسباب الإلغاء)
r = call("GET", "/admin/reports", None, at)[1]
print("   report.cart_stop_rejections =", json.dumps(r["cart_stop_rejections"], ensure_ascii=False))
print("   naive cart_stops read        =", json.dumps([{"reason": a, "n": b} for a, b in naive_rows], ensure_ascii=False))
ok("report counts exactly one shop apology, with the shop's own reason", r["cart_stop_rejections"] == [{"reason": "محل: خلص", "n": 1}])
ok("report number != the naive number (a revert to cart_stops breaks this line)", sum(x["n"] for x in r["cart_stop_rejections"]) == real_rows and sum(x["n"] for x in r["cart_stop_rejections"]) != naive_count)
ok("report never lists a cancel reason as a shop apology", all("الإدارة لغت الطلب" not in x["reason"] for x in r["cart_stop_rejections"]))
ok("the cancel is still reported, in the cancel-reasons list", r["cart_cancel_reasons"] == [{"reason": "الإدارة ألغت", "n": 1}])
print("ALL PASSED")

import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
