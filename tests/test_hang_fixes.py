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
# قرار ١١ ديسمبر 2026 (مراجعة كريم): /download يفضل بروكسي زي الأصل — مفيش تحويل 302 للمتصفح.
# بلا ملف محلي، السيرفر بيسحب الملف من مكان الإصدار ويسلّمه؛ ولو السحب فشل بيرجّع خطأ واضح 503.
st, hd, body = raw_get("/download")
ok("بلا ملف محلي: مفيش تحويل 302 لمكان الاستضافة", st != 302 and not hd.get("location"), (st, hd.get("location")))
ok("الرد إما الملف نفسه (200) أو خطأ واضح (503)", st in (200, 503), st)
if st == 503:
    ok("رسالة الخطأ عربية وواضحة للزائر", "تعذّر تحميل التطبيق" in body.decode("utf-8", "ignore"), body[:80])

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

# ---------- ٧) فحص مراجع الملف: استعلام واحد بدل استعلام لكل جدول ----------
def old_file_refs(c, fid):
    """النسخة القديمة زي ما كانت بالحرف — مرجع للمقارنة (fail-closed برضه)."""
    refs = []
    try: tabs = [r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
    except Exception: return None
    for t in tabs:
        try: cols = [r[1] for r in c.execute("PRAGMA table_info(%s)" % t)]
        except Exception: return None
        for col in cols:
            if col == "file_id" or col.endswith("_file_id"):
                try:
                    if c.execute("SELECT 1 FROM %s WHERE %s=? LIMIT 1" % (t, col), (fid,)).fetchone(): refs.append("%s.%s" % (t, col))
                except Exception: return None
    return refs

conn = sqlite3.connect(DB); conn.row_factory = sqlite3.Row
conn.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at,status) VALUES('01000007777','refs','x','y','customer',3,0,'active')")
uid = conn.execute("SELECT id FROM users WHERE phone='01000007777'").fetchone()[0]
conn.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,0)", (uid, "a.jpg", "image/jpeg", 10))
fid_used = conn.execute("SELECT id FROM files WHERE path='a.jpg'").fetchone()[0]
conn.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,0)", (uid, "b.jpg", "image/jpeg", 10))
fid_free = conn.execute("SELECT id FROM files WHERE path='b.jpg'").fetchone()[0]
conn.execute("INSERT INTO listings(user_id,title,description,price,status,category_id,region_id,created_at) VALUES(?,?,?,?,?,?,?,0)",
             (uid, "إعلان", "وصف", 10, "approved", 1, 3))
lid = conn.execute("SELECT id FROM listings WHERE title='إعلان'").fetchone()[0]
conn.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,0,0)", (lid, fid_used))
conn.commit()

# نفس النتيجة بالحرف زي النسخة القديمة
for fid, label in ((fid_used, "ملف مستخدم"), (fid_free, "ملف مش مستخدم"), (999999, "ملف مش موجود")):
    got, want = server.file_refs(conn, fid), old_file_refs(conn, fid)
    ok("مراجع الملف (%s): نفس نتيجة النسخة القديمة" % label, got == want, (got, want))
ok("ملف مستخدم: بيترصد مرجعه", "listing_images.file_id" in (server.file_refs(conn, fid_used) or []), server.file_refs(conn, fid_used))
ok("ملف مش مستخدم: مفيش مراجع (قايمة فاضية مش None)", server.file_refs(conn, fid_free) == [], server.file_refs(conn, fid_free))

# عدد نداءات الاستعلام من بايثون (ده اللي بيكلّف: كل نداء round-trip مستقل).
# القديم: نداء لكل جدول (~١٢٢). الجديد: نداء واحد للبصمة + واحد للأعمدة أول مرة، وبعدها واحد بس.
class _Counting:
    def __init__(self, conn): self._c, self.n = conn, 0
    def execute(self, *a, **k): self.n += 1; return self._c.execute(*a, **k)
    def __getattr__(self, name): return getattr(self._c, name)

