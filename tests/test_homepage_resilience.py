import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""Fail-safe homepage startup and diagnostic logging tests using the real UI harness."""
import os, tempfile, threading, time, json, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HARNESS = os.path.join(ROOT, "test_ui_page_harness.js")

def page(steps):
    p = subprocess.run(["node", HARNESS, "index", BASE, "", json.dumps(steps)], capture_output=True, text=True, timeout=20)
    if p.returncode: raise AssertionError("UI harness failed: " + p.stderr[-1200:])
    return json.loads(p.stdout)

def check(name, condition):
    print(("PASS " if condition else "FAIL ") + name)
    if not condition: raise AssertionError(name)

# A permanently stalled network must not delay first paint of search and primary navigation.
r = page([{"js":"fetch=(u,o)=>new Promise(()=>{});go(0)","wait":150,"snap":"v"}])
v = r["v"]
check("home renders search before remote API requests resolve", 'id="gq"' in v and 'class="home-promo"' in v and v.index('id="gq"') < v.index('class="home-promo"') < v.index('class="tiles"'))
# Since phase 105 the visitor never sees silent legacy section defaults: with the network
# stalled and no last-known-good cache, the tiles area shows loading first, then an explicit
# error state once the per-request timeouts fire (1.8s). The harness exposes the dynamically
# rendered tiles element separately from the static shell string.
r = page([{"js":"fetch=(u,o)=>new Promise(()=>{});go(0)","wait":2600,"snap":"v"}])
v = r["v"]
tiles = r.get("tiles", "")
check("stalled network shows explicit section error state, not silent legacy cards", 'home-config-state error' in tiles and 'إعدادات الأقسام' in tiles and 'role="alert"' in tiles)

# Individual request failures are identified by endpoint and preserve the first-paint shell.
r = page([{"js":"var realFetch=fetch;fetch=(u,o)=>String(u).includes('/api')?Promise.reject(new Error('simulated-network-down')):realFetch(u,o);go(0)","wait":1200,"snap":"v"}])
stages = [x.get("stage","") for x in r.get("diagnostics",[])]
check("failed homepage endpoints are logged with their endpoint names", any(x == "api:managed-campaigns" for x in stages) and any(x.startswith("api:") for x in stages))
check("API failure keeps search and promo visible with an explicit section error state", 'id="gq"' in r["v"] and 'class="home-promo"' in r["v"] and 'home-config-state error' in r.get("tiles", ""))

# Force a synchronous render failure and verify the emergency shell plus a reasoned log.
r = page([{"js":"home=async()=>{throw new Error('forced-render-failure')};go(0)","wait":100,"snap":"v"}])
stages = [x.get("stage","") for x in r.get("diagnostics",[])]
messages = [x.get("message","") for x in r.get("diagnostics",[])]
check("render exception is recorded with a clear stage and message", "home-initial-render" in stages and any("forced-render-failure" in x for x in messages))
check("emergency home shell remains usable after render exception", 'id="gq"' in r["v"] and 'onclick="go(1)"' in r["v"] and "ظهرت النسخة الأساسية من الرئيسية" in r["v"])
print("ALL HOMEPAGE RESILIENCE CHECKS PASSED")
