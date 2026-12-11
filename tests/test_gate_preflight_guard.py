import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# بوابة النشر (11 ديسمبر 2026، ملاحظة هالة): ٥٣ ملف اختبار فيهم مسار «SKIP playwright not installed»
# وبيخرجوا بكود صفر. لو البيئة ناقصة playwright، البوابة تطلع خضرا وهي متخطية ربع فحوص الواجهة.
# التست ده بيثبت إن run_tests.sh بيفحص playwright/الكروم قبل أي اختبار، وإن الفحص بيفشل فعلًا لو مش موجود.
import os, pathlib, subprocess, sys, tempfile

ok = lambda n, c, extra=None: print(("PASS " if c else "FAIL ") + n + ("" if c or extra is None else "  <%s>" % (extra,))) or (c or sys.exit(1))

sh = pathlib.Path("run_tests.sh").read_text(encoding="utf-8")
pre = pathlib.Path("tool/gate_preflight.py")
ok("سكربت الفحص الأولي موجود", pre.is_file())
ok("run_tests.sh بينادي الفحص الأولي", "tool/gate_preflight.py" in sh)
guard = sh.find("tool/gate_preflight.py")
loop = sh.find("for f in tests/test_*.py")
ok("الفحص قبل لوب الاختبارات (مش بعده)", 0 <= guard < loop)
seg = sh[guard:guard + 200]
ok("فشل الفحص بيوقف البوابة (exit 1) مش بيتخطى", "exit 1" in seg, seg[:120])

# ١) البيئة الحالية: playwright موجود → الفحص ناجح
r = subprocess.run([sys.executable, "tool/gate_preflight.py"], capture_output=True, text=True)
ok("الفحص بينجح لما playwright موجود", r.returncode == 0, (r.returncode, (r.stdout + r.stderr)[:200]))

# ٢) محاكاة غياب playwright: باكدج مزيف بيرمي ImportError في وش PYTHONPATH
tmp = tempfile.mkdtemp()
fake = pathlib.Path(tmp) / "playwright"
fake.mkdir()
(fake / "__init__.py").write_text("raise ImportError('simulated missing playwright')\n", encoding="utf-8")
env = dict(os.environ, PYTHONPATH=tmp)
r2 = subprocess.run([sys.executable, "tool/gate_preflight.py"], capture_output=True, text=True, env=env)
ok("الفحص بيفشل لما playwright مش موجود", r2.returncode != 0, r2.returncode)
ok("رسالة الفشل واضحة وفيها طريقة التثبيت", "playwright" in (r2.stdout + r2.stderr) and "playwright install" in (r2.stdout + r2.stderr), (r2.stdout + r2.stderr)[:200])
print("كل فحوص بوابة الفحص الأولي نجحت")
