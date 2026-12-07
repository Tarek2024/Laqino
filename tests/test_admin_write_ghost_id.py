import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""مسارات الكتابة الإدارية ما تردّش 200 على صف مش موجود (7 ديسمبر 2026).

كل مسار هنا بيتبعت بـid مش موجود (999999) وبجسم صالح. الصح: 404 (أو 409 لو الحالة متعارضة).
أي مسار بيرد 200 = عيب مؤكد: الأدمن يفتكر إنه عدّل حاجة وهي مش موجودة أصلًا.
الفحص ده هو اللي بيكشف العدد الحقيقي — المسح الستاتيكي مش بيشوف المسارات المكتوبة بـre.fullmatch.
"""
import os, json, tempfile, threading, time, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-admin404-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
GHOST = 999999

# (المسار، الجسم الصالح، وصف عربي) — كل المسارات بتحتاج id مش موجود
CASES = [
    ("/admin/orders/%d/cancel" % GHOST, {"reason": "فحص"}, "إلغاء طلب توصيل غير موجود"),
    ("/admin/orders/%d/reassign" % GHOST, {}, "إعادة تعيين طلب غير موجود"),
    ("/admin/orders/%d/complete" % GHOST, {"reason": "فحص"}, "إكمال إداري لطلب غير موجود"),
    ("/admin/orders/%d/assign" % GHOST, {"courier_id": GHOST, "expected_version": 0}, "تعيين مندوب على طلب غير موجود"),
    ("/admin/orders/%d/dispute-resolve" % GHOST, {"outcome": "customer", "reason": "فحص"}, "حل نزاع طلب غير موجود"),
    ("/admin/users/%d/role" % GHOST, {"role": "staff"}, "تغيير دور مستخدم غير موجود"),
    ("/admin/users/%d/suspend" % GHOST, {"reason": "فحص"}, "إيقاف مستخدم غير موجود"),
    ("/admin/users/%d/reset-code" % GHOST, {}, "كود استعادة لمستخدم غير موجود"),
    ("/admin/providers/%d/review" % GHOST, {"status": "approved"}, "اعتماد صيدلية غير موجودة"),
    ("/admin/providers/%d/settings" % GHOST, {"distribution_enabled": 1}, "إعدادات صيدلية غير موجودة"),
    ("/admin/couriers/%d/review" % GHOST, {"status": "approved"}, "اعتماد مندوب غير موجود"),
    ("/admin/couriers/%d/region" % GHOST, {"region_id": 3}, "تغيير منطقة مندوب غير موجود"),
    ("/admin/couriers/%d/vehicle-type" % GHOST, {"vehicle_type": "motorcycle"}, "تغيير مركبة مندوب غير موجود"),
    ("/admin/couriers/%d/wallet-adjust" % GHOST, {"amount": 10, "reason": "فحص"}, "تعديل محفظة مندوب غير موجود"),
    ("/admin/listings/%d/review" % GHOST, {"status": "approved"}, "اعتماد إعلان غير موجود"),
    ("/admin/listings/%d/feature" % GHOST, {"days": 3}, "تمييز إعلان غير موجود"),
    ("/admin/categories/%d/delete" % GHOST, {}, "حذف تصنيف غير موجود"),
    ("/admin/categories/%d/fields" % GHOST, {"key": "ghost_key", "label_ar": "حقل فحص", "type": "text"}, "إضافة حقل لتصنيف غير موجود"),
    ("/admin/regions/%d/active" % GHOST, {"is_active": 0}, "تفعيل/تعطيل منطقة غير موجودة"),
    ("/admin/regions/%d/coords" % GHOST, {"lat": 30.0, "lng": 31.0}, "إحداثيات منطقة غير موجودة"),
    ("/admin/topups/%d/review" % GHOST, {"status": "approved"}, "اعتماد شحن غير موجود"),
    ("/admin/prescriptions/%d/reject" % GHOST, {"reason": "فحص"}, "رفض روشتة غير موجودة"),
    ("/admin/prescriptions/%d/archive" % GHOST, {"reason": "فحص"}, "أرشفة روشتة غير موجودة"),
    ("/admin/exchange/%d/review" % GHOST, {"status": "approved"}, "مراجعة إعلان سوق غير موجود"),
    ("/admin/exchange/%d/takedown" % GHOST, {"reason": "فحص"}, "إزالة إعلان سوق غير موجود"),
    ("/admin/errors/%d/status" % GHOST, {"status": "seen"}, "تغيير حالة خطأ غير موجود"),
    ("/admin/chats/reports/%d/resolve" % GHOST, {"status": "resolved"}, "حل بلاغ محادثة غير موجود"),
    ("/admin/shop-types/%d/edit" % GHOST, {"name_ar": "نوع", "is_active": 1}, "تعديل نوع محل غير موجود"),
    ("/admin/shops/%d/review" % GHOST, {"status": "approved"}, "مراجعة محل غير موجود"),
    ("/admin/products/%d/review" % GHOST, {"status": "approved"}, "مراجعة منتج غير موجود"),
]

zero200 = []   # عيوب مؤكدة: رد 200 على صف مش موجود
soft = []      # مش 200 (سليم) بس الكود/الرسالة مش 404/409 — بند تحسين في mutate()
for path, body, desc in CASES:
    st, resp = call("POST", path, body, at)
    err = (resp or {}).get("error") if isinstance(resp, dict) else None
    if st == 200:
        zero200.append((desc, path, st, err))
    elif st not in (404, 409):
        soft.append((desc, path, st, err))
    print("%s %-3d %s  %s" % ("OK " if st in (404, 409) else ("BAD" if st == 200 else "~  "), st, desc, err or ""))

print()
print("مسارات مفحوصة: %d | ردت 200 على صف مش موجود: %d | ردت كود غير 404/409: %d" % (len(CASES), len(zero200), len(soft)))
for d, p, s_, e in zero200:
    print("  عيب 200: %s [%s] %s" % (d, p, e or ""))
for d, p, s_, e in soft:
    print("  كود/رسالة: %s [%s] -> %s %s" % (d, p, s_, e or ""))
assert not zero200, "مسارات إدارية بترد 200 على صف مش موجود: " + ", ".join(p for _, p, _, _ in zero200)
print("ALL PASS (لا مسار اداري بيرد 200 على id مش موجود)")
