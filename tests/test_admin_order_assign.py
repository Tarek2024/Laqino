import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# م88: تعيين مندوب لطلب توصيل في البحث + تحويل الطلب من مندوب لمندوب قبل الاستلام (أدمن فقط، بسبب إلزامي في التحويل،
# رقم نسخة يمنع تعارض أدمنين، حواجز المنطقة/المركبة/الرصيد، سجل عروض admin_pulled، وإشعارات العميل والمندوبين).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=10); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


fails = []
def ok(label, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else " :: " + str(extra)))
    if not cond: fails.append(label)


def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


def sq1(q, *a):
    r = sql(q, *a); return r[0][0] if r else None


admin = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]

# ---- مناطق: مركزين في محافظتين مختلفتين (تغطية منفصلة) ----
c = sqlite3.connect(DB)
country = c.execute("SELECT id FROM regions WHERE level='country' ORDER BY id LIMIT 1").fetchone()[0]
def mk_region(parent, level, slug, name):
    cur = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(?,?,?,?,1)", (parent, level, slug, name))
    return cur.lastrowid
G1 = mk_region(country, "governorate", "t88-g1", "محافظة تجريبية 88أ")
R1 = mk_region(G1, "markaz", "t88-m1", "مركز تجريبي 88أ")
G2 = mk_region(country, "governorate", "t88-g2", "محافظة تجريبية 88ب")
R2 = mk_region(G2, "markaz", "t88-m2", "مركز تجريبي 88ب")
c.commit(); c.close()

now = int(time.time())


def mk_user(phone, name, role="customer"):
    call("POST", "/register", {"phone": phone, "name": name, "password": "password1"})
    t = call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if role != "customer":
        sql("UPDATE users SET role=? WHERE id=?", role, uid)
    return uid, t


def mk_courier(phone, name, region_id, vehicle="motorcycle", balance=100.0):
    uid, t = mk_user(phone, name, "courier")
    sql("INSERT INTO couriers(user_id,status,region_id,is_available,created_at,vehicle_type,last_seen) VALUES(?,?,?,?,?,?,?)",
        uid, "approved", region_id, 1, now, vehicle, now)
    sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)",
        uid, "topup", balance, "admin", uid, now)
    return uid, t


cust, cust_t = mk_user("01111100001", "عميل 88")
cA, cA_t = mk_courier("01111100002", "مندوب أ", R1)
cB, cB_t = mk_courier("01111100003", "مندوب ب", R1)
cC, cC_t = mk_courier("01111100004", "مندوب بعيد", R2)
cD, cD_t = mk_courier("01111100005", "مندوب سيارة", R1, vehicle="sedan")
cE, cE_t = mk_courier("01111100006", "مندوب رصيده قليل", R1, balance=1.0)


def mk_order(status="searching", courier_id=None, commission=5.0, fee=20.0, region_id=None, vehicle="motorcycle", fare_status="approved", customer_id=None):
    c = sqlite3.connect(DB)
    cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,delivery_code,fare_status,status,courier_id,vehicle_type) "
                    "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                    (customer_id or cust, region_id or R1, "من المحل", "إلى العميل", fee, commission, now, now, now, "T88%06d" % (now % 1000000 + cur_id()), fare_status, status, courier_id, vehicle))
    c.commit(); n = cur.lastrowid; c.close(); return n


_seq = [0]
def cur_id():
    _seq[0] += 1; return _seq[0]


O1 = mk_order()                                   # تعيين عادي
O2 = mk_order()                                   # تعارض أدمنين
O3 = mk_order(status="assigned", courier_id=cA)   # تحويل
O4 = mk_order(status="picked_up", courier_id=cA)  # تحويل مرفوض بعد الاستلام
O5 = mk_order()                                   # مندوب رفض الطلب قبل كده
O6 = mk_order(status="completed", courier_id=cA)  # حالة منتهية
O7 = mk_order()                                   # عروض أخرى تبقى lost
sql("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(?,?,?,?)", O5, cB, "rejected", now)
sql("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(?,?,?,?)", O7, cB, "offered", now)
sql("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at) VALUES(?,?,?,?,?)", O3, cA, "accepted", now, now)  # عرض مقبول حقيقي للتحويل

# ---- 1) قايمة الأدمن فيها الحقول الجديدة ----
st, rows = call("GET", "/admin/orders", None, admin)
row1 = next((r for r in rows if isinstance(r, dict) and r["id"] == O1), {})
ok("1. قايمة /admin/orders فيها version و search_started_at و courier_id و fare_status",
   st == 200 and all(k in row1 for k in ("version", "search_started_at", "courier_id", "fare_status", "region_id", "vehicle_type")), row1)

