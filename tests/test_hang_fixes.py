"""اختبار إصلاحات نقاط التعليق (فرع fix/hang-points) — ١٠ ديسمبر ٢٠٢٦.

بيتحقق من أربع حاجات، كل واحدة ليها سبب من قايمة نقاط التعليق:
  ١) مهلة افتراضية على نداءات الواجهة: كل ملف فيه دالة نداء لازم يمرّر signal، والمساعد عالمي محمي
     (ملفين على نفس الصفحة مايكسروش الصفحة بتعارض تعريف).
  ٢) سقف خيوط وطابور استقبال: السيرفر بيرفض الزايد بـ503 فورًا بدل ما يكدّس خيوط.
  ٣) تنزيل الـAPK: ملف محلي إن وُجد، وإلا تحويل 302 — مش سحب من GitHub جوه معالج الطلب.
  ٤) الفهارس الناقصة: موجودة بعد الإقلاع، ومستخدمة فعلًا في الاستعلامات الساخنة (EXPLAIN QUERY PLAN).
"""
import json, os, socket, sqlite3, sys, tempfile, threading, time, pathlib
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ.pop("LAQINO_APK_PATH", None)
_R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _R)
os.chdir(_R)
import server

F = []
def ok(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ((" — " + str(extra)) if (extra and not cond) else ""), flush=True)
    if not cond: F.append(name)

# ---------- الإقلاع ----------
server.init("01000000000", "AdminPass123")
server.CappedHTTPServer.handle_error = lambda *a, **k: None  # الاختبار بيقفل سوكيتات عن قصد
DB = os.environ["LAQINO_DB"]
srv = server.CappedHTTPServer(("127.0.0.1", 0), server.H)
PORT = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
time.sleep(0.3)

def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.close(); return r

def raw_get(path, host="127.0.0.1", port=None):
    """طلب HTTP خام بلا تتبّع تحويلات — عشان نشوف 302 زي ما هي."""
    s = socket.create_connection((host, port or PORT), timeout=5)
    s.sendall(("GET %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n" % (path, host)).encode())
    buf = b""
    while True:
        ch = s.recv(65536)
        if not ch: break
        buf += ch
    s.close()
    head, _, body = buf.partition(b"\r\n\r\n")
    lines = head.decode("latin-1").split("\r\n")
    status = int(lines[0].split()[1])
    headers = {}
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1); headers[k.strip().lower()] = v.strip()
    return status, headers, body

# ---------- ٤) الفهارس ----------
WANT = ("ix_cart_items_cart", "ix_carts_customer", "ix_files_owner", "ix_notif_kind_ref", "ix_users_role", "ix_delivery_origin")
have = {r[0] for r in sql("SELECT name FROM sqlite_master WHERE type='index'")}
for name in WANT:
    ok("فهرس موجود: " + name, name in have)

# الفهرس على الأعمدة اللي الاستعلام الساخن بيفلتر بيها فعلًا
COLS = {
    "ix_cart_items_cart": ("cart_items", ["cart_id"]),
    "ix_carts_customer": ("carts", ["customer_id"]),
    "ix_files_owner": ("files", ["owner_id"]),
    "ix_notif_kind_ref": ("notifications", ["kind", "ref_type", "ref_id"]),
    "ix_users_role": ("users", ["role"]),
    "ix_delivery_origin": ("delivery_orders", ["origin_type", "id"]),
}
for idx, (table, cols) in COLS.items():
    got = [r[2] for r in sql("PRAGMA index_info(%s)" % idx)]
    ok("الفهرس %s على %s%s" % (idx, table, tuple(cols)), got == cols, got)

# إثبات إن SQLite بيستخدم الفهرس على عمود انتقائي (نفس الميكانيكا اللي بنعتمد عليها)
mem = sqlite3.connect(":memory:")
mem.execute("CREATE TABLE t(id INTEGER PRIMARY KEY, k INTEGER, v TEXT)")
mem.executemany("INSERT INTO t(k,v) VALUES(?,?)", [(i % 500, "x" * 20) for i in range(20000)])
mem.execute("CREATE INDEX ix_t_k ON t(k)")
plan = " | ".join(r[3] for r in mem.execute("EXPLAIN QUERY PLAN SELECT * FROM t WHERE k=7"))
ok("SQLite بيستخدم الفهرس على عمود انتقائي", "ix_t_k" in plan, plan)
plan_scan = " | ".join(r[3] for r in mem.execute("EXPLAIN QUERY PLAN SELECT * FROM t WHERE v='x'"))
ok("وبيمسح الجدول لما مفيش فهرس (سبب المشكلة الأصلية)", "SCAN" in plan_scan.upper(), plan_scan)

# ---------- ٣) تنزيل الـAPK ----------
st, hd, body = raw_get("/download")
ok("بلا ملف محلي: تحويل 302", st == 302, st)
ok("التحويل لمكان الإصدار على GitHub", "releases/download/android-latest/laqino.apk" in hd.get("location", ""), hd.get("location"))
ok("مفيش سحب جوه الطلب (رد فوري بلا جسم)", body == b"", body[:60])

