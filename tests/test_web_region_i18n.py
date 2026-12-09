import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # root on sys.path, cwd=root
# ترجمة الويب لرسايل المنطقة والسلة (9 ديسمبر 2026): كل رسالة بتظهر للمستخدم لازم يكون لها مقابل إنجليزي
# في static/i18n-en.js (exact أو قالب pat)، وفرع st==='uncovered' في medMain لازم يقول رسالة مفهومة.
import json, re, sys
from core.egy_governorates import NAMES
F = []
def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name, flush=True)
    if not cond: F.append(name)

src = open("static/i18n-en.js", encoding="utf-8").read()
body = src[src.index("window.LQ_EN=") + len("window.LQ_EN="):].rstrip().rstrip(";")
D = json.loads(body)
EX = D.get("exact") or {}
PAT = D.get("pat") or []

CART = [
    "المحل ده في منطقة تانية غير منطقتك — تقدر تضيف من محلات منطقتك بس، أو تغيّر منطقتك من حسابك",
    "الصيدلية دي في منطقة تانية غير منطقتك — تقدر تضيف من صيدليات منطقتك بس، أو تغيّر منطقتك من حسابك",
    "منطقة المحل ده مقفولة دلوقتي — جرّب محل تاني في منطقتك",
    "منطقة الصيدلية دي مقفولة دلوقتي — جرّب صيدلية تانية في منطقتك",
]
for m in CART:
    en = EX.get(m)
    ok("EN موجود لرسالة السلة: " + m[:38] + "…", bool(en) and all(ord(c) < 0x600 for c in en))

UNC = "المنطقة اللي موقعك فيها لسه مش مغطاة عندنا. اختار أقرب منطقة متاحة من القوائم قبل ما تطلب."
ok("EN موجود لرسالة uncovered في medMain", bool(EX.get(UNC)) and all(ord(c) < 0x600 for c in EX.get(UNC, "")))

idx = open("static/js/index.js", encoding="utf-8").read()
ok("medMain فيها فرع st==='uncovered'", "st==='uncovered'" in idx and UNC in idx)

loc = open("static/location.js", encoding="utf-8").read()
ok("location.js بتبني رسالة uncovered بالـgov", "'موقعك في ' + (l.gov || 'محافظة') + ' ولسه مش مغطى عندنا — اختار أقرب منطقة متاحة من القوائم.'" in loc)
tmpl = "موقعك في {} ولسه مش مغطى عندنا — اختار أقرب منطقة متاحة من القوائم."
hits = [p for p in PAT if p and p[0] == tmpl]
ok("قالب pat للرسالة موجود ومترجم", bool(hits) and all(ord(c) < 0x600 for c in hits[0][1]))
# المطابقة الفعلية: الرسالة اللي بتتبني للقاهرة لازم تتطابق مع القالب
built = "موقعك في " + "القاهرة" + " ولسه مش مغطى عندنا — اختار أقرب منطقة متاحة من القوائم."
ok("الرسالة المبنية بتتطابق مع القالب", re.fullmatch(re.escape(tmpl).replace(re.escape("{}"), ".+"), built) is not None)
# tr() sends the captured governorate through its exact lookup; assert every final full sentence.
pat_en = next((p[1] for p in PAT if p[0] == tmpl), "")
for governorate in NAMES.values():
    english_name = EX.get(governorate, governorate)
    translated = pat_en.replace("{}", english_name)
    ok("رسالة الموقع إنجليزية بالكامل: " + governorate,
       bool(pat_en) and bool(EX.get(governorate)) and all(not ("\u0600" <= c <= "\u06ff") for c in translated))

print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
