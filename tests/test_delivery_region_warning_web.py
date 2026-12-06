import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""الويب: اختلاف منطقة التوصيل بقى تحذير جوه رد 201 (region_mismatch) مش 409.
الصفحة لازم تقرا التحذير من الرد وتعرضه للعميل، والطلب يكمل عادي. DOM وهمي في node، مش متصفح."""
import os, sys, json, threading, time, tempfile, subprocess, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, lv, slug, nm, lat=None, lng=None):
    if lv == "zone": return legacy_zone(pid, slug, nm, 1, lat, lng)
    d = {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": True}
    if lat is not None: d.update(lat=lat, lng=lng)
    s, r = call("POST", "/admin/regions", d, at); assert s == 201, (s, r); return r["id"]
G = region(ROOT, "governorate", "wr-gov", "محافظة التحذير")
M = region(G, "markaz", "wr-markaz", "مركز التحذير", 30.0, 31.0)
region(M, "zone", "wr-alpha", "قرية ألفا", 30.0, 31.0)
region(M, "zone", "wr-beta", "قرية بيتا", 30.9, 31.9)
call("POST", "/register", {"phone": "01197000201", "name": "عميل التحذير", "password": "password1"})
tok = call("POST", "/login", {"phone": "01197000201", "password": "password1"})[1]["token"]
s, r = call("POST", "/delivery/orders", {"region_id": 3, "vehicle_type": "motorcycle", "pickup_text": "شارع الاستلام", "dropoff_text": "عنوان التسليم",
                                         "dropoff_lat": 30.9, "dropoff_lng": 31.9, "request_key": "wr-api-1"}, tok)
ok("السيرفر بيرجّع 201 وفيه region_mismatch (%s)" % (s,), s == 201 and isinstance(r.get("region_mismatch"), dict) and r["region_mismatch"].get("code") == "REGION_MISMATCH")
ok("التحذير فيه اسم المنطقة المختارة ومنطقة الـGPS", bool((r.get("region_mismatch") or {}).get("selected_region_name")) and bool((r.get("region_mismatch") or {}).get("gps_region_name")))
HN = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_page_harness.js")
def page(steps):
    o = subprocess.run(["node", HN, "index", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    if o.returncode != 0: print(o.stdout[-800:], o.stderr[-800:], flush=True)
    return json.loads(o.stdout)
fill = ("document.getElementById('vt').value='motorcycle';document.getElementById('pk').value='شارع الاستلام';"
        "document.getElementById('dr').value='عنوان التسليم';crypto={randomUUID:()=>'rk-wr-web-'+Math.random()};")
withgps = page([{"js": "go(2)", "wait": 700},
                {"js": fill + "window.LaqLoc={pinFields:()=>({dropoff_lat:30.9,dropoff_lng:31.9})};", "wait": 200},
                {"js": "order()", "wait": 2500, "snap": "v"}])
out = withgps.get("v") or ""
ok("الطلب اتعمل فعلاً (رسالة النجاح ظاهرة)", "تم إنشاء الطلب" in out)
ok("تحذير اختلاف المنطقة ظاهر للعميل", "تنبيه" in out and "مركز التحذير" in out and "الرياض" in out)  # قرار 6 ديسمبر: GPS بيرجع المركز مش المنطقة القديمة
nogps = page([{"js": "go(2)", "wait": 700}, {"js": fill, "wait": 200}, {"js": "order()", "wait": 2500, "snap": "v"}])
ok("بدون دبوس GPS: الطلب اتعمل ومفيش تحذير", "تم إنشاء الطلب" in (nogps.get("v") or "") and "تنبيه" not in (nogps.get("v") or ""))
print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