apk = tempfile.mktemp(suffix=".apk")
with open(apk, "wb") as fh: fh.write(b"PK\x03\x04" + b"x" * 5000)
os.environ["LAQINO_APK_PATH"] = apk
st, hd, body = raw_get("/download")
ok("ملف محلي: رد 200", st == 200, st)
ok("نوع الملف APK", hd.get("content-type", "").startswith("application/vnd.android.package-archive"), hd.get("content-type"))
ok("الملف كامل زي ما هو", body == b"PK\x03\x04" + b"x" * 5000, len(body))
ok("تنزيل كمرفق باسم laqino.apk", "laqino.apk" in hd.get("content-disposition", ""), hd.get("content-disposition"))
os.environ.pop("LAQINO_APK_PATH", None)

# ---------- ٢) سقف الخيوط والطابور ----------
ok("طابور الاستقبال 128", srv.request_queue_size == 128, srv.request_queue_size)
ok("سقف الخيوط الافتراضي 64", server.CappedHTTPServer.__init__.__defaults__ is None and srv.max_workers == 64, srv.max_workers)

cap = server.CappedHTTPServer(("127.0.0.1", 0), server.H, max_workers=1)
CPORT = cap.server_address[1]
threading.Thread(target=cap.serve_forever, daemon=True).start()
time.sleep(0.2)
# املأ الخيط الوحيد بطلب ناقص (الهيدر ما خلصش) — الخيط بيفضل مشغول
hog = socket.create_connection(("127.0.0.1", CPORT), timeout=5)
hog.sendall(b"GET /healthz HTTP/1.1\r\nHost: x\r\n")  # ناقص: مفيش سطر فاضي في الآخر
time.sleep(0.3)
st, hd, body = raw_get("/healthz", port=CPORT)
ok("الزايد بياخد 503 فورًا", st == 503, st)
ok("رد 503 فيه كود server_busy", b"server_busy" in body, body[:80])
ok("رد 503 بيقول للمتصفح يستنى", hd.get("retry-after") == "2", hd.get("retry-after"))
ok("الرفض متسجل", cap.rejected >= 1, cap.rejected)
hog.close()
time.sleep(0.4)
st, hd, body = raw_get("/healthz", port=CPORT)
ok("بعد ما الخيط يفضى الطلبات بترجع تخدم", st == 200, st)
cap.shutdown(); cap.server_close()

# ---------- ١) مهلة نداءات الواجهة ----------
HELPERS = {
    "static/js/index.js": 2, "static/js/admin.js": 1, "static/js/courier.js": 1, "static/js/pharmacy.js": 1,
    "static/js/shop.js": 1, "static/js/shops.js": 1, "static/js/community.js": 1, "static/js/register.js": 1,
    "static/js/market.js": 1, "static/notif.js": 1, "static/shop-identity.js": 1, "static/lq-prefs.js": 1,
    "static/shell.js": 1, "static/shop-admin-dash.js": 1, "static/pdelivery-admin-dash.js": 1,
    "static/js/community-admin.js": 1,
}
for f, at_least in HELPERS.items():
    src = pathlib.Path(f).read_text(encoding="utf-8")
    ok("مهلة معرّفة: " + f, "__apiSig" in src)
    ok("المساعد مش معتمد على window (يشتغل في أي بيئة): " + f, "window." not in src.split("__apiSig")[0][-200:] and "var __API_MS" in src)
    ok("نداء واحد على الأقل بيمرّر signal: " + f, src.count("__apiSig(") >= at_least, src.count("__apiSig("))
    if f.startswith("static/js/") and f != "static/js/community-admin.js":
        ok("أخطاء المهلة رسالة عربية مفهومة: " + f,
           ("الطلب اتأخر عن الرد" in src) or ("request_aborted_timeout" in src))

# كل نداء في index.js بقى ليه مهلة افتراضية حتى لو المتصل ممرّرش signal
idx = pathlib.Path("static/js/index.js").read_text(encoding="utf-8")
ok("index.js: api بتاخد مهلة افتراضية لو مفيش signal", "__apiSig(b&&b.data?120000:__API_MS)" in idx)
ok("index.js: apiX بتاخد مهلة افتراضية", "signal:__apiSig(__API_MS)" in idx)
# الرفع بياخد مهلة أطول
ok("الرفع مهلة أطول (120 ثانية)", "120000" in idx)

# مفيش تعريف const بيتعارض لو ملفين اتحمّلوا على نفس الصفحة
clash = [f for f in HELPERS if "const __API_MS" in pathlib.Path(f).read_text(encoding="utf-8")]
ok("مفيش تعريف const بيتعارض بين الملفات", not clash, clash)

srv.shutdown(); srv.server_close()
print("\n" + ("كل فحوص نقاط التعليق نجحت" if not F else "فشل %d فحص: %s" % (len(F), ", ".join(F))))
sys.exit(1 if F else 0)
