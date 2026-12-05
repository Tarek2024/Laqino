import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# روشتة واحدة عليها أمر دليفري من صيدليتين: إتمام الأول ما يقفلش الروشتة، وإتمام التاني هو اللي يقفلها.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, base64, struct, zlib
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, provider_delivery
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % _srv.server_address[1]; DB = os.environ["LAQINO_DB"]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())

def ok(n, c): print(("PASS " if c else "FAIL ") + n); c or exit(1)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, name=None):
    call("POST", "/register", {"phone": ph, "name": name or ("u" + ph[-3:]), "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
def png(w=8, h=8):
    raw = b"".join(b"\x00" + b"\xff\x00\x00" * w for _ in range(h))
    def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
for k, v in (("rx_distribution_mode", "auto"), ("rx_claim_mode", "1"), ("rx_partial_delivery", "1")):
    sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)

def pharmacy(ph, name):
    t, uid = user(ph)
    call("POST", "/providers/apply", {"name_ar": name, "region_id": 3, "address": "عنوان"}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    call("POST", "/admin/providers/%d/settings" % uid, {"region_id": 3, "distribution_enabled": True}, at)
    return t, uid

t1, p1 = pharmacy("01055550001", "صيدلية أولى")
t2, p2 = pharmacy("01055550002", "صيدلية تانية")
ct, cid = user("01055550003")
_, coid = user("01055550004", "مندوب الاختبار")

fid = call("POST", "/files", {"data": base64.b64encode(png()).decode()}, ct)[1].get("id")
rx = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, ct)[1]["id"]
# البث التلقائي بيدي صلاحية الرؤية للصيدليتين؛ الأولى بتحجز (accept) والتانية بترد عرضها بدون حجز
st, r = call("POST", "/provider/prescriptions/%d/accept" % rx, {}, t1)
ok("الصيدلية الأولى قبلت وحجزت الروشتة (%s)" % (st,), st == 200)
st, r = call("POST", "/provider/prescriptions/%d/quote" % rx, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 1, "unit_price": 20}]}, t1)
ok("الأولى عرضت صنف (%s)" % (st,), st == 200)
# حجز الأولى ينتهي (مهلة/تنازل) فتستلم التانية وتقدّم عرضها — العميل بقى عنده عرضين ساريين على نفس الروشتة
sql("UPDATE rx_claims SET status='expired',released_at=? WHERE prescription_id=? AND status='active'", int(time.time()), rx)
sql("UPDATE rx_offers SET state='open' WHERE prescription_id=? AND provider_id=?", rx, p2)  # إعادة العرض بعد انتهاء الحجز (نفس ما يعمله عامل الحجز)
sql("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", rx, p2)  # صلاحية الرؤية اترجعت للصيدلية التانية (نفس ما بيعمله مسار التوصيل عند اختيار العميل)
st, r = call("POST", "/provider/prescriptions/%d/accept" % rx, {}, t2)
ok("الصيدلية التانية قبلت بعد انتهاء حجز الأولى (%s) %s" % (st, r if st != 200 else ""), st == 200)
st, r = call("POST", "/provider/prescriptions/%d/quote" % rx, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 1, "unit_price": 25}]}, t2)
ok("التانية عرضت صنف على نفس الروشتة (%s) %s" % (st, r if st != 200 else ""), st == 200)

st, d1 = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rx, "provider_id": p1, "dropoff_text": "شارع أ"}, ct)
ok("أمر دليفري من الصيدلية الأولى (201) %s" % d1, st == 201)
st, d2 = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rx, "provider_id": p2, "dropoff_text": "شارع ب"}, ct)
ok("أمر دليفري تاني من الصيدلية التانية على نفس الروشتة (201) %s" % d2, st == 201)
o1, o2 = d1["id"], d2["id"]
ok("الروشتة عندها أمرين لايف (%d)" % sql("SELECT COUNT(*) FROM medical_delivery_links WHERE source_type='prescription' AND source_id=?", rx)[0][0],
   sql("SELECT COUNT(*) FROM medical_delivery_links WHERE source_type='prescription' AND source_id=?", rx)[0][0] == 2)

# إتمام الأول
now = int(time.time())
sql("UPDATE delivery_orders SET status='awaiting_confirmation',courier_id=?,updated_at=? WHERE id=?", coid, now, o1)
st, r = call("POST", "/admin/orders/%d/complete" % o1, {"reason": "اختبار صيدليتين"}, at)
ok("الأول اتأكد (200) %s" % r, st == 200)
ok("الروشتة فضلت مفتوحة بعد إتمام الأول (%s)" % sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0], sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0] == "forwarded")
ok("إشعار الاكتمال وصل للصيدلية الأولى", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed' AND ref_id=?", p1, o1)[0][0] == 1)
ok("الصيدلية التانية ما استلمتش إشعار إتمام الأول", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed'", p2)[0][0] == 0)

# إتمام التاني
sql("UPDATE delivery_orders SET status='awaiting_confirmation',courier_id=?,updated_at=? WHERE id=?", coid, now + 1, o2)
st, r = call("POST", "/admin/orders/%d/complete" % o2, {"reason": "اختبار صيدليتين"}, at)
ok("التاني اتأكد (200) %s" % r, st == 200)
ok("الروشتة اتقفلت بعد إتمام آخر أمر لايف (%s)" % sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0], sql("SELECT status FROM prescriptions WHERE id=?", rx)[0][0] == "closed")
ok("إشعار الاكتمال وصل للصيدلية التانية", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='provider.delivery_completed' AND ref_id=?", p2, o2)[0][0] == 1)

# حالة ثالثة: أمر ملغي مش «لايف» — إتمام الوحيد اللايف يقفل
c = sqlite3.connect(DB); c.execute("INSERT INTO prescriptions(customer_id,region_id,status,created_at) VALUES(?,?,'forwarded',?)", (cid, 3, now)); rx2 = c.execute("SELECT last_insert_rowid()").fetchone()[0]
c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,delivery_code,fare_status) VALUES(?,3,'صيدلية','عنوان',0,0,?,?,?, '000000','none')", (cid, now, now, now)); dead = c.execute("SELECT last_insert_rowid()").fetchone()[0]
c.execute("UPDATE delivery_orders SET status='cancelled' WHERE id=?", (dead,))
c.execute("INSERT INTO medical_delivery_links VALUES(?,?,?,?,?)", (dead, "prescription", rx2, p1, now))
c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,delivery_code,fare_status) VALUES(?,3,'صيدلية','عنوان',0,0,?,?,?, '000001','none')", (cid, now, now, now)); alive = c.execute("SELECT last_insert_rowid()").fetchone()[0]
c.execute("UPDATE delivery_orders SET status='completed' WHERE id=?", (alive,))
c.execute("INSERT INTO medical_delivery_links VALUES(?,?,?,?,?)", (alive, "prescription", rx2, p1, now)); c.commit(); c.close()
_cc = sqlite3.connect(DB); _cc.row_factory = sqlite3.Row; provider_delivery.on_completed(_cc, alive); _cc.commit(); _cc.close()
ok("الأمر الملغي مش «لايف»: الروشتة اتقفلت بإتمام الأمر الوحيد الشغال (%s)" % sql("SELECT status FROM prescriptions WHERE id=?", rx2)[0][0], sql("SELECT status FROM prescriptions WHERE id=?", rx2)[0][0] == "closed")

print("ALL MULTI-DELIVERY RX CLOSE TESTS PASSED")
