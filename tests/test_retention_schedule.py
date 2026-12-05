import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""التشغيل المجدول لتنظيف مدد الاحتفاظ: قفل ضد التراكب، تسجيل كل تشغيل، والتفعيل بمتغير واحد."""
import fcntl, json, os, sqlite3, tempfile, threading, time, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, retention, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
testutil.seed_zones()
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % _srv.server_address[1]; DB = os.environ["LAQINO_DB"]; UP = os.environ["LAQINO_UPLOADS"]
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def q(sql, *a):
    c = sqlite3.connect(DB); c.execute("PRAGMA foreign_keys=ON"); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r


now = int(time.time()); OLD = now - 400 * 86400
call("POST", "/register", {"phone": "01066660001", "name": "عميل", "password": "password1"})
tok = call("POST", "/login", {"phone": "01066660001", "password": "password1"})[1]["token"]
uid = call("GET", "/me", None, tok)[1]["id"]
zone = q("SELECT id FROM regions LIMIT 1")[0][0]


def new_file(name, created):
    with open(os.path.join(UP, name), "wb") as f:
        f.write(b"x")
    c = sqlite3.connect(DB)
    fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (uid, name, "image/png", 1, created)).lastrowid
    c.commit(); c.close(); return fid


fid = new_file("rx_old.png", OLD)
q("INSERT INTO prescriptions(id,customer_id,region_id,file_id,note,status,created_at,kind) VALUES(7101,?,?,?,'ملاحظة','closed',?,'rx')", uid, zone, fid, OLD)

logp = os.path.join(tempfile.mkdtemp(), "retention.log")
lockp = os.path.join(tempfile.mkdtemp(), "retention.lock")

os.environ.pop("LAQINO_RETENTION", None)
res = retention.scheduled(now=now, log_path=logp, lock_path=lockp)
ok("scheduled run without the flag is a dry run", res["mode"] == "dry-run" and res["plan"]["prescription_images"] == 1)
ok("dry run deletes nothing", q("SELECT COUNT(*) FROM rx_images")[0][0] == 0 and q("SELECT file_id FROM prescriptions WHERE id=7101")[0][0] == fid)
ok("every scheduled run writes one log line", len(open(logp, encoding="utf-8").read().strip().splitlines()) == 1)

os.environ["LAQINO_RETENTION"] = "1"
res = retention.scheduled(now=now, log_path=logp, lock_path=lockp)
ok("scheduled run with the flag applies the plan", res["mode"] == "apply" and res["deleted"]["prescription_images"] == 1)
ok("the image row and file are really gone", q("SELECT file_id FROM prescriptions WHERE id=7101")[0][0] is None
   and q("SELECT COUNT(*) FROM files WHERE id=?", fid)[0][0] == 0 and not os.path.exists(os.path.join(UP, "rx_old.png")))
ok("the apply run is logged too", len(open(logp, encoding="utf-8").read().strip().splitlines()) == 2)

held = open(lockp, "w"); fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
res = retention.scheduled(now=now, log_path=logp, lock_path=lockp)
ok("a second concurrent run is skipped instead of running twice", res["mode"] == "skipped")
fcntl.flock(held, fcntl.LOCK_UN); held.close()
res = retention.scheduled(now=now, log_path=logp, lock_path=lockp)
ok("the lock is released afterwards", res["mode"] == "apply" and all(v == 0 for v in res["deleted"].values()))

docs = open(os.path.join(ROOT, "docs", "DEPLOYMENT.md"), encoding="utf-8").read()
ok("the enable step is documented with the exact cron line",
   "retention.py --scheduled" in docs and "LAQINO_RETENTION=1" in docs and "10 4 * * *" in docs)
ok("the docs say to review the dry-run log before enabling", "retention.log" in docs)
os.environ.pop("LAQINO_RETENTION", None)
print("ALL OK")
