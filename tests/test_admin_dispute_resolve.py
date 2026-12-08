import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""حسم اعتراض العميل: POST /api/admin/orders/{id}/dispute-resolve.
بيغطي الحالتين (customer / courier)، التكرار، الحراسات، وإن المسار ما بيلمسش غير:
delivery_orders.status، wallet_entries، order_events، audit_log (وخطاف provider_delivery اللي مابيلمسش طلبات التوصيل العادية)."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs, fare_ok
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

q = lambda sql, *a: sqlite3.connect(DB).execute(sql, a).fetchall()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cr, cu = user("01011111111"), user("01012345678")
cid = call("GET", "/me", None, cr)[1]["id"]
apply_docs(call, cr); call("POST", "/admin/couriers/%d/review" % cid, {"status": "approved"}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 5}, at)
call("POST", "/courier/topups", {"amount": 500, "transfer_ref": "REF0001"}, cr)
call("POST", "/admin/topups/%d/review" % call("GET", "/admin/topups", None, at)[1][0]["id"], {"status": "approved"}, at)
bal = lambda: call("GET", "/courier/wallet", None, cr)[1]["balance"]
status = lambda o: q("select status from delivery_orders where id=?", o)[0][0]
comm = lambda o, k="commission": q("select count(*),coalesce(sum(amount),0) from wallet_entries where kind=? and ref_type='order' and ref_id=?", k, o)[0]
def awaiting():
    o = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cu)[1]["id"]
    assert call("POST", "/courier/orders/%d/accept" % o, None, cr)[0] == 200
    fare_ok(o)
    for to in ("heading_pickup", "picked_up", "heading_customer", "arrived", "awaiting_confirmation"):
        assert call("POST", "/courier/orders/%d/status" % o, {"to": to}, cr)[0] == 200
    return o
def disputed():
    o = awaiting()
    assert call("POST", "/delivery/orders/%d/dispute" % o, {"reason": "لم يصلني الطلب"}, cu) == (200, {"status": "disputed"})
    return o
resolve = lambda o, outcome, reason="سبب الحسم", tok=None: call("POST", "/admin/orders/%d/dispute-resolve" % o, {"outcome": outcome, "reason": reason}, tok or at)

# --- حراسات: مفيش حسم من غير سبب/نتيجة صحيحة، ومفيش حسم لطلب مش في اعتراض
o0 = awaiting(); b0 = bal()
ok("غير الأدمن ممنوع (403)", resolve(o0, "customer", tok=cu)[0] == 403)
ok("نتيجة غير معروفة (400)", resolve(o0, "both")[0] == 400)
ok("سبب أقل من 3 حروف (400)", resolve(o0, "customer", "ا")[0] == 400)
ok("طلب مش في حالة اعتراض (409)", resolve(o0, "customer")[0] == 409)
ok("المحاولات الفاشلة ما غيّرتش الطلب ولا المحفظة", status(o0) == "awaiting_confirmation" and comm(o0, "reversal")[0] == 0 and bal() == b0)

# --- الحالة 1: الاعتراض صح → العمولة ترجع للمندوب مرة واحدة
o1 = disputed(); b1 = bal()
s, r = resolve(o1, "customer", "العميل صح: المندوب اتأخر")
ok("customer: 200 + completed + reversed 5.0 (%s %s)" % (s, r), s == 200 and r == {"status": "completed", "outcome": "customer", "reversed": 5.0})
ok("customer: حالة الطلب completed", status(o1) == "completed")
ok("customer: عكس واحد +5 والرصيد رجع", comm(o1, "reversal") == (1, 5.0) and bal() == b1 + 5)
s2, r2 = resolve(o1, "customer", "مرة تانية")
ok("customer: التكرار 409 وبلا عكس تاني", s2 == 409 and comm(o1, "reversal") == (1, 5.0) and bal() == b1 + 5)
ok("customer: التدقيق سطر واحد", q("select count(*) from audit_log where action='order.dispute_resolved' and target=?", str(o1))[0][0] == 1)

# --- الحالة 2: الاعتراض مردود → العمولة تفضل مخصومة، بلا أي صف محفظة جديد
o2 = disputed(); b2 = bal(); rows_before = q("select count(*) from wallet_entries")[0][0]
s, r = resolve(o2, "courier", "التسليم اتأكد من المندوب")
ok("courier: 200 + completed + بلا عكس (%s %s)" % (s, r), s == 200 and r == {"status": "completed", "outcome": "courier", "reversed": 0})
ok("courier: العمولة مرة واحدة -5 ومفيش عكس", comm(o2) == (1, -5.0) and comm(o2, "reversal") == (0, 0))
ok("courier: صفوف المحفظة ما زادتش والرصيد ما اتغيرش", q("select count(*) from wallet_entries")[0][0] == rows_before and bal() == b2)
s2, _ = resolve(o2, "courier", "مرة تانية")
ok("courier: التكرار 409", s2 == 409)

# --- ما اتلمسش غير الحالة والمحفظة: حدث completed لكل طلب، ومفيش أثر على طلبات الصيدليات
ok("حدث completed اتسجل مرة لكل طلب",
   q("select count(*) from order_events where order_id=? and to_status='completed'", o1)[0][0] == 1 and
   q("select count(*) from order_events where order_id=? and to_status='completed'", o2)[0][0] == 1)
ok("خطاف الصيدليات ما أنشأش صفوف لطلبات التوصيل العادية", q("select count(*) from product_orders")[0][0] == 0)
ok("مفيش صفوف عكس لطلبات تانية", q("select count(*) from wallet_entries where kind='reversal' and ref_type='order'")[0][0] == 1)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
