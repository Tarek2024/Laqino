import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تاريخ «آخر تحديث» في الصفحات القانونية بيتولّد من الملف نفسه، والتست بيفشل لو بقى قديم.

المصدر الوحيد هو الوسم <!-- updated: YYYY-MM-DD --> جوه كل صفحة، والسيرفر بيصيغه بالعربي.
لو الصفحة اتعدلت في commit أحدث من تاريخ الوسم، التست بيفشل (لما تاريخ الـgit يكون متاح).
"""
import os, re, subprocess, tempfile, threading, time, urllib.request
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % _srv.server_address[1]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
PAGES = ("privacy", "terms", "contact", "delete-account")
MARK = re.compile(r"<!--\s*updated:\s*(\d{4})-(\d{2})-(\d{2})\s*-->")


def marker(name):
    m = MARK.search(open(os.path.join(ROOT, "static", name + ".html"), encoding="utf-8").read())
    return (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else None


def ar(y, mo, d):
    return "%s %s %s" % (str(d).translate(server.AR_DIGITS_OUT), server.AR_MONTHS[mo - 1], str(y).translate(server.AR_DIGITS_OUT))


today = tuple(int(x) for x in time.strftime("%Y-%m-%d").split("-"))
for name in PAGES:
    got = marker(name)
    ok("updated marker present in " + name, got is not None)
    y, mo, d = got
    want = ar(y, mo, d)
    page = urllib.request.urlopen(BASE + "/" + name).read().decode()
    ok(name + " shows the date from its own marker", want in page)
    ok(name + " has no unreplaced placeholder", "{{" not in page)
    ok(name + " date is not in the future", (y, mo, d) <= today)
    ok(name + " server helper agrees with the page", server.legal_updated(name + ".html") == want)
    # الحارس: الصفحة اتعدلت في commit أحدث من الوسم => التاريخ قديم
    try:
        out = subprocess.run(["git", "-C", ROOT, "log", "-1", "--format=%cs", "--", "static/" + name + ".html"],
                             capture_output=True, text=True, timeout=15).stdout.strip()
    except Exception:
        out = ""
    if re.match(r"^\d{4}-\d{2}-\d{2}$", out or ""):
        ok(name + " marker is not older than the file's last commit", "%04d-%02d-%02d" % (y, mo, d) >= out)
    else:
        print("SKIP " + name + " commit-date guard (git history unavailable, shallow clone)")
print("ALL OK")
