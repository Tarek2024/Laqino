import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""مسح شامل: كل مسار كتابة إداري فيه id بيتبعت بـid مش موجود — ممنوع يرد 200.

الفكرة: أي مسار `/api/admin/...` فيه رقم صف = 999999 وبجسم {} وبـPOST. الجسم الفاضي ممكن
يترفض بـ400 (تحقق مدخلات) وده مقبول؛ المرفوض الوحيد إنه يرد 200 كأنه نجح.
المسارات اللي فيها بدائل/أجزاء اختيارية معقدة مش بتتولّد أوتوماتيك، وبتتطبع في تقرير عشان
حد يضيفها يدوي في test_admin_write_ghost_id.py (القائمة المنسّقة بأجسام صالحة).
"""
import os, re, json, tempfile, threading, glob, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-admin404sweep-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN"
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=20); return x.status, None
    except urllib.error.HTTPError as e:
        try: return e.code, (json.loads(e.read() or b"null") or {}).get("error")
        except Exception: return e.code, None

def login():
    r = urllib.request.Request(BASE + "/api/login", json.dumps({"phone": "01000000000", "password": "AdminPass123"}).encode(), {"Content-Type": "application/json"}, method="POST")
    return json.loads(urllib.request.urlopen(r, timeout=20).read())["token"]
at = login()

GHOST = "999999"
SUBS = [(r"\(\\d\+\)", GHOST), (r"\\d\+", GHOST), (r"\(\\d\{1,9\}\)", GHOST), (r"%s", GHOST),
        (r"\(front\|back\|selfie\)", "front"), (r"\(/publish\)\?", ""), (r"\(/delete\)\?", ""),
        (r"\(cancel\|assign\|complete\|shop-delivery\)", "cancel"), (r"\(cancel\|reassign\)", "cancel"),
        (r"\(complete\|reverse-commission\)", "complete"), (r"\(suspend\|activate\)", "suspend"),
        (r"\(review\|edit\)", "review"), (r"\(dashboard\|export\)", "dashboard"),
        (r"\(\[a-z0-9-\]+\)", "ghost-slug"), (r"\(\\d\+\)/\(\\d\+\)", GHOST + "/" + GHOST)]

pats = set()
for f in ["server.py"] + sorted(glob.glob("*.py")) + sorted(glob.glob("domains/*.py")):
    try: s = open(f, encoding="utf-8").read()
    except Exception: continue
    for m in re.finditer(r'r?"(/api/admin/[^"]{0,90})"', s):
        p = m.group(1)
        if "admin/" in p and re.search(r"\\d|%s|\(\(", p):
            pats.add(p)

paths, skipped = set(), set()
for p in sorted(pats):
    q = p
    for a, b in SUBS: q = re.sub(a, b, q)
    if re.search(r"[()|?*+\[\]\\]", q) or q.endswith("/"):
        skipped.add(p); continue
    paths.add(q)

# تحقق ذاتي: كل مسار مولّد لازم يطابق نمط موجود فعلًا في الكود، وإلا الـ404 بتاعه مش دليل على حاجة
def pat_re(p):
    return "^" + p.replace("%s", "[^/]+") + "$"
unmatched = [q for q in paths if not any(re.match(pat_re(p), q) for p in pats)]
assert not unmatched, "مسارات مولّدة مش بتطابق أي نمط في الكود (خطأ في التوليد): " + ", ".join(unmatched)

# تحقق إن مفيش صف اتغيّر: بصمة أعداد الجداول قبل وبعد
def counts():
    import sqlite3
    cn = sqlite3.connect(os.environ["LAQINO_DB"]); cn.isolation_level = None
    t = [r[0] for r in cn.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
    out = {n: cn.execute("SELECT count(*) FROM \"" + n + "\"").fetchone()[0] for n in t}
    cn.close(); return out
before = counts()

print("مسارات إدارية بـid اتجمعت: %d — اتولّد منها: %d — اتخطى (بدائل/اختياري): %d" % (len(pats), len(paths), len(skipped)))
bad = []
for p in sorted(paths):
    st, err = call("POST", p, {}, at)
    if st == 200:
        bad.append((p, err))
    print("%s %-3d %s" % ("BAD" if st == 200 else "ok ", st, p))
print()
print("ردّت 200 على id مش موجود: %d" % len(bad))
for p, e in bad: print("  عيب: %s %s" % (p, e or ""))
if skipped:
    print("\nمحتاجة كيس يدوي (في القائمة المنسّقة):")
    for p in sorted(skipped): print("  - %s" % p)
after = counts()
# قرار المالك (7 ديسمبر 2026، عبر main): error_log مستثنى من المقارنة وبس — سجل تشخيصي
# السيرفر بيكتب فيه كل 4xx على /api بالتصميم، فالـ404 اللي الفحص نفسه بيولّدها بتتسجل فيه.
# أي جدول تاني بيفضل داخل المقارنة. الـ77 فحص بتوع الـ404 زي ما هي.
DIAG_ONLY = {"error_log"}
if before.get("error_log") != after.get("error_log"):
    print("error_log زاد بالفحص (متوقع، مش جزء من المقارنة): %s -> %s" % (before.get("error_log"), after.get("error_log")))
changed = {k: (before[k], after[k]) for k in before if k not in DIAG_ONLY and before.get(k) != after.get(k)}
print("جداول اتغيّرت أعدادها بالفحص (من غير error_log): %d %s" % (len(changed), changed or ""))
assert not changed, "الفحص غيّر بيانات فعلية: %s" % changed
assert not bad, "مسارات بترد 200 على صف مش موجود: " + ", ".join(p for p, _ in bad)
print("\nALL PASS (المسح الشامل: مفيش 200 على id مش موجود)")