server._FILE_REFS_CACHE = None            # بارد فعليًا: أول استخدام في العملية
cc = _Counting(conn)
server.file_refs(cc, fid_used)
cold = cc.n
cc.n = 0
server.file_refs(cc, fid_free)
warm = cc.n
cc.n = 0
old_file_refs(cc, fid_used)
old_n = cc.n
ok("أول فحص: ٣ نداءات بس (بصمة + أعمدة + استعلام المراجع) مش نداء لكل جدول", cold == 3, cold)
ok("الفحص بعده: نداءين بس (بصمة المخطط + استعلام المراجع)", warm == 2, warm)
ok("النسخة القديمة كانت بتعمل نداء لكل جدول", old_n > 100, old_n)

# الاتصال الحقيقي اللي الطلبات بتستخدمه: مقفول بـDDL lock (core/guarded_sqlite.py).
# الفحص القديم كان بيعتمد على PRAGMA schema_version، والقفل بيرفضه — فالاختبار ده بيمنع رجوع العيب.
gconn = server.db()
ok("فحص المراجع شغال على اتصال الطلبات المقفول (server.db)", server.file_refs(gconn, fid_used) == old_file_refs(conn, fid_used), server.file_refs(gconn, fid_used))
ok("ومرجع الملف المستخدم لسه بيترصد على الاتصال المقفول", "listing_images.file_id" in (server.file_refs(gconn, fid_used) or []))
ok("وملف مش مستخدم قايمة فاضية على الاتصال المقفول", server.file_refs(gconn, fid_free) == [])
gconn.close()

# الكاش مايخفيش مرجع جديد: جدول جديد فيه عمود *_file_id لازم يترصد فورًا
conn.execute("CREATE TABLE zz_refs_probe(thing_file_id INTEGER)")
conn.execute("INSERT INTO zz_refs_probe(thing_file_id) VALUES(?)", (fid_free,))
conn.commit()
ok("جدول جديد بعمود مرجع: بيترصد بعد تغيير المخطط", "zz_refs_probe.thing_file_id" in (server.file_refs(conn, fid_free) or []), server.file_refs(conn, fid_free))
conn.execute("DROP TABLE zz_refs_probe"); conn.commit()

# fail-closed: قاعدة مش متاحة = None (مش قايمة فاضية)
dead = sqlite3.connect(DB); dead.close()
ok("فشل الفحص بيرجع None (fail-closed) مش قايمة فاضية", server.file_refs(dead, fid_free) is None, server.file_refs(dead, fid_free))
conn.close()

# ---------- ٦) خطط التنفيذ على الاستعلامات الحقيقية (مش استعلام مصنوع) ----------
# الفحص الأول كان بيثبت إن SQLite بيستخدم فهرس على جدول مصنوع. ده مش مسار الإنتاج: المهم إن
# الاستعلام المكتوب في الكود نفسه هو اللي بيستخدم الفهرس. هنا بنتأكد إن نص الاستعلام لسه موجود
# في الملف اللي بيشغّله (فالاختبار مايقدّمش نفسه لو الاستعلام اتغيّر)، وبعدها نعمل EXPLAIN عليه
# على قاعدة فيها بيانات.
conn2 = sqlite3.connect(DB); conn2.row_factory = sqlite3.Row
conn2.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at,status) VALUES('01000008888','q','x','y','admin',3,0,'active')")
q_uid = conn2.execute("SELECT id FROM users WHERE phone='01000008888'").fetchone()[0]
conn2.execute("INSERT INTO carts(customer_id,updated_at) VALUES(?,0)", (q_uid,))
q_cart = conn2.execute("SELECT id FROM carts WHERE customer_id=?", (q_uid,)).fetchone()[0]
conn2.executemany("INSERT INTO cart_items(cart_id,kind,source_id,item_id,qty,created_at) VALUES(?,?,?,?,1,0)",
                  [(q_cart, 'shop', 1, i) for i in range(500)])
conn2.executemany("INSERT INTO notifications(user_id,kind,title,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,0)",
                  [(q_uid, 'admin.rx_direct_stuck', 't', 'prescription', i) for i in range(500)])
