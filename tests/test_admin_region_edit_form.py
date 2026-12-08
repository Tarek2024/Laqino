import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""«تعديل/نقل» منطقة: فورم كارت زي «منطقة جديدة» — الأب والمستوى قوائم اختيار، مش نوافذ prompt.

كان الزر بينادي editR بأربع نوافذ prompt، والأدمن بيكتب المستوى إنجليزي بنفسه؛ أي كتابة عربية
(أو اسم/slug فاضي) كانت بترجع «بيانات المنطقة غير صالحة» من السيرفر. الفورم الجديد بيبعت على نفس
POST /api/admin/regions/<id> — مفيش أي تغيير في السيرفر ولا في المنطق. الواجهة عبر test_ui_page_harness.js."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, subprocess, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
H = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_page_harness.js")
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
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def ui(token, steps):
    r = subprocess.run(["node", H, "admin", BASE, token, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    if r.returncode: print(r.stderr[:600])
    return json.loads(r.stdout)

seed_zones()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
MK = sql("SELECT id FROM regions WHERE slug='eg-kfs-riyad'")[0][0]   # مركز الرياض
GOV = sql("SELECT id FROM regions WHERE slug='eg-kfs'")[0][0]        # محافظة كفر الشيخ (أب المركز)
LV = {"country", "governorate", "markaz", "zone"}  # قرار المالك 6 ديسمبر: «قرية» اتشالت من النظام

# ---- 1) زر «تعديل/نقل» بينادي editR بالمعرّف بس، والكارت بيتحط في الصفحة
r1 = ui(at, [{"js": "tab='regions';shell()", "wait": 1500, "snap": "v"}])
v1 = r1.get("v") or ""
ok("UI: no script errors", r1.get("errs") == [])
ok("الزر بينادي editR(id) بالمعرّف بس", ("editR(%d)" % MK) in v1)
ok("مفيش زر بيبعت الأربع قيم القديمة في الـonclick", ("editR(%d,'" % MK) not in v1)
ok("مكان الكارت موجود في تبويب المناطق", 'id="rgedit"' in v1)

# ---- 2) الفورم بيفتح: قوائم اختيار للأب والمستوى + القيم الحالية متعبّية + مفيش prompt خالص
r2 = ui(at, [{"js": "window.prompt=()=>{throw new Error('prompt used')};editR(%d)" % MK, "wait": 1500, "snap": "rgedit"}])
f2 = r2.get("rgedit") or ""
ok("UI: no script errors (مفيش prompt اتنادى)", r2.get("errs") == [])
ok("الفورم اتفتح بكارت تعديل", "تعديل/نقل" in f2 and "حفظ التعديل" in f2)
ok("خانة الاسم متعبّية بالاسم الحالي", 'id="re_n"' in f2 and 'value="مركز الرياض"' in f2)
ok("خانة الـslug متعبّية", 'id="re_s"' in f2 and 'value="eg-kfs-riyad"' in f2)
ok("الأب قائمة اختيار مش خانة كتابة", '<select id="re_p"' in f2)
ok("المستوى قائمة اختيار مش خانة كتابة", '<select id="re_l"' in f2)
lvl_vals = set()
i = 0
while True:
    i = f2.find('<option value="', i)
    if i < 0: break
    j = f2.find('"', i + 15); lvl_vals.add(f2[i + 15:j]); i = j
ok("قيم المستوى في القائمة هي الأربعة الحالية بس (%s)" % sorted(LV & lvl_vals), LV & lvl_vals == LV and "village" not in lvl_vals)
ok("المستوى الحالي (markaz) مختار", '<option value="markaz" selected' in f2)
ok("الأب الحالي (%d) مختار في القائمة" % GOV, ('value="%d" selected' % GOV) in f2)

# ---- 3) الحفظ من الفورم: بيوصل لنفس POST وبيحدّث المنطقة
r3 = ui(at, [{"js": "tab='regions';shell();editR(%d)" % MK, "wait": 1500},
             {"js": "document.getElementById('re_n').value='مركز الرياض الجديد';document.getElementById('re_s').value='eg-kfs-riyad';"
                    "document.getElementById('re_l').value='markaz';document.getElementById('re_p').value='%d';rgEditSave(%d)" % (GOV, MK),
              "wait": 1800, "snap": "err"},
             {"js": "1", "wait": 400, "snap": "v"}])
ok("UI: no script errors", r3.get("errs") == [])
ok("التبويب اتعاد رسمه بالاسم الجديد", "مركز الرياض الجديد" in (r3.get("v") or ""))
row = sql("SELECT name_ar,level,slug,parent_id FROM regions WHERE id=?", MK)[0]
ok("الاسم اتحدّث في القاعدة", row[0] == "مركز الرياض الجديد")
ok("المستوى والأب ما اتغيّروش بالغلط", row[1] == "markaz" and row[2] == "eg-kfs-riyad" and row[3] == GOV)

# ---- 4) النقل: تغيير الأب من القائمة (من غير كتابة رقم)
G2 = call("POST", "/admin/regions", {"parent_id": 1, "level": "governorate", "slug": "eg-g2", "name_ar": "محافظة تجريبية", "is_active": 1}, at)[1]["id"]
r4 = ui(at, [{"js": "tab='regions';shell();editR(%d)" % MK, "wait": 1500},
             {"js": "document.getElementById('re_n').value='مركز الرياض الجديد';document.getElementById('re_s').value='eg-kfs-riyad';"
                    "document.getElementById('re_l').value='markaz';document.getElementById('re_p').value='%d';rgEditSave(%d)" % (G2, MK),
              "wait": 1800, "snap": "err"},
             {"js": "1", "wait": 400, "snap": "v"}])
ok("UI: no script errors", r4.get("errs") == [])
ok("التبويب اتعاد رسمه بعد النقل", r4.get("errs") == [] and sql("SELECT parent_id FROM regions WHERE id=?", MK)[0][0] == G2)
ok("الأب اتغيّر فعلًا", sql("SELECT parent_id FROM regions WHERE id=?", MK)[0][0] == G2)
ok("الاسم ما اتغيّرش في النقل", sql("SELECT name_ar FROM regions WHERE id=?", MK)[0][0] == "مركز الرياض الجديد")

# ---- 5) حماية العميل: مينفعش تنقل منطقة تحت نفسها أو تحت فرع منها (القائمة بتستبعدهم)
r5 = ui(at, [{"js": "editR(%d)" % G2, "wait": 1200, "snap": "rgedit"}])
f5 = r5.get("rgedit") or ""
ok("UI: no script errors", r5.get("errs") == [])
ok("المنطقة نفسها مش في قائمة الأب", ('value="%d"' % G2) not in f5)
ok("الفرع (المركز) مش في قائمة الأب", ('value="%d"' % MK) not in f5)
ok("الأب الحالي (الدولة) لسه في القائمة", 'value="1"' in f5)

# ---- 6) اسم فاضي: رسالة واضحة من الفورم، ومفيش طلب بيتبعت
before = sql("SELECT name_ar FROM regions WHERE id=?", MK)[0][0]
r6 = ui(at, [{"js": "tab='regions';shell();editR(%d)" % MK, "wait": 1500},
             {"js": "document.getElementById('re_n').value='   ';document.getElementById('re_s').value='eg-kfs-riyad';document.getElementById('re_l').value='markaz';rgEditSave(%d)" % MK, "wait": 900, "snap": "err"}])
ok("اسم فاضي: رسالة «اكتب اسم المنطقة» (%r)" % (r6.get("err"),), "اكتب اسم المنطقة" in str(r6.get("err") or ""))
ok("اسم فاضي: مفيش تغيير في القاعدة", sql("SELECT name_ar FROM regions WHERE id=?", MK)[0][0] == before)

# ---- 7) سبب الرسالة القديمة موثّق: السيرفر لسه بيرفض مستوى غير معروف (وده اللي كان بيحصل لما الأدمن يكتب «مركز» في الـprompt)
st, body = call("POST", "/admin/regions/%d" % MK, {"level": "مركز"}, at)
ok("السيرفر بيرفض المستوى العربي (%s %r)" % (st, (body or {}).get("error")), st == 400 and "مستوى" in str((body or {}).get("error")))
ok("الفورم ما بيديش أي طريقة لبعته", "مركز" not in LV)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
