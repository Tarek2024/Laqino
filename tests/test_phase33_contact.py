import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# صفحة تواصل معنا (المرحلة 33 — Google Play).
import os, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % _srv.server_address[1]
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
r = urllib.request.urlopen(BASE + "/contact"); h = r.read().decode()
ok("contact served 200 html", r.status == 200 and "text/html" in r.headers["Content-Type"])
ok("support email present", "Laqino100@gmail.com" in h)
ok("international WhatsApp link built", "wa.me/20" + server.WA_NUMBER.lstrip("0") in h)
ok("international phone displayed", "+20 10 1701 1170" in h)
ok("deletion page clearly offers external email and WhatsApp requests", "اطلب الحذف عبر البريد" in urllib.request.urlopen(BASE + "/delete-account").read().decode() and "اطلب الحذف عبر واتساب" in urllib.request.urlopen(BASE + "/delete-account").read().decode())
ok("privacy policy states in-app deletion is available now", "متاح بالفعل داخل التطبيق" in urllib.request.urlopen(BASE + "/privacy").read().decode())
ok("no unreplaced placeholders", "{{" not in h)
ok("links to delete-account and privacy", "/delete-account" in h and "/privacy" in h)
for p in ("/privacy", "/terms", "/delete-account", "/contact"):
    page = urllib.request.urlopen(BASE + p).read().decode()
    ok("footer link on " + p, 'href="/contact"' in page)
    ok("international phone shown on " + p, "+20 10 1701 1170" in page)
    ok("international WhatsApp URL on " + p, "wa.me/201017011170" in page)
