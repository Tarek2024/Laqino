#!/usr/bin/env python3
# «الدايرة»: مجلد الصور الخاص يدخل النسخ الاحتياطي والاستعادة مع صلاحيات 0700/0600 (قرار معماري 2)
import os, subprocess, sys, tarfile, tempfile, shutil, sqlite3

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

tmp = tempfile.mkdtemp()
db = os.path.join(tmp, "laqino.db"); up = os.path.join(tmp, "uploads"); com = os.path.join(tmp, "community_private"); out = os.path.join(tmp, "backups")
c = sqlite3.connect(db); c.execute("CREATE TABLE t(x)"); c.execute("INSERT INTO t VALUES(1)"); c.commit(); c.close()
os.makedirs(up); open(os.path.join(up, "a.txt"), "w").write("u")
os.makedirs(com, 0o700); p = os.path.join(com, "secret.png"); open(p, "wb").write(b"\x89PNG1234"); os.chmod(p, 0o600)
env = dict(os.environ, LAQINO_DB=db, LAQINO_UPLOADS=up, COMMUNITY_PRIVATE_DIR=com)
script = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "backup_restore.py")

r = subprocess.run([sys.executable, script, "backup", "--out", out], env=env, capture_output=True, text=True)
arc = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
ok("backup ran", r.returncode == 0 and os.path.isfile(arc))
with tarfile.open(arc, "r:gz") as t:
    names = t.getnames()
ok("community_private inside archive", "community_private/secret.png" in names)

shutil.rmtree(com); os.remove(db)
r = subprocess.run([sys.executable, script, "restore", "--file", arc], env=env, capture_output=True, text=True)
ok("restore ran", r.returncode == 0)
ok("private file content restored", os.path.isfile(p) and open(p, "rb").read() == b"\x89PNG1234")
ok("perms preserved (0700 dir / 0600 file)", oct(os.stat(com).st_mode)[-3:] == "700" and oct(os.stat(p).st_mode)[-3:] == "600")
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
