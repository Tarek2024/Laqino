import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# اكتمال التوصيل — نسخة تمرّ على الـAPI بالكامل (بديل الملف الذي حُذف في b840511d7f).
# كانت النسخة القديمة تكتب في sqlite مباشرة بينما السيرفر شغّال، فتفشل البوابة بـ«database is locked».
# هذه النسخة لا تفتح اتصال قاعدة بيانات للكتابة إطلاقًا: كل إنشاء/تغيير حالة/إتمام عبر مسارات الـAPI،
# وكل قراءة (الإشعارات، لوحة الدليفري، /api/provider/deliveries) عبر الـAPI كذلك.
# الاستثناء الوحيد (هـ): إعادة تشغيل حساب الإتمام على طلب مكتمل. كل مسارات الإتمام في الـAPI محروسة بالحالة
# (awaiting_confirmation / disputed / picked_up / heading_customer)، فلا يوجد مسار HTTP يسمح بنداء الإتمام مرتين
# لنفس الطلب؛ لذلك يُنادى provider_delivery.on_completed مرة ثانية على نفس الطلب باتصال بنفس إعدادات السيرفر
# (server.db: timeout=10 + busy_timeout=10000 + WAL) والسيرفر ساكن، بلا أي كتابة بيانات اختبار.
#
# التغطية الخمسة:
# (أ) إشعار الصيدلية عند إتمام طلب توصيل مربوط بروشتة: العنوان/النص/الرابط/المرجع.
# (ب) منع «صيدلية صيدلية» في عنوان الاستلام.
# (ج) اسم المندوب باقٍ بعد الإتمام في لوحة الدليفري وفي /api/provider/deliveries.
# (د) هاتف المندوب محجوب بعد الإتمام (وفي الطلب النشط ظاهر).
# (هـ) إعادة حساب الإتمام ما تعملش إشعارًا ثانيًا.
import os, json, threading, urllib.request, urllib.error, tempfile, time, base64, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, provider_delivery
from testutil import apply_docs
from imgutil import png
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8957; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())

def ok(n, c): print(("PASS " if c else "FAIL ") + n); c or exit(1)

def user(ph, name=None):
    call("POST", "/register", {"phone": ph, "name": name or ("u" + ph[-3:]), "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def notes(t, kind=None):
    """إشعارات المستخدم كما يراها هو من الـAPI (لا قراءة قاعدة بيانات)."""
    st, r = call("GET", "/notifications?limit=100", None, t)
    assert st == 200, (st, r)
    return [x for x in r["items"] if kind is None or x["kind"] == kind]

def order(t, oid):
    return [x for x in call("GET", "/delivery/orders", None, t)[1] if x["id"] == oid][0]

def prov_list(t, oid):
    return [x for x in call("GET", "/provider/delivery-requests", None, t)[1]["items"] if x["id"] == oid][0]

def dash(t, oid):
    return [x for x in call("GET", "/provider/delivery-dashboard", None, t)[1]["items"] if x["id"] == oid][0]

def provider_deliveries(t, oid):
    return [x for x in call("GET", "/provider/deliveries", None, t)[1] if x["order_id"] == oid][0]

# ---------- تهيئة عبر الإدارة ----------
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
ok("الإدارة صفّرت العمولة (طلب بلا عمولة على المندوب)", call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 0}, at)[0] == 200)
ok("الإدارة فتحت مفتاح طلب المندوب من الصيدلية", call("POST", "/admin/provider-delivery", {"enabled": True, "commission": 0}, at)[0] == 200)
ok("الإدارة فعّلت التوزيع التلقائي للروشتات", call("POST", "/admin/rx/distribution-mode", {"mode": "auto"}, at)[0] == 200)

# صيدلية معتمدة اسمها يبدأ بكلمة «صيدلية» (لازم لمنع «صيدلية صيدلية»)
pt, pid = user("01066660001")
ok("طلب انضمام الصيدلية", call("POST", "/providers/apply", {"name_ar": "صيدلية الرياض", "region_id": 3, "address": "عنوان الصيدلية"}, pt)[0] in (200, 201))
ok("اعتماد الصيدلية", call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)[0] == 200)
ok("ضبط منطقة الصيدلية والتوزيع", call("POST", "/admin/providers/%d/settings" % pid, {"region_id": 3, "distribution_enabled": True}, at)[0] == 200)
ok("تفعيل زر «اطلب دليفري» للصيدلية", call("POST", "/admin/provider-delivery/%d/toggle" % pid, {"enabled": True}, at)[1].get("delivery_enabled") is True)

