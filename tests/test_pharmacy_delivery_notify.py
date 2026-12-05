import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# إشعار الصيدلية عند طلب توصيل من ردّها على روشتة (POST /api/medical/delivery, source_type=prescription):
# صف إشعار delivery.rx_order للصيدلية + أثر order.rx_delivery في السجل + الأصناف في /api/provider/deliveries.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, base64
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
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
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
for k, v in (("rx_distribution_mode", "auto"), ("rx_claim_mode", "1"), ("rx_partial_delivery", "1")):
    sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)

# صيدلية معتمدة في منطقة 3
pt, pid = user("01077770001")
call("POST", "/providers/apply", {"name_ar": "صيدلية الاختبار", "region_id": 3, "address": "عنوان"}, pt)
call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)
call("POST", "/admin/providers/%d/settings" % pid, {"region_id": 3, "distribution_enabled": True}, at)

# عميل + روشتة
ct, cid = user("01077770002")
import struct, zlib
def png(w=8, h=8):
    raw = b"".join(b"\x00" + b"\xff\x00\x00" * w for _ in range(h))
    def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")
r = call("POST", "/files", {"data": base64.b64encode(png()).decode()}, ct)
fid = r[1].get("id") or r[1].get("file", {}).get("id")
if not fid: print("UPLOAD FAILED", r); exit(1)
rx = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": 3}, ct)[1]["id"]
acc = call("POST", "/provider/prescriptions/%d/accept" % rx, {}, pt)
if acc[0] != 200: print("ACCEPT FAILED", acc)
ok("الصيدلية قبلت الروشتة", acc[0] == 200)
ok("الصيدلية عرضت صنفين", call("POST", "/provider/prescriptions/%d/quote" % rx, {"send_mode": "full", "items": [{"name": "باراسيتامول 500", "qty": 2, "unit_price": 20}, {"name": "شراب فيتامين د", "qty": 1, "unit_price": 45}]}, pt)[0] == 200)

before = sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='delivery.rx_order'", pid)[0][0]
st, dl = call("POST", "/medical/delivery", {"source_type": "prescription", "source_id": rx, "provider_id": pid, "dropoff_text": "شارع الجيش"}, ct)
ok("طلب التوصيل اتعمل", st == 201)
oid = dl["id"]
rows = sql("SELECT kind,title,body,link,ref_type,ref_id FROM notifications WHERE user_id=? AND kind='delivery.rx_order'", pid)
ok("اتعمل صف إشعار واحد للصيدلية", len(rows) == 1 and before == 0)
k, title, body, link, rt, rid = rows[0]
ok("نوع الإشعار delivery.rx_order", k == "delivery.rx_order")
ok("العنوان عربي واضح", title == "طلب توصيل جديد من عميل")
ok("النص فيه رقم الطلب ورقم الروشتة", ("طلب رقم %d" % oid) in body and ("روشتة #%d" % rx) in body)
ok("link = provider", link == "provider")
ok("ref_type/ref_id على طلب التوصيل", rt == "delivery_order" and rid == oid)
ok("أثر في السجل order.rx_delivery", len(sql("SELECT 1 FROM audit_log WHERE action='order.rx_delivery' AND target=?", str(oid))) == 1)

st, pd = call("GET", "/provider/deliveries", None, pt)
item = [x for x in pd if x["order_id"] == oid][0]
ok("الصيدلية تشوف مرجع الروشتة", item.get("prescription_ref") == "روشتة #%d" % rx)
ok("الصيدلية تشوف الأصناف اللي عرضتها", [i["name"] for i in item.get("items") or []] == ["باراسيتامول 500", "شراب فيتامين د"])
ok("إجمالي الأصناف صح", abs((item.get("items_total") or 0) - 85.0) < 0.01)
ok("المندوب ما يشوفش أسماء أدوية (medicine_name فاضي)", item.get("medicine_name") is None)

# المسار القديم (استفسار دواء) ما اتعملوش إشعار من النوع الجديد
ok("مفيش إشعارات delivery.rx_order لحساب تاني", sql("SELECT COUNT(*) FROM notifications WHERE kind='delivery.rx_order' AND user_id!=?", pid)[0][0] == 0)
print("ALL PHARMACY DELIVERY NOTIFY TESTS PASSED")