# ---- 2) قايمة المناديب مع أسباب المنع ----
st, cs = call("GET", "/admin/orders/%d/couriers" % O1, None, admin)
by = {x["id"]: x for x in cs} if st == 200 else {}
ok("2. /couriers بترجّع المناديب المعتمدين مع blocked", st == 200 and cA in by and by[cA]["blocked"] is None, (st, cs if st != 200 else by.get(cA)))
ok("3. /couriers: مندوب منطقة تانية blocked=region", by.get(cC, {}).get("blocked") == "region", by.get(cC))
ok("4. /couriers: مركبة مختلفة blocked=vehicle", by.get(cD, {}).get("blocked") == "vehicle", by.get(cD))
ok("5. /couriers: رصيد قليل blocked=balance", by.get(cE, {}).get("blocked") == "balance", by.get(cE))
st5, cs5 = call("GET", "/admin/orders/%d/couriers" % O5, None, admin)
by5 = {x["id"]: x for x in cs5} if st5 == 200 else {}
ok("6. /couriers: مندوب رفض الطلب قبل كده عليه rejected_before=True", by5.get(cB, {}).get("rejected_before") is True, by5.get(cB))

# ---- 7) تعيين ناجح ----
bal_before = server.wallet_free(server.db(), cA)[1]
wallets_before = sq1("SELECT COUNT(*) FROM wallet_entries WHERE user_id=?", cA)
st, res = call("POST", "/admin/orders/%d/assign" % O1, {"courier_id": cA, "expected_version": 0}, admin)
row = call("GET", "/admin/orders", None, admin)[1]
o1 = next(r for r in row if r["id"] == O1)
ok("7. تعيين ناجح: 200 + mode=assign + version=1", st == 200 and res.get("mode") == "assign" and res.get("version") == 1, (st, res))
ok("8. الطلب بقى assigned وعليه المندوب والنسخة اتزادت", o1["status"] == "assigned" and o1["courier_id"] == cA and o1["version"] == 1, o1)
ok("9. عرض المندوب الجديد accepted", sq1("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", O1, cA) == "accepted")
ok("10. audit order.admin_assign اتسجل", sq1("SELECT COUNT(*) FROM audit_log WHERE action='order.admin_assign' AND target=?", str(O1)) == 1)
ok("11. إشعار المندوب الجديد «اتسند إليك طلب توصيل»",
   sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='courier_order' AND ref_id=? AND title LIKE '%اتسند إليك%'", cA, O1) == 1)
ok("12. إشعار العميل «تم قبول طلب التوصيل»",
   sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='order' AND ref_id=? AND title LIKE '%تم قبول طلب التوصيل%'", cust, O1) == 1)
ok("13. الحجز اتنقل للمندوب الجديد", server.wallet_free(server.db(), cA)[1] == bal_before - 5.0, (bal_before, server.wallet_free(server.db(), cA)[1]))
ok("14. مفيش أي صف جديد في wallet_entries", sq1("SELECT COUNT(*) FROM wallet_entries WHERE user_id=?", cA) == wallets_before)

# ---- 15) الصلاحيات والحالات ----
st_staff = call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cA, "expected_version": 0}, cA_t)[0]
ok("15. غير الأدمن (مندوب) → 403", st_staff == 403, st_staff)
ok("16. مندوب غير معتمد → 404", call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cust, "expected_version": 0}, admin)[0] == 404)
ok("17. منطقة تانية → 409 + audit رفض",
   call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cC, "expected_version": 0}, admin)[0] == 409
   and sq1("SELECT COUNT(*) FROM audit_log WHERE action='order.admin_assign_denied' AND target=? AND detail LIKE '%out_of_region%'", str(O2)) >= 1)
ok("18. مركبة مختلفة → 409", call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cD, "expected_version": 0}, admin)[0] == 409)
ok("19. رصيد ما يغطيش العمولة → 409", call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cE, "expected_version": 0}, admin)[0] == 409)
ok("20. نسخة قديمة → 409", call("POST", "/admin/orders/%d/assign" % O1, {"courier_id": cB, "expected_version": 0}, admin)[0] == 409)
ok("21. طلب منتهي (completed) → 409", call("POST", "/admin/orders/%d/assign" % O6, {"courier_id": cA, "expected_version": 0}, admin)[0] == 409)

