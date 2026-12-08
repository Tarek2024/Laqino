import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# صلاحيات مسار تسعير الروشتة من ناحية السيرفر (مش حارس الواجهة):
# - من غير توكن 401، وحساب عميل 403، وصيدلية من غير access 404 (مش 200 ولا 500).
# - صيدلية معتمدة بس مش مخولة على الروشتة دي ما تشوفهاش في قايمتها.
# - حساب صيدلية مايشوفش روشتات العميل من /medical/prescriptions.
# - الروشتة المقفولة 404، والمنتهية الصلاحية 409.
# - الصيدلية المخولة فعلًا بتعدّي (200) — عشان الرفض فوق يبقى رفض حقيقي مش عطل عام.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"  # نفس اللي run_tests.sh بيعمله: مفيش تحقق واتساب في الاختبارات
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_sock = __import__("socket").socket(); _sock.bind(("127.0.0.1", 0)); PORT = _sock.getsockname()[1]; _sock.close()  # بورت حر مش ثابت (زي test_search_smart) عشان التستات المتوازية
BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))


def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]


seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
Z2 = Z["المجد 55"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]


def mkpharm(ph, nm, region=Z2):
    t, uid = user(ph)
    sql("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.0,31.0)",
        uid, nm, "pharmacy", region, "شارع " + nm, int(time.time()))
    return {"t": t, "uid": uid, "name": nm}


def mkrx(cust_id, *, status="forwarded", age_days=0, file_id=1):
    sql("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'x',?,?,'rx')",
        cust_id, Z2, file_id, status, int(time.time()) - age_days * 86400)
    return sql("SELECT MAX(id) FROM prescriptions")[0][0]


def grant(rid, pid):
    sql("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", rid, pid)


# وضع التسعير المباشر (من غير حجز) — بنختبر الصلاحيات، مش تدفّق الحجز.
sql("INSERT INTO settings(key,value) VALUES('rx_claim_mode','0') ON CONFLICT(key) DO UPDATE SET value='0'")
sql("INSERT INTO settings(key,value) VALUES('rx_auto_forward','0') ON CONFLICT(key) DO UPDATE SET value='0'")

P1 = mkpharm("01092000001", "صيدلية الشفاء")
P2 = mkpharm("01092000002", "صيدلية النور")
P3 = mkpharm("01092000003", "صيدلية بعيدة", region=3)
cust, cid = user("01092000010")

R1 = mkrx(cid); grant(R1, P1["uid"])                    # مخولة لـP1 بس
RCLOSED = mkrx(cid, status="closed"); grant(RCLOSED, P1["uid"])
REXP = mkrx(cid, age_days=30); grant(REXP, P1["uid"])

ITEMS = {"items": [{"name": "بنادول", "qty": 2, "unit_price": 15}], "send_mode": "full", "note": ""}

# 1) من غير توكن
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS)
ok("من غير توكن: 401", s == 401)

# 2) حساب عميل (مش صيدلية)
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS, cust)
ok("حساب عميل: 403 (مش صيدلية معتمدة)", s == 403 and "صيدلية" in json.dumps(b, ensure_ascii=False))

# 3) صيدلية معتمدة بس من غير access على الروشتة دي
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS, P2["t"])
ok("صيدلية بدون access: 404", s == 404)

# 4) صيدلية في منطقة تانية
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS, P3["t"])
ok("صيدلية في منطقة تانية: 404", s == 404)

# 5) القايمة: P2 مايشوفش الروشتة، وP1 يشوفها
l2 = call("GET", "/provider/prescriptions", None, P2["t"])[1]
ok("قايمة P2 مافيهاش الروشتة", all(int(r["id"]) != R1 for r in l2))
l1 = call("GET", "/provider/prescriptions", None, P1["t"])[1]
ok("قايمة P1 فيها الروشتة", any(int(r["id"]) == R1 for r in l1))

# 6) حساب صيدلية مايشوفش روشتات العميل
s, b = call("GET", "/medical/prescriptions", None, P1["t"])
rows = b if isinstance(b, list) else (b.get("items") or b.get("prescriptions") or [])
ok("حساب صيدلية: مفيش روشتات عميل من /medical/prescriptions", s in (200, 403) and (not isinstance(rows, list) or len(rows) == 0))

# 7) الروشتة المقفولة
s, b = call("POST", "/provider/prescriptions/%d/quote" % RCLOSED, ITEMS, P1["t"])
ok("روشتة مقفولة: 404", s == 404)

# 8) الروشتة المنتهية
s, b = call("POST", "/provider/prescriptions/%d/quote" % REXP, ITEMS, P1["t"])
ok("روشتة منتهية الصلاحية: 409", s == 409)

# 9) الصيدلية المخولة فعلًا بتعدّي
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS, P1["t"])
if s != 200: print("  DEBUG", s, json.dumps(b, ensure_ascii=False)[:300])
ok("الصيدلية المخولة: 200", s == 200)
row = sql("SELECT price FROM prescription_responses WHERE prescription_id=? AND provider_id=?", R1, P1["uid"])
ok("السعر المسجل = 2×15 = 30", bool(row) and int(row[0][0]) == 30)

# 10) بعد الرد: P2 لسه ممنوعة (الرد مش بيدّي صلاحية)
s, b = call("POST", "/provider/prescriptions/%d/quote" % R1, ITEMS, P2["t"])
ok("صيدلية بدون access بعد رد غيرها: لسه 404", s == 404)

print("ALL AUTHZ CHECKS PASSED")
