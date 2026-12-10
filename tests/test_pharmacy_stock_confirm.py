import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# لوحة الصيدلية ← تاب «المخزون» ← «تأكيد توافر دواء»: كان بيرجع «اسم الدواء مطلوب» والحقول بتتفضى.
# السبب: إشعار روشتة على /pharmacy.html بينده rxFocus() → load() فيعيد رسم الكارت، وsn/sa/sp
# مكانوش في قائمة الحقول المحفوظة (KEEP) فاسم الدواء كان بيضيع قبل الضغط على «تأكيد».
# الاختبار ده بيقفل الباب من تلات نوايح: القيمة بتفضل بعد إعادة الرسم، والتحقق المحلي بيمنع
# الطلب الفاضي، والتأكيد الصح بيتسجل فعلًا. fake-DOM في node، مش متصفح (زي باقي اختبارات الواجهة).
import os, json, threading, urllib.request, urllib.error, tempfile, time, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8792), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8792"; D = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); HN = os.path.join(D, "test_ui_page_harness.js")


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        exit(1)


def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]


def page(tok, steps):
    o = subprocess.run(["node", HN, "pharmacy", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    return json.loads(o.stdout)


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ph = user("01011111111")
uid = call("GET", "/me", None, ph)[1]["id"]
call("POST", "/providers/apply", {"name_ar": "صيدلية الأمل", "region_id": 3, "address": "شارع البحر"}, ph)
call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at)

# ١) القيمة بتفضل بعد إعادة رسم الكارت (اللي بيحصل لما إشعار روشتة بينده load())
steps = [
    {"js": "document.getElementById('sn').value='بنادول اكسترا';"
           "document.getElementById('sa').value='1';"
           "document.getElementById('sp').value='25';"},
    # snap/restore هما نفس اللي بيتنفذوا حوالين إعادة الرسم: نحفظ، نمسح (زي ما الـDOM بيتبني من جديد)، نرجّع
    {"js": "snap(); document.getElementById('sn').value=''; document.getElementById('sa').value='0';"
           "document.getElementById('sp').value=''; restore();"},
    {"js": "if(document.getElementById('sn').value!=='بنادول اكسترا')"
           "throw new Error('stock name lost on re-render: '+document.getElementById('sn').value);"},
    {"js": "if(document.getElementById('sa').value!=='1')throw new Error('availability lost on re-render');"},
    {"js": "if(document.getElementById('sp').value!=='25')throw new Error('price lost on re-render');"},
]
r = page(ph, steps)
ok("stock form keeps what the pharmacy typed across a re-render (no JS errors)", r["errs"] == [])

# ٢) اسم فاضي مايتعرضش للسيرفر: رسالة واضحة + مفيش صف في المخزون
steps = [
    {"js": "document.getElementById('sn').value=''; document.getElementById('sa').value='1';"
           "document.getElementById('sp').value='30';"},
    {"js": "st()"},
    {"js": "var t=document.getElementById('m').innerHTML;"
           "if(t.indexOf('اكتب اسم الدواء')<0)throw new Error('no clear empty-name message: '+t.slice(0,120));"},
]
r = page(ph, steps)
ok("empty medicine name: clear message, no server call", r["errs"] == [])
ok("empty medicine name: nothing written to stock", call("GET", "/provider/stock", None, ph)[1] == [])

# ٣) «متوفر» من غير سعر: رسالة واضحة قبل السيرفر
steps = [
    {"js": "document.getElementById('sn').value='بنادول'; document.getElementById('sa').value='1';"
           "document.getElementById('sp').value='';"},
    {"js": "st()"},
    {"js": "var t=document.getElementById('m').innerHTML;"
           "if(t.indexOf('أدخل السعر')<0)throw new Error('no clear price message: '+t.slice(0,120));"},
]
r = page(ph, steps)
ok("available without price: clear message before the server", r["errs"] == [])
ok("available without price: nothing written to stock", call("GET", "/provider/stock", None, ph)[1] == [])

# ٤) التأكيد الصح بيتسجل ورسالة النجاح بتظهر (تفريغ الحقول بعد النجاح بيتأكد في المتصفح — الـDOM الوهمي ما بيعيدش بناء العناصر)
steps = [
    {"js": "document.getElementById('sn').value='بنادول اكسترا'; document.getElementById('sa').value='1';"
           "document.getElementById('sp').value='25';"},
    {"js": "st()"},
    {"js": "var t=document.getElementById('m').innerHTML;"
           "if(t.indexOf('تم تأكيد حالة الدواء')<0)throw new Error('no success message: '+t.slice(0,160));"},
]
r = page(ph, steps)
ok("valid confirm: success message", r["errs"] == [])
rows = call("GET", "/provider/stock", None, ph)[1]
ok("valid confirm: row saved for the customer search", any(x.get("medicine_name") == "بنادول اكسترا" and x.get("available") == 1 for x in rows))
print("DONE pharmacy stock confirm")
