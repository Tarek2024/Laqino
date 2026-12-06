import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# اكتمال التوصيل: إشعار الصيدلية صاحبة الطلب + إغلاق الروشتة (forwarded→closed) + بقاء اسم المندوب + عنوان استلام بلا «صيدلية صيدلية»
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, base64, struct, zlib
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, provider_delivery
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
BASE = "http://127.0.0.1:8834"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8834), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())

def ok(n, c): print(("PASS " if c else "FAIL ") + n); c or exit(1)
def conn(row_factory=None):
    """اتصال مباشر للاختبار بنفس مهلة السيرفر (server.py: timeout=10 + busy_timeout=10000) أو أطول:
    التست بيكتب في القاعدة من thread تاني بينما السيرفر شغال، والمهلة الافتراضية (5 ثواني) بتخلص
    على رانر بطيء فترمي "database is locked" رغم إن كل الفحوص سليمة."""
    c = sqlite3.connect(DB, timeout=10)
    c.execute("PRAGMA busy_timeout=10000")
    if row_factory is not None: c.row_factory = row_factory
    return c
def retry(fn, tries=40, pause=0.25):
    """إعادة محاولة قصيرة على قفل الكتابة فقط — مش تخفيف لأي فحص."""
    for i in range(tries):
        try: return fn()
        except sqlite3.OperationalError as e:
            if "locked" not in str(e) or i == tries - 1: raise
            time.sleep(pause)  # إجمالي الانتظار ~10 ثواني: كفاية لقفل قصير وقليل عشان ما نضربش مهلة الملف
def sql(q, *a):
    c = conn(); r = retry(lambda: c.execute(q, a).fetchall()); c.commit(); c.close(); return r
def user(ph, name=None):
    call("POST", "/register", {"phone": ph, "name": name or ("u" + ph[-3:]), "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
for k, v in (("rx_distribution_mode", "auto"), ("rx_claim_mode", "1"), ("rx_partial_delivery", "1"), ("cart_enabled", "1"), ("shops_enabled", "1"), ("provider_delivery_enabled", "1")):
    sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)

# صيدلية معتمدة اسمها بيبدأ بكلمة «صيدلية» (لاختبار منع تكرار الكلمة في عنوان الاستلام)
pt, pid = user("01066660001")
call("POST", "/providers/apply", {"name_ar": "صيدلية الرياض", "region_id": 3, "address": "عنوان الصيدلية"}, pt)
call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)
call("POST", "/admin/providers/%d/settings" % pid, {"region_id": 3, "distribution_enabled": True}, at)
sql("UPDATE providers SET delivery_enabled=1 WHERE user_id=?", pid)

ct, cid = user("01066660002")
ctok, coid = user("01066660003", "مندوب الاختبار")
def png(w=8, h=8):
    raw = b"".join(b"\x00" + b"\xff\x00\x00" * w for _ in range(h))
    def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")

# ---------- (أ) طلب توصيل من ردّ الصيدلية على روشتة (origin_type=NULL، مربوط بروشتة) ----------
fid = call("POST", "/files", {"data": base64.b64encode(png()).decode()}, ct)[1].get("id")
rx = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, ct)[1]["id"]
call("POST", "/provider/prescriptions/%d/accept" % rx, {}, pt)
call("POST", "/provider/prescriptions/%d/quote" % rx, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 2, "unit_price": 20}]}, pt)
st, dl = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rx, "provider_id": pid, "dropoff_text": "شارع الجيش"}, ct)
ok("طلب التوصيل من الروشتة اتعمل (201) oid=%s" % dl.get("id"), st == 201)
oid_rx = dl["id"]
ok("قبل الإتمام: الروشتة forwarded", sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0] == "forwarded")
sql("UPDATE delivery_orders SET status='awaiting_confirmation',courier_id=?,updated_at=? WHERE id=?", coid, int(time.time()), oid_rx)
st, r = call("POST", "/admin/orders/%d/complete" % oid_rx, {"reason": "تأكيد اختباري"}, at)
ok("الأدمن أكمل الطلب (200) %s" % r, st == 200 and r.get("status") == "completed")
rows = sql("SELECT kind,title,body,link,ref_type,ref_id FROM notifications WHERE user_id=? AND kind='provider.delivery_completed' AND ref_id=?", pid, oid_rx)
ok("إشعار اكتمال واحد للصيدلية (%d)" % len(rows), len(rows) == 1)
k, title, body, link, rt, rid = rows[0]
ok("العنوان عربي (%s)" % title, title == "تم تسليم طلب التوصيل")
ok("النص فيه رقم الطلب (%s)" % body, ("طلب رقم %d" % oid_rx) in body)
ok("link=provider و ref_type=delivery_order و ref_id=رقم الطلب", link == "provider" and rt == "delivery_order" and rid == oid_rx)
ok("الروشتة بقت closed بعد التسليم (%s)" % sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0], sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0] == "closed")
ok("مفيش إشعار اكتمال لمستخدم تاني", sql("SELECT COUNT(*) FROM notifications WHERE kind='provider.delivery_completed' AND user_id!=?", pid)[0][0] == 0)

