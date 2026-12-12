import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تغيير قسم منتج قائم من لوحة الإدارة (١٢ ديسمبر ٢٠٢٦).
كل التأكيدات من برّه عبر HTTP + قراءة القاعدة: القسم بيتغير فعلًا، وباقي بيانات المنتج ما بتتلمسش،
والقسم الغلط (مش موجود / جذر مش قسم فرعي / مقفول) بيترفض من غير أي كتابة، وغير الأدمن بياخد 403.
المنتج هنا عرض صيدلية (product_offers) — نفس الصف اللي تبويب «منتجات الصيدليات» بيعرضه."""
import os, re, json, tempfile, threading, time, sqlite3, subprocess, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-pcat-")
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
now = int(time.time())

# شجرة الأقسام الطبية: جذر + قسمين فرعيين نشطين + قسم مقفول
root = c0.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(NULL,'medical','pcat-root','القسم الطبي',0,1)").lastrowid
cat_a = c0.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,'medical','pcat-a','مستحضرات تجميل',1,1)", (root,)).lastrowid
cat_b = c0.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,'medical','pcat-b','الأم والطفل',2,1)", (root,)).lastrowid
cat_off = c0.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,'medical','pcat-off','قسم مقفول',3,0)", (root,)).lastrowid
c0.commit()

# صيدلية معتمدة + عرض منتج قائم في القسم A
c0.execute("INSERT INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(960,'01000000960','صيدلية القسم','x','y','medical_provider',?,?)", (MK, now))
c0.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(960,'صيدلية القسم','pharmacy',?,'شارع','approved',?,0)", (MK, now))
offer = c0.execute("INSERT INTO product_offers(provider_id,category_id,title,brand,description,price,old_price,available,status,created_at,updated_at,confirmed_at) "
                   "VALUES(960,?,'كريم مرطب','براند','وصف المنتج',120,150,1,'pending',?,?,?)", (cat_a, now, now, now)).lastrowid
c0.commit()
before = dict(q1("SELECT * FROM product_offers WHERE id=?", offer))

srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
def tok(ph, pw="password1"):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": pw})
    return call("POST", "/login", {"phone": ph, "password": pw})[1]["token"]
cust = tok("01099990011")

# 1) القايمة بترجّع category_id (الواجهة بتعتمد عليه في اختيار القسم الحالي)
st, rows = call("GET", "/admin/products?status=pending", None, at)
mine = [x for x in rows if x["id"] == offer]
ok("قايمة منتجات الإدارة بترجّع category_id للاختيار الحالي", st == 200 and len(mine) == 1 and mine[0]["category_id"] == cat_a)

# 2) تغيير القسم
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_b}, at)
ok("تغيير القسم: 200 و changed=true", st == 200 and r.get("ok") is True and r.get("changed") is True and r.get("category_id") == cat_b)
ok("القسم الجديد مكتوب في القاعدة", q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)
after = dict(q1("SELECT * FROM product_offers WHERE id=?", offer))
touched = [k for k in ("title", "brand", "description", "price", "old_price", "available", "status", "provider_id", "created_at", "confirmed_at") if after[k] != before[k]]
ok("باقي بيانات المنتج ما اتلمستش (%s)" % (",".join(touched) or "لا شيء"), not touched)
ok("updated_at اتحدّث", after["updated_at"] >= before["updated_at"])
st, rows = call("GET", "/admin/products?status=pending", None, at)
mine = [x for x in rows if x["id"] == offer]
ok("القايمة بتعرض القسم الجديد باسمه", len(mine) == 1 and mine[0]["category_id"] == cat_b and mine[0]["category"] == "الأم والطفل")
aud = q1("SELECT detail FROM audit_log WHERE action='product.category' AND target=? ORDER BY id DESC LIMIT 1", str(offer))
ok("سطر في سجل التدقيق من القسم القديم للجديد", bool(aud) and json.loads(aud["detail"]) == {"from": cat_a, "to": cat_b})

# 3) نفس القسم تاني: 200 من غير كتابة ولا سطر جديد في السجل
n_aud = q1("SELECT COUNT(*) c FROM audit_log WHERE action='product.category'")["c"]
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_b}, at)
ok("نفس القسم: 200 و changed=false", st == 200 and r.get("changed") is False)
ok("نفس القسم: مفيش سطر تدقيق جديد", q1("SELECT COUNT(*) c FROM audit_log WHERE action='product.category'")["c"] == n_aud)

# 4) أقسام مرفوضة: مش موجود / جذر / مقفول / ناقص / نص
for name, body, cat in (
        ("قسم مش موجود", {"category_id": 999999}, None),
        ("جذر مش قسم فرعي", {"category_id": root}, None),
        ("قسم مقفول", {"category_id": cat_off}, None),
        ("من غير category_id", {}, None),
        ("قيمة نصية مش رقم", {"category_id": "abc"}, None)):
    st, r = call("POST", "/admin/products/%d/category" % offer, body, at)
    ok("مرفوض: " + name + " → 400", st == 400)
ok("الرفض ما كتبش حاجة (القسم لسه B)", q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)

# 5) الصلاحيات والوجود
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_a}, cust)
ok("عميل عادي → 403", st == 403 and q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)
st, r = call("POST", "/admin/products/999999/category", {"category_id": cat_a}, at)
ok("منتج غير موجود → 404", st == 404)
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_a}, None)
ok("بلا توكن → 401", st == 401)

# 6) الواجهة نفسها: تبويب «منتجات الصيدليات» في admin.html عبر test_ui_page_harness.js
H = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_page_harness.js")
def ui(steps):
    r = subprocess.run(["node", H, "admin", BASE, at, json.dumps(steps)], capture_output=True, text=True, timeout=120)
    if r.returncode: print(r.stderr[:600])
    return json.loads(r.stdout)
c0.execute("UPDATE product_offers SET category_id=? WHERE id=?", (cat_a, offer)); c0.commit()
out = ui([{"js": "tab='products';shell()", "wait": 1500, "snap": "v"}])
html = out.get("v") or ""
ok("تبويب المنتجات بيرسم اختيار القسم للمنتج", ('id="pkc%d"' % offer) in html)
ok("الاختيار بيفتح على القسم الحالي", ('<option value="%d" selected>' % cat_a) in html)
ok("الاختيار فيه أقسام طبية فرعية بس (مفيش الجذر ولا المقفول)", ('value="%d"' % root) not in html and ('value="%d"' % cat_off) not in html and ('value="%d"' % cat_b) in html)
ui([{"js": "tab='products';shell()", "wait": 1200},
    {"js": "document.getElementById('pkc%d').value='%d';pcat(%d)" % (offer, cat_b, offer), "wait": 1500}])
ok("الضغط على «تغيير القسم» بيحفظ فعلًا", q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)
ok("الشاشة ما رميتش أخطاء JS", not (out.get("errs") or []))

# 7) منتج منشور: فلتر الحالة في التبويب + نفس المسار بنفس التحقق والتدقيق
appr = c0.execute("INSERT INTO product_offers(provider_id,category_id,title,price,available,status,created_at,updated_at,confirmed_at) "
                  "VALUES(960,?,'شامبو منشور',80,1,'approved',?,?,?)", (cat_a, now, now, now)).lastrowid
c0.commit()
st, rows = call("GET", "/admin/products?status=all", None, at)
ids = {x["id"]: x for x in rows}
ok("status=all بيرجّع القيد والمنشور مع بعض", st == 200 and offer in ids and appr in ids)
ok("كل صف في status=all معاه حالته", ids.get(appr, {}).get("status") == "approved" and ids.get(offer, {}).get("status") == "pending")
st, rows = call("GET", "/admin/products?status=approved", None, at)
ok("status=approved بيرجّع المنشور بس", st == 200 and [x["id"] for x in rows] == [appr])
st, _ = call("GET", "/admin/products?status=bogus", None, at)
ok("حالة غير معروفة → 400", st == 400)
before_a = dict(q1("SELECT * FROM product_offers WHERE id=?", appr))
st, r = call("POST", "/admin/products/%d/category" % appr, {"category_id": cat_b}, at)
ok("تغيير قسم منتج منشور: 200 و changed=true", st == 200 and r.get("changed") is True)
after_a = dict(q1("SELECT * FROM product_offers WHERE id=?", appr))
ok("المنتج المنشور فضل منشور ونفس بياناته", after_a["category_id"] == cat_b and after_a["status"] == "approved"
   and all(after_a[k] == before_a[k] for k in ("title", "price", "available", "provider_id", "confirmed_at")))
ok("سطر تدقيق لتغيير قسم المنتج المنشور", q1("SELECT COUNT(*) c FROM audit_log WHERE action='product.category' AND target=?", str(appr))["c"] == 1)
st, _ = call("POST", "/admin/products/%d/category" % appr, {"category_id": 999999}, at)
ok("منتج منشور + قسم مش موجود → 400 وبدون تغيير", st == 400 and q1("SELECT category_id FROM product_offers WHERE id=?", appr)["category_id"] == cat_b)

# 8) الواجهة: فلتر الحالة
c0.execute("UPDATE product_offers SET category_id=? WHERE id IN (?,?)", (cat_a, offer, appr)); c0.commit()
out = ui([{"js": "window.PST='pending';tab='products';shell()", "wait": 1500, "snap": "v"}])
html = out.get("v") or ""
ok("الفلتر موجود والافتراضي «قيد المراجعة»", ('id="pst"' in html) and ('<option value="pending" selected>' in html))
ok("الافتراضي بيعرض القيد مش المنشور", ('id="pkc%d"' % offer) in html and ('id="pkc%d"' % appr) not in html)
ok("المنتج القيد معاه زرا النشر/الرفض", ('/admin/products/%d/review' % offer) in html)
out = ui([{"js": "tab='products';shell()", "wait": 900}, {"js": "pset('approved')", "wait": 1500, "snap": "v"}])
html = out.get("v") or ""
ok("«منشور» بيعرض المنتج المنشور باختيار قسمه", ('id="pkc%d"' % appr) in html and ('<option value="approved" selected>' in html))
ok("المنتج المنشور من غير أزرار نشر/رفض", ('/admin/products/%d/review' % appr) not in html)
out = ui([{"js": "tab='products';shell()", "wait": 900}, {"js": "pset('approved')", "wait": 1200},
          {"js": "document.getElementById('pkc%d').value='%d';pcat(%d)" % (appr, cat_b, appr), "wait": 1500, "snap": "v"}])
ok("تغيير قسم منتج منشور من الشاشة بيحفظ فعلًا", q1("SELECT category_id FROM product_offers WHERE id=?", appr)["category_id"] == cat_b)
ok("الفلتر فضل على «منشور» بعد الحفظ", ('<option value="approved" selected>' in (out.get("v") or "")))
ok("مفيش أخطاء JS في الشاشة", not (out.get("errs") or []))

# 9) تحويل category_id صارم: عشري أو نص عشري مرفوض، النص الرقمي الصحيح مقبول (مراجعة هالة ١٢ ديسمبر)
c0.execute("UPDATE product_offers SET category_id=? WHERE id=?", (cat_a, offer)); c0.commit()
# الكسر فوق قسم صالح فعلًا: الكود القديم int(cat_b+0.9) بيرجّع cat_b ويقبلها، فالتأكيد بيمسك الإصلاح مش مصادفة.
for name, val in (("كسر فوق قسم صالح %d.9" % cat_b, cat_b + 0.9), ("نص كسر \"%d.9\"" % cat_b, "%d.9" % cat_b),
                  ("نص كسر بمسافات \" %d.9 \"" % cat_b, " %d.9 " % cat_b),
                  ("true منطقي", True), ("قايمة", [cat_b])):
    st, _ = call("POST", "/admin/products/%d/category" % offer, {"category_id": val}, at)
    ok("مرفوض بصمت صفر: " + name + " → 400", st == 400)
ok("الرفض ما كتبش حاجة (القسم لسه A)", q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_a)
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": str(cat_b)}, at)
ok("نص رقمي صحيح مقبول", st == 200 and r.get("changed") is True and q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)

# 10) صلاحيات الموظف: staffperms حارس عام في server.py قبل التوزيع، مش جوه products.py
call("POST", "/register", {"phone": "01099990033", "name": "staff33", "password": "password1"})
sid = call("POST", "/login", {"phone": "01099990033", "password": "password1"})[1]["token"]
staff_id = call("GET", "/me", None, sid)[1]["id"]
c0.execute("UPDATE users SET role='staff' WHERE id=?", (staff_id,)); c0.commit()
staff = call("POST", "/login", {"phone": "01099990033", "password": "password1"})[1]["token"]
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_a}, staff)
ok("موظف بلا منح صريح: بيمشي زي باقي مسارات تبويب المنتجات (200)", st == 200 and r.get("changed") is True)
st, _ = call("POST", "/admin/staff-perms/%d" % staff_id, {"key": "products", "mode": "write", "allowed": False}, at)
ok("الأدمن منع منح الكتابة على تبويب المنتجات", st == 200)
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_b}, staff)
ok("موظف بلا منح كتابة على المنتجات → 403 وبدون تغيير", st == 403 and q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_a)
call("POST", "/admin/staff-perms/%d" % staff_id, {"key": "products", "mode": "write", "allowed": True}, at)
st, r = call("POST", "/admin/products/%d/category" % offer, {"category_id": cat_b}, staff)
ok("بمنح الكتابة → 200 والتغيير اتم", st == 200 and q1("SELECT category_id FROM product_offers WHERE id=?", offer)["category_id"] == cat_b)

print("ALL PASS")
