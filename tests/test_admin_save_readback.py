import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""قراءة-بعد-كتابة لكل مسار حفظ في اللوحة (7 ديسمبر 2026): مفيش endpoint بيرجع 200 وهو مش بيكتب.
كل حالة: POST → 200 → قراءة تانية (GET أو القاعدة) لازم تشوف القيمة الجديدة. ولو الـendpoint بيرجع
قيمة «ما اتغيرتش» بيتأكد إن القيمة القديمة لسه موجودة. + شاشة «مراقب الطلبات»: الدايرة مطفية
لازم تبان «الدايرة غير مفعّلة» حتى بالإنجليزي (كانت بتطلع «Not found»)."""
import os, json, tempfile, threading, time, sqlite3, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-readback-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
server.init("01000000000", "AdminPass123")
c0 = sqlite3.connect(server.DB); c0.row_factory = sqlite3.Row
def q1(sql, *a):
    r = c0.execute(sql, a).fetchone(); c0.commit(); return r
MK = q1("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1")["id"]
OT = (q1("SELECT id FROM regions WHERE level='markaz' AND is_active=1 AND id<>? ORDER BY id LIMIT 1", MK) or q1("SELECT id FROM regions WHERE id=?", MK))["id"]
now = int(time.time())
c0.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(960,'01000000960','صيدلية قراءة','x','y','medical_provider',?,?)", (MK, now))
c0.execute("INSERT OR IGNORE INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(960,'صيدلية قراءة','pharmacy',?,'ش','approved',?,0)", (MK, now))
c0.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(961,'01000000961','مندوب قراءة','x','y','courier',?,?)", (MK, now))
c0.execute("INSERT OR IGNORE INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(961,'approved',?,1,?)", (MK, now))
c0.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(962,'01000000962','مالك محل قراءة','x','y','customer',?,?)", (MK, now))
c0.execute("INSERT OR IGNORE INTO shops(id,owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(70,962,1,'محل قراءة','محل قراءة','ش','01000000962',?,'approved',1,?,?)", (MK, now, now))
c0.commit()
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(m, p, d=None, t=None, lang=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    if lang: h["X-Lang"] = lang
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]

# 1) إعدادات الدليفري
st, _ = call("POST", "/admin/delivery-settings", {"offer_timeout": 45, "search_timeout": 240, "heartbeat_ttl": 60, "neighbor_expand_secs": 90}, at)
got = call("GET", "/admin/delivery-settings", None, at)[1]
ok("إعدادات الدليفري: 200 والقراءة رجّعت نفس القيم", st == 200 and got["offer_timeout"] == 45 and got["search_timeout"] == 240 and got["heartbeat_ttl"] == 60 and got["neighbor_expand_secs"] == 90)
ok("إعدادات الدليفري مكتوبة في القاعدة", q1("SELECT value FROM settings WHERE key='offer_timeout'")[0] == "45")

# 2) توجيه الروشتات: مراكز + صيدليات + مهل
st, _ = call("POST", "/admin/rx/routing-settings", {"claim_mode": True, "routing_mode": "automatic", "claim_timeout_minutes": 15, "total_timeout_minutes": 90, "distribution_regions": [MK], "distribution_provider_ids": [960]}, at)
rs = call("GET", "/admin/rx/routing-settings", None, at)[1]
ok("توجيه الروشتات: 200 والقراءة رجّعت المركز", st == 200 and [int(x) for x in rs["distribution_regions"]] == [MK])
ok("توجيه الروشتات: المهل والوضع اتحفظوا", rs["settings"]["rx_claim_timeout_minutes"] == "15" and rs["settings"]["rx_total_timeout_minutes"] == "90" and rs["settings"]["rx_routing_mode"] == "automatic")
ok("توجيه الروشتات: الصيدلية اتفتحت للمشاركة في القاعدة", int(q1("SELECT distribution_enabled FROM providers WHERE user_id=960")[0]) == 1)

# 3) وضع التوزيع
st, body = call("POST", "/admin/rx/distribution-mode", {"mode": "manual"}, at)
ok("وضع التوزيع: 200 والقراءة رجّعت manual", st == 200 and call("GET", "/admin/rx/distribution-mode", None, at)[1]["mode"] == "manual")
call("POST", "/admin/rx/distribution-mode", {"mode": "auto"}, at)
ok("وضع التوزيع رجع auto", call("GET", "/admin/rx/distribution-mode", None, at)[1]["mode"] == "auto")

# 4) منطقة مندوب
st, _ = call("POST", "/admin/couriers/961/region", {"region_id": OT}, at)
ok("منطقة المندوب: 200 والقاعدة اتغيرت", st == 200 and int(q1("SELECT region_id FROM couriers WHERE user_id=961")[0]) == int(OT))
ok("منطقة المندوب: القراءة من اللوحة شايفاها", int([x for x in call("GET", "/admin/couriers?status=approved", None, at)[1] if x["user_id"] == 961][0]["region_id"]) == int(OT))

# 5) إعدادات صيدلية: منطقة + مشاركة + اسم إنجليزي
st, _ = call("POST", "/admin/providers/960/settings", {"region_id": OT, "distribution_enabled": False, "name_en": "Readback Pharmacy"}, at)
row = q1("SELECT region_id,distribution_enabled,name_en FROM providers WHERE user_id=960")
ok("إعدادات الصيدلية: 200 والقاعدة اتغيرت (منطقة/مشاركة/اسم)", st == 200 and int(row["region_id"]) == int(OT) and int(row["distribution_enabled"]) == 0 and row["name_en"] == "Readback Pharmacy")

# 6) نقل محل
st, body = call("POST", "/admin/shops/70/region", {"region_id": OT}, at)
ok("نقل المحل: 200 والقاعدة اتغيرت", st == 200 and int(q1("SELECT region_id FROM shops WHERE id=70")[0]) == int(OT))
st, body = call("POST", "/admin/shops/70/region", {"region_id": OT}, at)
ok("نقل المحل لنفس المنطقة: 200 وبيرجّع unchanged (مش بيدّعي كتابة)", st == 200 and body.get("unchanged") is True)

# 7) أنواع المركبات: إضافة + إيقاف
st, _ = call("POST", "/admin/vehicle-types", {"key": "readback-van", "name_ar": "فان قراءة"}, at)
ok("نوع مركبة جديد: 201 وظاهر في القراءة", st == 201 and any(x["key"] == "readback-van" for x in call("GET", "/admin/vehicle-types", None, at)[1]))
st, _ = call("POST", "/admin/vehicle-types/readback-van/toggle", {}, at)
ok("إيقاف النوع: 200 والقاعدة is_active=0", st == 200 and int(q1("SELECT is_active FROM vehicle_types WHERE key='readback-van'")[0]) == 0)

# 8) مراقب الطلبات: الدايرة مطفية = «غير مفعّلة» مش خطأ، بالإنجليزي كمان
st, body = call("GET", "/admin/community/requests?status=review&limit=50", None, at, "en")
ok("مراقب الطلبات (دايرة مطفية): 404 بكود not_found (%s %s)" % (st, body.get("code")), st == 404 and body.get("code") == "not_found")
c0.execute("INSERT INTO settings(key,value) VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'"); c0.commit()
st, body = call("GET", "/admin/community/requests?status=review&limit=50", None, at, "en")
ok("مراقب الطلبات (دايرة مفعّلة): 200 وقائمة فاضية", st == 200 and body == [])
try:
    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        try: b = p.chromium.launch()
        except Exception: print("SKIP browser part"); print("DONE"); raise SystemExit(0)
        c0.execute("UPDATE settings SET value='0' WHERE key='community_enabled'"); c0.commit()
        pg = b.new_context(viewport={"width": 390, "height": 780}, locale="en-GB").new_page()
        pg.goto(BASE + "/admin.html"); pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123")
        pg.click('button:has-text("دخول")'); pg.wait_for_selector("nav button", state="attached")
        pg.evaluate("window.LQ&&LQ.setLang&&LQ.setLang('en')")
        pg.evaluate("gotoTab('c_requests')"); pg.wait_for_timeout(900)
        txt = pg.inner_text("#v")
        ok("شاشة مراقب الطلبات بالإنجليزي: بتقول إن الدايرة مطفية مش «Not found» (%r)" % txt[:80], "community_enabled" in txt and "Not found" not in txt)
        b.close()
except ImportError:
    print("SKIP browser part (playwright not installed)")
print("DONE")
