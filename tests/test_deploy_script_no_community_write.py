import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""سكربت النشر ممنوع يغيّر إعداد منتج (قرار المالك 11 ديسمبر 2026، 9:15م).

الخلفية: `deploy/server-deploy.sh` كان بيفعّل «دايرة لاقينو» تلقائيًا بعد كل نشر
(`INSERT ... settings('community_enabled','1')`) وبعدها بيتأكد بـassert إن القيمة بقت 1.
يعني أي نشر كان بيقلب مفتاح منتج من غير أمر من المالك. المالك قرر: الدايرة تفضل مقفولة
وهو اللي يفتحها لما يحتاج، فالنشر ما يلمسش الإعداد خالص.

الفحص ده ثابت على نص السكربت (مفيش docker ولا سيرفر هنا):
1. مفيش أي كتابة على community_enabled ولا أي نداء على /api/community/status.
2. مفيش أي كتابة على جدول settings من السكربت أصلًا (INSERT/UPDATE/DELETE/REPLACE).
3. منطق الإيقاف والرجوع عند فشل فحص الصحة لسه موجود زي ما هو.
4. حماية النسخة الاحتياطية وفحص الصحة لسه موجودين.
"""
import os, re

SRC = open(os.path.join(_R, "deploy/server-deploy.sh"), encoding="utf-8").read()

F = []
N = [0]


def ok(name, cond, note=""):
    N[0] += 1
    print(("PASS " if cond else "FAIL ") + name + (" :: " + str(note) if note and not cond else ""), flush=True)
    if not cond:
        F.append(name)


ok("script never mentions community_enabled", "community_enabled" not in SRC)
ok("script never calls /api/community/status", "/api/community/status" not in SRC)
ok("script does not print the community activation line", "دايرة لاقينو" not in SRC)

# أي كتابة على جدول settings من سكربت النشر = تغيير إعداد منتج. ممنوعة كلها.
writes = re.findall(r"(?i)\b(insert\s+(?:or\s+\w+\s+)?into\s+settings|update\s+settings|delete\s+from\s+settings|replace\s+into\s+settings)\b", SRC)
ok("no write statement against the settings table at all :: %r" % (writes,), not writes)

# الجزء اللي بيحمي النشر لازم يفضل زي ما هو.
ok("health failure still stops the deploy", "فشل فحص الصحة بعد النشر" in SRC and "exit 1" in SRC)
ok("health failure still rolls back", re.search(r"if \[ \"\$ok\" != 1 \]; then[\s\S]{0,200}rollback", SRC) is not None)
ok("health check still probes healthz then a real API path", "/healthz" in SRC and "/api/features" in SRC)
ok("a missing backup archive still aborts the deploy", "لم يُعثر على أرشيف النسخة الاحتياطية" in SRC)
b = SRC.find("sh deploy/backup.sh")
u = SRC.find("docker compose up -d --build", b if b != -1 else 0)
ok("backup still runs before the rebuild", b != -1 and u != -1 and b < u, (b, u))
ok("success line is still printed at the end", "تم النشر بنجاح" in SRC)

print("== %d checks, %d failed ==" % (N[0], len(F)))
if F:
    print("FAILED:", "; ".join(F))
    raise SystemExit(1)
print("ALL PASSED")
