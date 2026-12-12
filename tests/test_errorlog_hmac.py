import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""بصمة رقم الحساب في سجل الأخطاء بقت HMAC بمفتاح بيئة (١٢ ديسمبر ٢٠٢٦).

السبب: `acct_hash` كان sha256 بمِلح ثابت. مساحة أرقام الموبايل المصري صغيرة (١١ رقم)،
فأي حد عنده السجل يقدر يعمل جدول ويطلع الأرقام. الحل: HMAC-SHA256 بمفتاح سري من البيئة.

الفحوص:
1. من غير مفتاح: نفس القيمة القديمة بالحرف (توافق مع الصفوف القديمة).
2. بمفتاح: القيمة بتتغير، وثابتة لنفس الرقم، ومختلفة لأرقام مختلفة.
3. بمفتاحين مختلفين: نفس الرقم بيطلع قيمتين مختلفتين (المفتاح هو اللي بيحمي).
4. الرقم نفسه ما بيظهرش في أي بصمة، والصيغة ١٢ حرف hex.
5. نفس الرقم بصيغ مختلفة (بمسافات/رموز) = نفس البصمة.
"""
import os, re, hashlib, importlib

import errorlog

F = []
N = [0]


def ok(name, cond, note=""):
    N[0] += 1
    print(("PASS " if cond else "FAIL ") + name + (" :: " + str(note) if note and not cond else ""), flush=True)
    if not cond:
        F.append(name)


PHONE = "01012345678"

os.environ.pop("LAQINO_LOG_HMAC_KEY", None)
legacy = errorlog.acct_hash(PHONE)
expected_legacy = hashlib.sha256(("laqino-acct|" + PHONE).encode()).hexdigest()[:12]
ok("no key: legacy sha256 value is unchanged", legacy == expected_legacy, (legacy, expected_legacy))

os.environ["LAQINO_LOG_HMAC_KEY"] = "k1-secret-value"
k1 = errorlog.acct_hash(PHONE)
ok("with key: value changes", k1 != legacy, (k1, legacy))
ok("with key: same phone -> same value", errorlog.acct_hash(PHONE) == k1)
ok("with key: different phone -> different value", errorlog.acct_hash("01099999999") != k1)
ok("output shape is 12 hex chars", bool(re.fullmatch(r"[0-9a-f]{12}", k1 or "")), k1)
ok("phone digits never appear in the fingerprint", PHONE[-6:] not in k1, k1)

os.environ["LAQINO_LOG_HMAC_KEY"] = "k2-other-secret"
ok("different key -> different fingerprint for the same phone", errorlog.acct_hash(PHONE) != k1)

os.environ["LAQINO_LOG_HMAC_KEY"] = "k1-secret-value"
ok("same phone typed with spaces/dashes -> same fingerprint", errorlog.acct_hash("0101 234-5678") == k1)

ok("empty phone -> None", errorlog.acct_hash("") is None and errorlog.acct_hash(None) is None)

print("== %d checks, %d failed ==" % (N[0], len(F)))
if F:
    print("FAILED:", "; ".join(F))
    raise SystemExit(1)
print("ALL PASSED")