# ---- 22) مندوب رفض قبل كده: مسموح ----
st, res = call("POST", "/admin/orders/%d/assign" % O5, {"courier_id": cB, "expected_version": 0}, admin)
ok("22. تعيين مندوب كان رفض الطلب مسموح", st == 200 and sq1("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", O5, cB) == "accepted", (st, res))

# ---- 23) عروض تانية بقت lost ----
call("POST", "/admin/orders/%d/assign" % O7, {"courier_id": cA, "expected_version": 0}, admin)
ok("23. عروض المناديب التانية بقت lost", sq1("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", O7, cB) == "lost")

# ---- 24) تحويل: سبب إلزامي ----
ok("24. تحويل بدون سبب → 400", call("POST", "/admin/orders/%d/assign" % O3, {"courier_id": cB, "expected_version": 0}, admin)[0] == 400)
ok("25. تحويل لنفس المندوب → 409", call("POST", "/admin/orders/%d/assign" % O3, {"courier_id": cA, "expected_version": 0, "reason": "تجربة"}, admin)[0] == 409)
ok("26. تحويل بعد الاستلام → 409", call("POST", "/admin/orders/%d/assign" % O4, {"courier_id": cB, "expected_version": 0, "reason": "لخبطة"}, admin)[0] == 409)

# ---- 27) تحويل ناجح ----
hold_a_before = server.wallet_free(server.db(), cA)[1]
hold_b_before = server.wallet_free(server.db(), cB)[1]
st, res = call("POST", "/admin/orders/%d/assign" % O3, {"courier_id": cB, "expected_version": 0, "reason": "المندوب اعتذر والمطعم عنده مندوب"}, admin)
o3 = next(r for r in call("GET", "/admin/orders", None, admin)[1] if r["id"] == O3)
ok("27. تحويل ناجح: mode=transfer + courier_id اتغير + version=1", st == 200 and res.get("mode") == "transfer" and o3["courier_id"] == cB and o3["version"] == 1, (st, res, o3))
ok("28. الحالة فضلت assigned والتفاصيل محفوظة",
   o3["status"] == "assigned" and float(o3["fee"]) == 20.0 and float(o3["commission"]) == 5.0 and o3["region_id"] == R1 and o3["vehicle_type"] == "motorcycle", o3)
ok("29. عرض المندوب القديم admin_pulled والجديد accepted",
   sq1("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", O3, cA) == "admin_pulled"
   and sq1("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", O3, cB) == "accepted")
ok("30. إشعار المندوب القديم «لم يعد الطلب مسندًا إليك»",
   sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='courier_order' AND ref_id=? AND title LIKE '%لم يعد الطلب%'", cA, O3) == 1)
ok("31. إشعار المندوب الجديد بالاستناد",
   sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='courier_order' AND ref_id=? AND title LIKE '%اتسند إليك%'", cB, O3) == 1)
ok("32. إشعار العميل «تم تغيير مندوب طلبك وطلبك مستمر بشكل طبيعي»",
   sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='order' AND ref_id=? AND title='تم تغيير مندوب طلبك وطلبك مستمر بشكل طبيعي'", cust, O3) == 1)
ok("33. الحجز رجع للقديم واتحجز على الجديد",
   server.wallet_free(server.db(), cA)[1] == hold_a_before + 5.0 and server.wallet_free(server.db(), cB)[1] == hold_b_before - 5.0,
   (hold_a_before, server.wallet_free(server.db(), cA)[1], hold_b_before, server.wallet_free(server.db(), cB)[1]))
ok("34. audit order.admin_transfer فيه السبب", sq1("SELECT COUNT(*) FROM audit_log WHERE action='order.admin_transfer' AND target=? AND detail LIKE '%اعتذر%'", str(O3)) == 1)

# ---- 35) تعارض أدمنين: نفس النسخة ----
results = []
barrier = threading.Barrier(2)
def race(cid):
    barrier.wait()
    results.append(call("POST", "/admin/orders/%d/assign" % O2, {"courier_id": cid, "expected_version": 0}, admin)[0])
ths = [threading.Thread(target=race, args=(cA,)), threading.Thread(target=race, args=(cB,))]
[t.start() for t in ths]; [t.join() for t in ths]
ok("35. تعيينين متزامنين بنفس النسخة: واحد بس ينجح", sorted(results) == [200, 409], results)
ok("36. الطلب اتسند لمندوب واحد بس", sq1("SELECT COUNT(*) FROM delivery_orders WHERE id=? AND courier_id IS NOT NULL AND version=1", O2) == 1)

print("FAILS:", fails if fails else "لا شيء")
raise SystemExit(1 if fails else 0)