conn2.commit()

REAL = [
    ("cart.py", "SELECT * FROM cart_items WHERE cart_id=? AND kind='shop' ORDER BY id", "ix_cart_items_cart", (q_cart,)),
    # ملاحظة: carts.customer_id عنده UNIQUE أصلاً، فالمخطط بيستخدم sqlite_autoindex_carts_1
    # بدل ix_carts_customer (الفهرس المضاف مكرر — تكلفة كتابة بلا فايدة، مسجّل في تقرير المراجعة).
    ("cart.py", "SELECT * FROM carts WHERE customer_id=?", "index", (q_uid,)),
    ("domains/account.py", "SELECT id,path FROM files WHERE owner_id=?", "ix_files_owner", (q_uid,)),
    ("domains/fcm.py", "SELECT id FROM users WHERE role='admin'", "ix_users_role", ()),
    ("rx.py", "SELECT 1 FROM notifications WHERE kind='admin.rx_direct_stuck' AND ref_type='prescription' AND ref_id=? AND body LIKE ?",
     "ix_notif_kind_ref", (1, "%x%")),
]
for src_file, sql_text, index_name, params in REAL:
    src = pathlib.Path(src_file).read_text(encoding="utf-8")
    ok("الاستعلام لسه في الكود زي ما هو: %s" % index_name, sql_text in src, src_file)
    plan = " | ".join(r[3] for r in conn2.execute("EXPLAIN QUERY PLAN " + sql_text, params))
    ok("الاستعلام الحقيقي بيستخدم فهرس (%s)" % index_name, index_name in plan, plan)

plan = " | ".join(r[3] for r in conn2.execute("EXPLAIN QUERY PLAN SELECT * FROM delivery_orders WHERE origin_type=? ORDER BY id DESC LIMIT 10", ("provider_pickup",)))
ok("استعلام الدليفري بفلتر origin_type بيستخدم ix_delivery_origin", "ix_delivery_origin" in plan, plan)
ok("ونص الاستعلام في provider_delivery.py", "WHERE o.origin_type=?" in pathlib.Path("provider_delivery.py").read_text(encoding="utf-8"))
conn2.close()

# ---------- ٧) سلوك المهلة نفسه في الكود اللي المتصفح بيحمّله ----------
# مش فحص نص: بناخد تعريف __apiSig بالحرف من static/js/index.js ونشغّله في node، ونتأكد إن
# الإشارة اللي بترجع بتلغي النداء بعد المهلة فعلًا (ده اللي بيوقّف السبينر في المتصفح).
import json as _json, shutil, subprocess as _sp
js_src = pathlib.Path("static/js/index.js").read_text(encoding="utf-8")
line = next((l for l in js_src.splitlines() if l.startswith("var __API_MS=")), "")
ok("تعريف __apiSig موجود في الملف اللي المتصفح بيحمّله", "__apiSig=function(ms)" in line, line[:60])
node = shutil.which("node")
if node and line:
    script = line + """
const sig = __apiSig(40);
if (!sig) { console.log(JSON.stringify({no_signal: true})); process.exit(0); }
const before = sig.aborted;
setTimeout(() => console.log(JSON.stringify({before: before, after: sig.aborted})), 150);
"""
    r = _sp.run([node, "-e", script], capture_output=True, text=True, timeout=30)
    ok("node شغّل تعريف المهلة من غير أخطاء", r.returncode == 0, (r.returncode, r.stderr[-200:]))
    if r.returncode == 0:
        res = _json.loads(r.stdout.strip().splitlines()[-1])
        if res.get("no_signal"):
            print("SKIP البيئة دي مالهاش AbortController — سلوك المهلة ما اتفحصش", flush=True)
        else:
            ok("الإشارة مش ملغية قبل المهلة", res["before"] is False, res)
            ok("والإشارة بتتلغي بعد المهلة (النداء بيتقطع فعلًا)", res["after"] is True, res)
else:
    print("SKIP node مش موجود — سلوك المهلة ما اتفحصش", flush=True)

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