# ---------- (ب) «اطلب دليفري» من الصيدلية نفسها (origin_type=provider_pickup) ----------
st, pr = call("POST", "/provider/delivery-request", {"dropoff_text": "شارع الجيش", "vehicle_type": "motorcycle"}, pt)
ok("طلب مندوب من الصيدلية اتعمل (200) %s" % pr, st in (200, 201) and pr.get("id"))
oid_pk = pr["id"]
pk = sql("SELECT pickup_text FROM delivery_orders WHERE id=?", oid_pk)[0][0]
ok("عنوان الاستلام = «صيدلية الرياض — عنوان الصيدلية» (%s)" % pk, pk == "صيدلية الرياض — عنوان الصيدلية")
ok("مفيش «صيدلية صيدلية» (%s)" % pk, "صيدلية صيدلية" not in pk)
sql("UPDATE delivery_orders SET courier_id=?,status='picked_up',updated_at=? WHERE id=?", coid, int(time.time()), oid_pk)
st, dash = call("GET", "/provider/delivery-dashboard", None, pt)
item = [x for x in dash["items"] if x["id"] == oid_pk][0]
ok("قبل الإتمام: اسم المندوب ظاهر في لوحة الدليفري (%s)" % item.get("courier_name"), item.get("courier_name") == "مندوب الاختبار")
st, r = call("POST", "/provider/delivery-requests/%d/delivered" % oid_pk, {}, pt)
ok("الصيدلية أكدت التسليم (200) %s" % r, st == 200 and r.get("status") == "completed")
ok("إشعار اكتمال لطلب الصيدلية نفسها", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed' AND ref_id=?", pid, oid_pk)[0][0] == 1)
st, dash = call("GET", "/provider/delivery-dashboard", None, pt)
item = [x for x in dash["items"] if x["id"] == oid_pk][0]
ok("بعد الإتمام: اسم المندوب باقي في لوحة الدليفري (%s)" % item.get("courier_name"), item.get("courier_name") == "مندوب الاختبار")
ok("بعد الإتمام: الحالة completed", item.get("status") == "completed")
ok("بعد الإتمام: هاتف المندوب محجوب (%s)" % item.get("courier_phone"), item.get("courier_phone") is None)
st, pd = call("GET", "/provider/deliveries", None, pt)
rxrow = [x for x in pd if x["order_id"] == oid_rx][0]
ok("‏/api/provider/deliveries: اسم المندوب موجود بعد الإتمام (%s)" % rxrow.get("courier_name"), rxrow.get("courier_name") == "مندوب الاختبار")

# ---------- التكرار وحالات ما تتلمسش ----------
c2 = conn(sqlite3.Row)
provider_delivery.on_completed(c2, oid_rx); provider_delivery.on_completed(c2, oid_pk); c2.commit(); c2.close()
ok("إعادة الحساب ما تعملش إشعار تاني", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed'", pid)[0][0] == 2)
c3 = conn(sqlite3.Row)
now = int(time.time())
c3.execute("INSERT INTO prescriptions(customer_id,region_id,status,created_at) VALUES(?,?,'pending',?)", (cid, 3, now))
pend = c3.execute("SELECT last_insert_rowid()").fetchone()[0]
retry(lambda: c3.execute("INSERT INTO medical_delivery_links VALUES(?,?,?,?,?)", (999001, "prescription", pend, pid, now)))
provider_delivery.on_completed(c3, 999001); c3.commit(); c3.close()
ok("روشتة pending تفضل pending", sql("SELECT status FROM prescriptions WHERE id=?", pend)[0][0] == "pending")
c4 = conn(sqlite3.Row)
retry(lambda: c4.execute("INSERT INTO product_orders(customer_id,provider_id,items_json,items_total,dropoff_text,status,order_id,created_at,updated_at) VALUES(?,?,'[]',10,'عنوان','ready',?,?,?)", (cid, pid, 999002, now, now)))
provider_delivery.on_completed(c4, 999002); c4.commit(); c4.close()
ok("طلب منتجات مباشر: إشعار اكتمال للصيدلية", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed' AND ref_id=?", pid, 999002)[0][0] == 1)
_c0 = conn(); ok("طلب من غير صيدلية (بلا رابط) ما يرفعش استثناء", provider_delivery.on_completed(_c0, 888888) is None); _c0.close()

# ---------- (ج) تفاصيل طلب السلة للعميل فيها اسم المندوب ----------
c5 = conn()
retry(lambda: c5.execute("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,items_total,status,courier_id,fee,fare_status,delivery_code,search_started_at,created_at,updated_at) VALUES(?,3,'عنوان',50,'completed',?,30,'approved','123456',?,?,?)", (cid, coid, now, now, now)))
cart_oid = c5.execute("SELECT last_insert_rowid()").fetchone()[0]; c5.commit(); c5.close()
st, r = call("GET", "/cart/orders/%d" % cart_oid, None, ct)
ok("تفاصيل طلب السلة (200) %s" % (st,), st == 200)
ok("فيها courier_id=%s وcourier_name=%s" % (r.get("courier_id"), r.get("courier_name")), r.get("courier_id") == coid and r.get("courier_name") == "مندوب الاختبار")
ok("وشكل courier القديم لسه موجود", (r.get("courier") or {}).get("name") == "مندوب الاختبار")

print("ALL DELIVERY COMPLETION TESTS PASSED")