# صيدلية تانية (للتأكد أن إشعار الإتمام يروح لصاحبة الطلب فقط)
p2t, p2id = user("01066660004")
call("POST", "/providers/apply", {"name_ar": "صيدلية تانية", "region_id": 3, "address": "عنوان تاني"}, p2t)
call("POST", "/admin/providers/%d/review" % p2id, {"status": "approved"}, at)

ct, cid = user("01066660002")
kt, kid = user("01066660003", "مندوب الاختبار")
apply_docs(call, kt)
ok("اعتماد المندوب", call("POST", "/admin/couriers/%d/review" % kid, {"status": "approved"}, at)[0] == 200)
ok("المندوب استقبال مفعّل", call("POST", "/courier/online", {"online": True}, kt)[1].get("online") is True)
COURIER_NAME, COURIER_PHONE = "مندوب الاختبار", "01066660003"

# ---------- (أ) إتمام طلب توصيل مربوط بروشتة: إشعار الصيدلية ----------
fid = call("POST", "/files", {"data": png()}, ct)[1]["id"]
rx = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, ct)[1]["id"]
ok("الصيدلية قبلت الروشتة", call("POST", "/provider/prescriptions/%d/accept" % rx, {}, pt)[0] == 200)
ok("الصيدلية عرضت صنفًا كاملًا", call("POST", "/provider/prescriptions/%d/quote" % rx, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 2, "unit_price": 20}]}, pt)[0] == 200)
st, dl = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rx, "provider_id": pid, "dropoff_text": "شارع الجيش"}, ct)
ok("طلب التوصيل من الروشتة اتعمل (201) %s" % dl, st == 201)
oid_rx = dl["id"]
ok("قبل الإتمام: مفيش إشعار اكتمال للصيدلية", notes(pt, "provider.delivery_completed") == [])

# المندوب: قبول ← اقتراح أجرة ← موافقة العميل ← المراحل ← تأكيد العميل
st, acc = call("POST", "/courier/orders/%d/accept" % oid_rx, {}, kt)
ok("المندوب قبل طلب الروشتة (%s)" % (st,), st == 200 and acc.get("fare_status") == "draft")
ok("المندوب اقترح أجرة 20", call("POST", "/courier/orders/%d/fare" % oid_rx, {"fee": 20}, kt)[1].get("fare_status") == "proposed")
ok("العميل وافق على الأجرة", call("POST", "/delivery/orders/%d/fare/approve" % oid_rx, {"fee": 20}, ct)[0] == 200)
for step in ("heading_pickup", "picked_up", "heading_customer", "arrived", "awaiting_confirmation"):
    ok("مرحلة المندوب: %s" % step, call("POST", "/courier/orders/%d/status" % oid_rx, {"to": step}, kt)[1].get("status") == step)
st, r = call("POST", "/delivery/orders/%d/confirm" % oid_rx, {}, ct)
ok("العميل أكّد الاستلام — الطلب completed (%s)" % (st,), st == 200 and r.get("status") == "completed")

rows = notes(pt, "provider.delivery_completed")
ok("إشعار اكتمال واحد للصيدلية صاحبة الطلب (%d)" % len(rows), len(rows) == 1)
n = rows[0]
ok("العنوان «تم تسليم طلب التوصيل» (%s)" % n.get("title"), n.get("title") == "تم تسليم طلب التوصيل")
ok("النص فيه «طلب رقم %d» (%s)" % (oid_rx, n.get("body")), ("طلب رقم %d" % oid_rx) in (n.get("body") or ""))
ok("link=provider (%s)" % n.get("link"), n.get("link") == "provider")
ok("ref_type=delivery_order (%s) و ref_id=%s" % (n.get("ref_type"), n.get("ref_id")), n.get("ref_type") == "delivery_order" and n.get("ref_id") == oid_rx)
ok("صيدلية تانية ما استلمتش إشعار الاكتمال", notes(p2t, "provider.delivery_completed") == [])

# ---------- (ب) عنوان الاستلام بلا «صيدلية صيدلية» + (ج)(د) قبل الإتمام ----------
st, pr = call("POST", "/provider/delivery-request", {"dropoff_text": "شارع الجيش", "vehicle_type": "motorcycle"}, pt)
ok("طلب مندوب من الصيدلية نفسها (201) %s" % pr, st == 201)
oid_pk = pr["id"]
pk = order(pt, oid_pk)["pickup_text"]  # الصيدلية هي صاحبة الطلب، فتراه في قائمة طلباتها
ok("عنوان الاستلام = «صيدلية الرياض — عنوان الصيدلية» (%s)" % pk, pk == "صيدلية الرياض — عنوان الصيدلية")
ok("مفيش «صيدلية صيدلية» في عنوان الاستلام (%s)" % pk, "صيدلية صيدلية" not in pk)

