import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تدوير النسخ الاحتياطية: بيتمسح الأقدم من ١٤ يوم، والنسخ الأحدث بتفضل، والتجربة الجافة ما بتمسحش حاجة."""
import json, os, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
import backup_rotate as br
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
DAY = 86400
tmp = tempfile.mkdtemp(prefix="bkrot-")


def mk(dirpath, name, days_ago):
    p = os.path.join(dirpath, name)
    with open(p, "wb") as f:
        f.write(b"x")
    t = time.time() - days_ago * DAY
    os.utime(p, (t, t))
    return p


old = [mk(tmp, "laqino-2025-01-0%d-000000.tgz" % i, d) for i, d in enumerate((30, 20, 15), 1)]
new = [mk(tmp, "laqino-2026-12-0%d-000000.tgz" % i, d) for i, d in enumerate((10, 1), 1)]
other = mk(tmp, "notes.txt", 200)
sub = os.path.join(tmp, "sub"); os.makedirs(sub)
nested = mk(sub, "laqino-old.tgz", 200)

dry = br.rotate(tmp, 14, dry_run=True)
ok("dry run lists exactly the backups older than 14 days", sorted(dry["would_remove"]) == sorted(old))
ok("dry run deletes nothing", all(os.path.exists(f) for f in old))

r = br.rotate(tmp, 14, dry_run=False)
ok("old backups are removed", not any(os.path.exists(f) for f in old))
ok("the newest backups are kept", all(os.path.exists(f) for f in new))
ok("files that are not backups are untouched", os.path.exists(other))
ok("backups in subdirectories are untouched", os.path.exists(nested))
ok("no removal failures", r["failed"] == [])

tmp2 = tempfile.mkdtemp(prefix="bkrot2-")
cli_old = [mk(tmp2, "laqino-2025-02-0%d-000000.tgz" % i, 40) for i in (1, 2)]
cli_new = mk(tmp2, "laqino-2026-12-09-000000.tgz", 2)
out = subprocess.run([sys.executable, os.path.join(ROOT, "backup_rotate.py"), "--dir", tmp2, "--days", "14", "--json"],
                     capture_output=True, text=True)
res = json.loads(out.stdout)
ok("CLI defaults to a dry run", out.returncode == 0 and res["dry_run"] is True and sorted(res["would_remove"]) == sorted(cli_old))
ok("CLI dry run keeps every file", all(os.path.exists(f) for f in cli_old))
out = subprocess.run([sys.executable, os.path.join(ROOT, "backup_rotate.py"), "--dir", tmp2, "--days", "14", "--apply", "--json"],
                     capture_output=True, text=True)
res = json.loads(out.stdout)
ok("CLI --apply removes the old ones and keeps the newest",
   out.returncode == 0 and sorted(res["removed"]) == sorted(cli_old) and os.path.exists(cli_new)
   and not any(os.path.exists(f) for f in cli_old))

sh = open(os.path.join(ROOT, "deploy", "backup.sh"), encoding="utf-8").read()
ok("backup.sh runs the rotator after a successful backup", "backup_rotate.py" in sh and "--days" in sh)
ok("backup.sh keeps 14 days by default", 'KEEP_DAYS="${KEEP_DAYS:-14}"' in sh)
ok("backup.sh supports a dry run", 'DRY_RUN' in sh)
print("ALL OK")
