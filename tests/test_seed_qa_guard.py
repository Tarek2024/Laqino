"""حارس tool/seed_qa.py: ما يشتغلش على مسار برّا /tmp (قاعدة إنتاج) من غير --force.

الاختبار بيشغّل السكربت في عملية منفصلة ويشوف كود الخروج، مش بيلمس أي قاعدة حقيقية.
"""
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "tool", "seed_qa.py")
fails = []


def chk(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  << %r" % (extra,)))
    if not cond:
        fails.append(name)


def run(db, args=()):
    env = dict(os.environ)
    env["LAQINO_DB"] = db
    env["LAQINO_UPLOADS"] = os.path.join(tempfile.gettempdir(), "qa-guard-uploads")
    return subprocess.run([sys.executable, SCRIPT, *args], cwd=ROOT, env=env,
                          capture_output=True, text=True, timeout=120)


# 1) مسار برّا /tmp -> مرفوض بكود 2 ورسالة واضحة، ومفيش أي قاعدة اتلمست
outside = os.path.join(tempfile.gettempdir(), "..", "qa-guard-outside.db")
outside = os.path.abspath(outside)
if outside.startswith(os.path.abspath(tempfile.gettempdir()) + os.sep):
    outside = "/var/tmp/qa-guard-outside.db"
r = run(outside)
chk("مسار برّا /tmp -> exit 2", r.returncode == 2, (r.returncode, r.stdout[-200:], r.stderr[-300:]))
chk("الرسالة بتقول /tmp و --force", "/tmp" in r.stderr and "--force" in r.stderr, r.stderr[:300])
chk("مفيش قاعدة اتعملت على المسار ده", not os.path.exists(outside), outside)

# 2) مسار جوه /tmp -> الحارس بيعدّي (السكربت بيكمّل شغله العادي)
inside = os.path.join(tempfile.gettempdir(), "qa-guard-inside.db")
r2 = run(inside)
chk("مسار جوه /tmp بيعدّي الحارس", "رفض" not in r2.stderr, r2.stderr[:300])
for p in (inside, inside + "-wal", inside + "-shm"):
    try:
        os.remove(p)
    except OSError:
        pass

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