ok("المندوب قبل طلب الصيدلية", call("POST", "/courier/orders/%d/accept" % oid_pk, {}, kt)[0] == 200)
ok("عنوان الاستلام عند المندوب بلا تكرار (%s)" % call("GET", "/courier/orders", None, kt)[1][0].get("pickup_text"), "صيدلية صيدلية" not in [x for x in call("GET", "/courier/orders", None, kt)[1] if x["id"] == oid_pk][0]["pickup_text"])
for step in ("heading_pickup", "picked_up", "heading_customer"):
    ok("مرحلة مندوب الصيدلية: %s" % step, call("POST", "/courier/orders/%d/status" % oid_pk, {"to": step}, kt)[1].get("status") == step)
ok("قبل الإتمام: اسم المندوب ظاهر في لوحة الدليفري (%s)" % dash(pt, oid_pk).get("courier_name"), dash(pt, oid_pk).get("courier_name") == COURIER_NAME)
ok("قبل الإتمام: هاتف المندوب ظاهر للصيدلية (%s)" % prov_list(pt, oid_pk).get("courier_phone"), prov_list(pt, oid_pk).get("courier_phone") == COURIER_PHONE)
ok("قبل الإتمام: هاتف المندوب ظاهر في تفاصيل الطلب (%s)" % call("GET", "/provider/delivery-order?id=%d" % oid_pk, None, pt)[1].get("courier_phone"), call("GET", "/provider/delivery-order?id=%d" % oid_pk, None, pt)[1].get("courier_phone") == COURIER_PHONE)

# الإتمام من مسار الصيدلية «تم التسليم» (هو المسار الذي يُشعر الصيدلية؛ إتمام المندوب من تطبيقه لا ينشئ إشعارًا — بند مفتوح في التقرير)
st, done = call("POST", "/provider/delivery-requests/%d/delivered" % oid_pk, {}, pt)
ok("الصيدلية أكّدت التسليم — الطلب completed (%s) %s" % (st, done), st == 200 and done.get("status") == "completed")
row = dash(pt, oid_pk)
ok("بعد الإتمام: الحالة completed (%s)" % row.get("status"), row.get("status") == "completed")
ok("بعد الإتمام: اسم المندوب باقٍ في لوحة الدليفري (%s)" % row.get("courier_name"), row.get("courier_name") == COURIER_NAME)
ok("بعد الإتمام: هاتف المندوب محجوب في قائمة طلبات الصيدلية (%s)" % prov_list(pt, oid_pk).get("courier_phone"), prov_list(pt, oid_pk).get("courier_phone") is None)
ok("بعد الإتمام: هاتف المندوب محجوب في تفاصيل الطلب (%s)" % call("GET", "/provider/delivery-order?id=%d" % oid_pk, None, pt)[1].get("courier_phone"), call("GET", "/provider/delivery-order?id=%d" % oid_pk, None, pt)[1].get("courier_phone") is None)
ok("إشعار اكتمال لطلب الصيدلية نفسها (%d)" % len(notes(pt, "provider.delivery_completed")), len(notes(pt, "provider.delivery_completed")) == 2)

# (ج) /api/provider/deliveries: اسم المندوب باقٍ على طلب الروشتة بعد الإتمام
pdrow = provider_deliveries(pt, oid_rx)
ok("‏/api/provider/deliveries: الطلب completed (%s)" % pdrow.get("status"), pdrow.get("status") == "completed")
ok("‏/api/provider/deliveries: اسم المندوب موجود بعد الإتمام (%s)" % pdrow.get("courier_name"), pdrow.get("courier_name") == COURIER_NAME)

# ---------- (هـ) إعادة حساب الإتمام ما تعملش إشعارًا ثانيًا ----------
before = len(notes(pt, "provider.delivery_completed"))
def rerun(oid):
    """إعادة تشغيل حساب الإتمام بنفس إعدادات اتصال السيرفر؛ السيرفر ساكن هنا فلا يوجد تنازع على القفل."""
    for i in range(3):
        c2 = server.db()
        try:
            provider_delivery.on_completed(c2, oid); c2.commit(); return True
        except sqlite3.OperationalError as e:
            if "locked" not in str(e) or i == 2: raise
            time.sleep(1)
        finally:
            c2.close()
rerun(oid_rx); rerun(oid_pk)
after = notes(pt, "provider.delivery_completed")
ok("إعادة حساب الإتمام ما عملتش إشعار تاني (%d → %d)" % (before, len(after)), len(after) == before == 2)

print("ALL DELIVERY COMPLETION TESTS PASSED")
