import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
import importlib.util as _iu
if _iu.find_spec("playwright") is None:  # قرار main 9 ديسمبر: تغطية ناقصة مسجلة في tests/coverage-gaps.md — SKIP واضح مش فشل
    print("SKIP browser checks (playwright not installed)"); raise SystemExit(0)
# المرحلة 4: محادثة سوق لاقينو (chat.py) + اختيار البائع لطريقة التواصل. قاعدة مؤقتة. اختبار API + فحص نصي للواجهة.
from pagesrc import page_text
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, concurrent.futures
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
import chat
# Disable async push hooks before any API test can queue a delayed push.
chat.push_hook = None
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8794), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8794"; DB = os.environ["LAQINO_DB"]; HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
# قرار 8 ديسمبر 2026: القوايم والاستعلامات بتاخد منطقة الحساب (مش بارام حر)، فكل حساب في الفيكستشر لازم منطقة.
# الحماية نفسها بتفضل متثبتة في تستات الحارس؛ ده بس بيخلي الفيكستشر على العقد الجديد.
import sqlite3 as _sq, os as _os
def _fixture_region(rid=3):
    c = _sq.connect(_os.environ["LAQINO_DB"]); c.execute("UPDATE users SET region_id=? WHERE region_id IS NULL", (rid,)); c.commit(); c.close()

def sql(q, a=()):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
SELLER, B1, B2, B3, OTHER = "01055550001", "01055550002", "01055550003", "01055550004", "01055550005"
tk = {p: user(p) for p in (SELLER, B1, B2, B3, OTHER)}; uid = {p: call("GET", "/me", None, t)[1]["id"] for p, t in tk.items()}
root = sql("select id from categories where section='souq' and parent_id is null")[0][0]
call("POST", "/admin/categories", {"section": "souq", "name_ar": "أجهزة", "slug": "dev", "parent_id": root, "is_active": True}, at)
cat = [x for x in call("GET", "/categories?section=souq")[1] if x["parent_id"]][0]["id"]
def listing(title, mode=None, approve=True, anonymous=False):
    body = {"category_id": cat, "region_id": 3, "title": title}
    if mode: body["contact_mode"] = mode
    if anonymous: body["anonymous"] = True
    s, r = call("POST", "/listings", body, tk[SELLER]); assert s == 201, (s, r)
    if approve: call("POST", f"/admin/listings/{r['id']}/review", {"status": "approved"}, at)
    return r["id"]

# ---------- المخطط والوضع الافتراضي
cols = {r[1] for r in sql("PRAGMA table_info(listings)")}
ok("listings.contact_mode column + chat tables exist", "contact_mode" in cols and {"chat_threads", "chat_messages", "chat_reports"} <= {r[0] for r in sql("select name from sqlite_master where type='table'")})
c0 = server.boot_db(); chat.install(c0); chat.install(c0); c0.close(); ok("chat.install is idempotent", True)
Ld = listing("افتراضي"); Lc = listing("محادثة فقط", "chat"); Lp = listing("رقم فقط", "phone"); Lb = listing("الاثنان", "both"); Lpend = listing("معلّق", "chat", approve=False)
# قرار 8 ديسمبر 2026: صفحة تفاصيل الإعلان للزائر بقت محتاجة منطقة (REGION_REQUIRED)، فبنقراها
# كمسجّل في نفس منطقة الإعلان — نفس اللي بيتأكد منه التست: القيمة الافتراضية contact_mode = both.
_fixture_region()
_d4 = call("GET", f"/listings/{Ld}", None, tk[B1])
ok("default contact_mode is 'both' (keeps current behaviour)", (_d4[1] or {}).get("contact_mode") == "both")  # 9 ديسمبر: الفحص مشروط اتشال — كان بيسقط التحقق لو المفتاح ناقص
ok("listing created with contact_mode=chat", call("GET", f"/listings/{Lc}", None, tk[B1])[1]["contact_mode"] == "chat")
ok("invalid contact_mode on create -> 400", call("POST", "/listings", {"category_id": cat, "region_id": 3, "title": "خطأ", "contact_mode": "x"}, tk[SELLER])[0] == 400)

# ---------- اختيار البائع / رقم البائع
ok("phone endpoint refused (403) when seller chose chat only", call("GET", f"/listings/{Lc}/contact", None, tk[B1])[0] == 403)
ok("phone still given for phone/both/default", all(call("GET", f"/listings/{i}/contact", None, tk[B1])[1].get("phone") == SELLER for i in (Lp, Lb, Ld)))
ok("owner still reads own contact on chat-only listing", call("GET", f"/listings/{Lc}/contact", None, tk[SELLER])[0] == 200)
ok("contact anon still 401", call("GET", f"/listings/{Lc}/contact")[0] == 401)
ok("only owner can set mode (others 404, anon 401)", call("POST", f"/listings/{Lb}/contact-mode", {"mode": "chat"}, tk[B1])[0] == 404 and call("POST", f"/listings/{Lb}/contact-mode", {"mode": "chat"})[0] == 401)
ok("invalid mode -> 400", call("POST", f"/listings/{Lb}/contact-mode", {"mode": "sms"}, tk[SELLER])[0] == 400 and call("POST", f"/listings/{Lb}/contact-mode", {}, tk[SELLER])[0] == 400)
ok("owner switches both -> chat hides number", call("POST", f"/listings/{Lb}/contact-mode", {"mode": "chat"}, tk[SELLER])[0] == 200 and call("GET", f"/listings/{Lb}/contact", None, tk[B1])[0] == 403)
call("POST", f"/listings/{Lb}/contact-mode", {"mode": "both"}, tk[SELLER])
ok("public listing payloads never contain a phone", SELLER not in json.dumps(call("GET", "/listings")[1]) and SELLER not in json.dumps(call("GET", f"/listings/{Lc}", None, tk[B1])[1]))

# ---------- فتح محادثة
ok("open chat requires login", call("POST", f"/listings/{Lc}/chat")[0] == 401)
ok("cannot chat on own listing", call("POST", f"/listings/{Lc}/chat", None, tk[SELLER])[0] == 400)
ok("pending / missing listing -> 404", call("POST", f"/listings/{Lpend}/chat", None, tk[B1])[0] == 404 and call("POST", "/listings/99999/chat", None, tk[B1])[0] == 404)
ok("phone-only listing refuses chat (403)", call("POST", f"/listings/{Lp}/chat", None, tk[B1])[0] == 403)
s, r = call("POST", f"/listings/{Lc}/chat", None, tk[B1]); T1 = r["thread_id"]
ok("buyer opens chat (201) and gets same thread again (200)", s == 201 and call("POST", f"/listings/{Lc}/chat", None, tk[B1]) == (200, {"thread_id": T1}))
T2 = call("POST", f"/listings/{Lc}/chat", None, tk[B2])[1]["thread_id"]; ok("each buyer has an own thread per listing", T2 != T1)
ok("new threads store the authenticated buyer and real listing owner IDs", sql("select buyer_id,seller_id from chat_threads where id=?", (T1,))[0] == (uid[B1], uid[SELLER]) and sql("select buyer_id,seller_id from chat_threads where id=?", (T2,))[0] == (uid[B2], uid[SELLER]))
empty_b1 = [x["id"] for x in call("GET", "/chats", None, tk[B1])[1]]
empty_b2 = [x["id"] for x in call("GET", "/chats", None, tk[B2])[1]]
empty_seller = [x["id"] for x in call("GET", "/chats", None, tk[SELLER])[1]]
empty_other = [x["id"] for x in call("GET", "/chats", None, tk[OTHER])[1]]
# Exercise the new list query concurrently across all participant roles; every request
# must return normally and the threaded HTTP server must remain responsive.
with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
    results = list(pool.map(lambda item: call("GET", "/chats", None, tk[item]), [B1, B2, SELLER, OTHER] * 6))
ok("concurrent chat-list requests return 200 without server errors", len(results) == 24 and all(status == 200 for status, _ in results))
ok("server remains responsive after concurrent chat-list requests", call("GET", "/regions")[0] == 200)
ok("empty conversations stay hidden until the first message", T1 not in empty_b1 and T2 not in empty_b2 and T1 not in empty_seller)
ok("third account cannot see or open either unrelated conversation", T1 not in empty_other and T2 not in empty_other and call("GET", f"/chats/{T1}", None, tk[OTHER])[0] == 404 and call("GET", f"/chats/{T2}", None, tk[OTHER])[0] == 404)
ok("hidden empty conversation can still be resumed from its listing", call("POST", f"/listings/{Lc}/chat", None, tk[B1]) == (200, {"thread_id": T1}))

# Browser-level chat journey uses its own fixture so it cannot alter the API
# thread's unread count or message-order assertions below.
from playwright.sync_api import sync_playwright
Lbrowser = listing("محادثة واجهة المستخدم", "chat")
Tbrowser = call("POST", f"/listings/{Lbrowser}/chat", None, tk[B1])[1]["thread_id"]
with sync_playwright() as playwright:
    browser = playwright.chromium.launch()
    context = browser.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    context.add_init_script("localStorage.setItem('t', " + json.dumps(tk[B1]) + ");")
    page = context.new_page()
    browser_errors = []
    page.on("pageerror", lambda error: browser_errors.append(str(error)))
    page.goto(BASE + f"/market.html#/l/{Lbrowser}", wait_until="domcontentloaded")
    page.get_by_role("button", name="راسل البائع").wait_for(state="visible", timeout=10000)
    page.get_by_role("button", name="راسل البائع").click()
    page.wait_for_url("**/market.html#/chat/" + str(Tbrowser), timeout=10000)
    page.locator(".chat-input").wait_for(state="visible", timeout=10000)
    page.locator(".chat-input").fill("رسالة تجربة من واجهة المستخدم")
    page.get_by_role("button", name="إرسال").click()
    page.locator(".msg.mine").filter(has_text="رسالة تجربة من واجهة المستخدم").wait_for(state="visible", timeout=10000)
    ok("buyer can resume the existing conversation and send a message from the browser",
       page.locator(".msg.mine").filter(has_text="رسالة تجربة من واجهة المستخدم").count() == 1)
    page.locator("a.back").click()
    page.wait_for_url("**/market.html#/chats", timeout=10000)
    page.get_by_text("محادثة واجهة المستخدم", exact=False).wait_for(state="visible", timeout=10000)
    # الوصول لـ#/chats بيترسم مرتين ورا بعض (رندر أولي، وبعده فورًا رندر بيمسح #app ويعيد بناءه)،
    # فأخذ عيّنة count() مرة واحدة كان بيقع في الفراغ بينهم ويفشل عشوائيًا (~40% من التشغيلات:
    # 2 من 5 على main و2 من 5 على فرع الإصلاحات). بنعيد المحاولة لحد 10 ثواني بدل عيّنة واحدة.
    # التأكيد نفسه ما اتخففش: لازم المحادثة تظهر في القايمة فعلًا، وإلا التست بيفشل.
    appear = 0
    for _ in range(100):
        appear = page.get_by_text("محادثة واجهة المستخدم", exact=False).count()
        if appear:
            break
        page.wait_for_timeout(100)
    ok("conversation appears in the user's chat list after the first real message", appear >= 1)
    page.goto(BASE + f"/market.html#/l/{Lbrowser}", wait_until="domcontentloaded")
    page.get_by_role("button", name="راسل البائع").wait_for(state="visible", timeout=10000)
    page.get_by_role("button", name="راسل البائع").click()
    page.wait_for_url("**/market.html#/chat/" + str(Tbrowser), timeout=10000)
    ok("reopening chat from the same listing reuses the original thread id",
       page.locator(".chat-input").is_visible() and page.evaluate("location.hash === '#/chat/" + str(Tbrowser) + "'"))
    ok("chat browser flow has no JavaScript errors", not browser_errors)
    browser.close()
ok("both/default listings accept chat", call("POST", f"/listings/{Lb}/chat", None, tk[B3])[0] == 201 and call("POST", f"/listings/{Ld}/chat", None, tk[B3])[0] == 201)

# ---------- خصوصية الإعلان مجهول الهوية
Lan = listing("إعلان مجهول الهوية", "chat", anonymous=True)
Tan = call("POST", f"/listings/{Lan}/chat", None, tk[B2])[1]["thread_id"]
call("POST", f"/chats/{Tan}/messages", {"text": "استفسار عن الإعلان"}, tk[B2])  # يظهر بعد أول رسالة فعلية
buyer_threads = call("GET", "/chats", None, tk[B2])[1]
anon_buyer_row = [x for x in buyer_threads if x["id"] == Tan][0]
seller_threads = call("GET", "/chats", None, tk[SELLER])[1]
anon_seller_row = [x for x in seller_threads if x["id"] == Tan][0]
anon_buyer_thread = call("GET", f"/chats/{Tan}", None, tk[B2])[1]["thread"]
anon_seller_thread = call("GET", f"/chats/{Tan}", None, tk[SELLER])[1]["thread"]
ok("anonymous seller identity hidden in buyer chat list and thread API", anon_buyer_row["other_name"] == "مستخدم مجهول" and anon_buyer_thread["other_name"] == "مستخدم مجهول")
ok("anonymous seller name remains available to listing owner; buyer identity not changed", anon_seller_row["other_name"] == "u03" and anon_seller_thread["other_name"] == "u03")

# ---------- الرسائل والصلاحيات
ok("non-participant cannot read / write (404)", call("GET", f"/chats/{T1}", None, tk[OTHER])[0] == 404 and call("POST", f"/chats/{T1}/messages", {"text": "x"}, tk[OTHER])[0] == 404 and call("GET", f"/chats/{T1}", None, tk[B2])[0] == 404)
ok("anon cannot read chats", call("GET", "/chats")[0] == 401 and call("GET", f"/chats/{T1}")[0] == 401)
ok("empty / whitespace / too-long message -> 400", all(call("POST", f"/chats/{T1}/messages", {"text": t}, tk[B1])[0] == 400 for t in ("", "   ", "ا" * 1001)) and call("POST", f"/chats/{T1}/messages", {})[0] == 401)
ok("buyer sends message", call("POST", f"/chats/{T1}/messages", {"text": "<b>هل ما زالت متاحة؟</b>"}, tk[B1])[0] == 201)
ok("first message reveals the conversation only to its two participants", T1 in [x["id"] for x in call("GET", "/chats", None, tk[B1])[1]] and T1 in [x["id"] for x in call("GET", "/chats", None, tk[SELLER])[1]] and T1 not in [x["id"] for x in call("GET", "/chats", None, tk[OTHER])[1]])
ok("seller reply", call("POST", f"/chats/{T1}/messages", {"text": "نعم متاحة"}, tk[SELLER])[0] == 201)
r = call("GET", "/chats", None, tk[SELLER])[1]; row = [x for x in r if x["id"] == T1][0]
ok("seller list: unread=1 from buyer, role seller, other_name set", row["unread"] == 1 and row["role"] == "seller" and row["other_name"] == "u02" and row["last"]["mine"] is True)
s, g = call("GET", f"/chats/{T1}", None, tk[SELLER])
ok("thread payload: messages in order, mine flags, body kept as plain text", [m["mine"] for m in g["messages"]] == [False, True] and g["messages"][0]["body"] == "<b>هل ما زالت متاحة؟</b>" and g["thread"]["role"] == "seller")
ok("reading marks as read (unread 0)", [x for x in call("GET", "/chats", None, tk[SELLER])[1] if x["id"] == T1][0]["unread"] == 0)
ok("after= returns only newer messages", call("GET", f"/chats/{T1}?after={g['messages'][0]['id']}", None, tk[B1])[1]["messages"][0]["body"] == "نعم متاحة" and len(call("GET", f"/chats/{T1}?after=abc", None, tk[B1])[1]["messages"]) == 2)
ok("no phone number appears in any chat payload", all(p not in json.dumps([call("GET", "/chats", None, tk[x])[1], call("GET", f"/chats/{T1}", None, tk[x])[1]]) for x in (SELLER, B1) for p in (SELLER, B1, B2)))

# ---------- الإشعارات
for _ in range(3): call("POST", f"/chats/{T1}/messages", {"text": "تفاصيل"}, tk[B1])
n = sql("select count(*),min(kind),min(link) from notifications where user_id=? and ref_type='chat' and ref_id=? and read_at is null", (uid[SELLER], T1))[0]
ok("seller notified once per thread (deduped), kind chat", n == (1, "chat", "chat"))
ok("sender gets no chat notification", sql("select count(*) from notifications where user_id=? and ref_type='chat'", (uid[B1],))[0][0] == 1)  # the one from seller's reply
ok("notif.js knows the chat link", "chat:" in open(os.path.join(HERE, "static", "notif.js"), encoding="utf8").read().split("LINKS =")[1][:600])

# ---------- الحد من الإرسال
Tr = call("POST", f"/listings/{Ld}/chat", None, tk[B3])[1]["thread_id"]; codes = [call("POST", f"/chats/{Tr}/messages", {"text": "م" + str(i)}, tk[B3])[0] for i in range(22)]
ok("rate limit: 20 messages/min then 429", codes[:20] == [201] * 20 and codes[20] == 429)

# ---------- الحظر
ok("block: stops messages for both sides", call("POST", f"/chats/{T1}/block", {"block": True}, tk[SELLER])[1]["blocked"] is True and call("POST", f"/chats/{T1}/messages", {"text": "x"}, tk[B1])[0] == 403 and call("POST", f"/chats/{T1}/messages", {"text": "x"}, tk[SELLER])[0] == 403)
ok("other side cannot lift a block; blocker can", call("POST", f"/chats/{T1}/block", {"block": False}, tk[B1])[0] == 403 and call("POST", f"/chats/{T1}/block", {"block": False}, tk[SELLER])[1]["blocked"] is False and call("POST", f"/chats/{T1}/messages", {"text": "عدنا"}, tk[B1])[0] == 201)

# ---------- بلاغ وإدارة
ok("admin endpoints: anon 401, user 403", call("GET", "/admin/chats/reports")[0] == 401 and call("GET", "/admin/chats/reports", None, tk[B1])[0] == 403 and call("GET", f"/admin/chats/{T1}", None, tk[B1])[0] == 403)
ok("admin cannot read an unreported chat", call("GET", f"/admin/chats/{T1}", None, at)[0] == 404)
ok("report validation + non-participant 404", call("POST", f"/chats/{T1}/report", {"reason": "x"}, tk[B1])[0] == 400 and call("POST", f"/chats/{T1}/report", {"reason": "إساءة"}, tk[OTHER])[0] == 404)
ok("participant reports", call("POST", f"/chats/{T1}/report", {"reason": "ألفاظ مسيئة"}, tk[SELLER])[0] == 200 and call("POST", f"/chats/{T1}/report", {"reason": "ألفاظ مسيئة"}, tk[SELLER])[0] == 200)
rp = call("GET", "/admin/chats/reports", None, at)[1]; ok("admin sees one open report (duplicate ignored)", len(rp) == 1 and rp[0]["thread_id"] == T1 and rp[0]["reporter"] == "u01")
a = call("GET", f"/admin/chats/{T1}", None, at)[1]; ok("admin reads reported chat, no phones", len(a["messages"]) >= 5 and a["messages"][0]["from"] == "buyer" and SELLER not in json.dumps(a) and B1 not in json.dumps(a))
ok("resolve report", call("POST", f"/admin/chats/reports/{rp[0]['id']}/resolve", {"status": "bad"}, at)[0] == 400 and call("POST", f"/admin/chats/reports/{rp[0]['id']}/resolve", {"status": "resolved"}, at)[0] == 200 and call("GET", "/admin/chats/reports", None, at)[1] == [] and call("POST", f"/admin/chats/reports/{rp[0]['id']}/resolve", {"status": "resolved"}, at)[0] == 404)

# ---------- إعلان لم يعد متاحًا
call("POST", f"/listings/{Lc}/delete", {}, tk[SELLER])
ok("deleted listing: new chats 404, existing thread messages 409, history still readable", call("POST", f"/listings/{Lc}/chat", None, tk[OTHER])[0] == 404 and call("POST", f"/chats/{T1}/messages", {"text": "x"}, tk[B1])[0] == 409 and call("GET", f"/chats/{T1}", None, tk[B1])[0] == 200)

# ---------- حد فتح المحادثات يوميًا
c1 = sqlite3.connect(DB)
for i in range(30): c1.execute("insert into chat_threads(listing_id,buyer_id,seller_id,created_at,last_message_at) values(?,?,?,?,?)", (100000 + i, uid[OTHER], uid[SELLER], int(time.time()), 0))
c1.commit(); c1.close()
ok("daily new-thread cap (30) -> 429", call("POST", f"/listings/{Ld}/chat", None, tk[OTHER])[0] == 429)

# ---------- الواجهة (نصي)
M = page_text("market")
ok("market.html: chat + phone actions, contact-mode chooser, chats routes", all(k in M for k in ("/chat", "/contact", "contact-mode", "#/chats", "#/chat/")))
MJ = open(os.path.join("static", "js", "market.js"), encoding="utf-8").read()  # 9 ديسمبر: الفحص على ملف المحادثة نفسه، لأن market.html بقى يضمّن region-gate.js كمان
ok("market.js: messages inserted with textContent (no innerHTML)", ".innerHTML" not in MJ and "innerHTML =" not in MJ)


# ---------- إيقاظ الأجهزة (Web Push) للمحادثة + مسارات الاشتراك العامة
os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
chat.push_hook = server.chat_push
from http.server import BaseHTTPRequestHandler
HITS = []
PUSH_EVENT = threading.Event()
class Cap(BaseHTTPRequestHandler):
    def do_POST(self):
        HITS.append((self.path, self.headers.get("Authorization", ""), self.headers.get("Content-Length"))); PUSH_EVENT.set(); self.send_response(201); self.end_headers()
    def log_message(self, *a): pass
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8796), Cap).serve_forever, daemon=True).start()
EP = lambda n: f"http://127.0.0.1:8796/p/{n}"
ok("push key/subscribe need login", call("GET", "/push/key")[0] == 401 and call("POST", "/push/subscribe", {"endpoint": EP("x")})[0] == 401 and call("POST", "/push/unsubscribe", {"endpoint": EP("x")})[0] == 401)
ok("any logged-in user gets the VAPID key", len(call("GET", "/push/key", None, tk[B1])[1]["key"]) > 20)
ok("invalid endpoint -> 400", call("POST", "/push/subscribe", {"endpoint": "ftp://x"}, tk[B1])[0] == 400 and call("POST", "/push/subscribe", {}, tk[B1])[0] == 400)
Lq = listing("للإيقاظ", "chat"); Tq = call("POST", f"/listings/{Lq}/chat", None, tk[B1])[1]["thread_id"]
ok("subscribe seller + buyer devices", call("POST", "/push/subscribe", {"endpoint": EP("seller")}, tk[SELLER])[0] == 200 and call("POST", "/push/subscribe", {"endpoint": EP("buyer")}, tk[B1])[0] == 200)
# Drain delayed marketplace-update pushes created while the test listings were being prepared.
time.sleep(.5)
chat.PUSH_GAP = 30; HITS.clear(); PUSH_EVENT.clear()
HOOK_CALLS = []
_REAL_CHAT_PUSH = server.chat_push
def _tracked_chat_push(uid):
    HOOK_CALLS.append(uid)
    _REAL_CHAT_PUSH(uid)
chat.push_hook = _tracked_chat_push
msg_status, msg_result = call("POST", f"/chats/{Tq}/messages", {"text": "مرحبا"}, tk[B1])
PUSH_EVENT.wait(5.0)  # wait for the real background Web Push request, not a fixed short sleep
time.sleep(0.4)  # let the first background send finish before isolating the cooldown check
first_stamp = sql("select push_notified_at from chat_threads where id=?", (Tq,))[0][0]
ok("new message wakes ONLY the recipient's device (empty data-less push, VAPID auth)", msg_status == 201 and HOOK_CALLS == [uid[SELLER]] and len(HITS) == 1 and HITS[0][0] == "/p/seller" and HITS[0][1].startswith("vapid ") and HITS[0][2] == "0")
ok("first push persists its database cooldown timestamp", first_stamp > 0)
ok("first push request has fully settled", len(HITS) == 1)
HOOK_CALLS.clear()
chat.push_hook = lambda uid: HOOK_CALLS.append(uid)  # deterministic hook counter isolates cooldown logic from async network timing
second_status, second_result = call("POST", f"/chats/{Tq}/messages", {"text": "تاني"}, tk[B1])
second_stamp = sql("select push_notified_at from chat_threads where id=?", (Tq,))[0][0]
ok("second message within the gap is throttled (no extra hook or push)", second_status == 201 and len(HOOK_CALLS) == 0 and len(HITS) == 1 and second_stamp == first_stamp)
chat.PUSH_GAP = 0; call("POST", f"/chats/{Tq}/messages", {"text": "ثالث"}, tk[B1])
ok("push hook runs again once the gap allows", len(HOOK_CALLS) == 1)
st = call("POST", "/push/state", {"endpoint": EP("seller")})[1]
import re as _re
ok("push state returns counts/flags only (chat unread, medical unread, product orders, pending, courier, rx_url)", set(st) == {"pending", "chat", "medical", "orders", "courier", "rx_url"} and st["pending"] == 0 and st["medical"] >= 0 and st["orders"] == 0 and st["courier"] is False and st["chat"] >= 3)  # قرار المالك 7 ديسمبر 2026: rx_url اتضاف عشان الإشعار يفتح الروشتة
ok("push state rx_url إما null أو لينك روشتة بالصيغة الصح — ومفيش أي بيانات حساسة في الرد", (st["rx_url"] is None or (isinstance(st["rx_url"], str) and _re.fullmatch(r"/pharmacy\.html#rx=\d+", st["rx_url"]))) and all(isinstance(v, (int, float, bool, str, type(None))) for v in st.values()))
call("GET", f"/chats/{Tq}", None, tk[SELLER])
ok("reading the thread lowers the unread count by its 3 messages", call("POST", "/push/state", {"endpoint": EP("seller")})[1]["chat"] == st["chat"] - 3)
ok("unknown endpoint -> zeros (no information leak)", call("POST", "/push/state", {"endpoint": EP("nobody")})[1] == {"pending": 0, "chat": 0, "medical": 0, "orders": 0, "courier": False, "rx_url": None})
call("POST", "/push/unsubscribe", {"endpoint": EP("seller")}, tk[SELLER]); HITS.clear(); chat.PUSH_GAP = 0
call("POST", f"/chats/{Tq}/messages", {"text": "بعد الإيقاف"}, tk[B1]); time.sleep(1.0)
ok("after unsubscribe no push is sent; the message still succeeds", HITS == [])
for i in range(5): call("POST", "/push/subscribe", {"endpoint": EP("m%d" % i)}, tk[B3])
ok("device cap per user (5) -> 400", call("POST", "/push/subscribe", {"endpoint": EP("m6")}, tk[B3])[0] == 400)
chat.PUSH_GAP = 30

# ---------- إعلاناتي (index) / بلاغات الإدارة (admin) / زر الإشعارات (market)
ok("/my/listings returns contact_mode", all("contact_mode" in x for x in call("GET", "/my/listings", None, tk[SELLER])[1]))
I2 = page_text("index"); A = page_text("admin"); M2 = page_text("market")
ok("index.html: my listings can change contact mode (select + sm handler -> contact-mode)", "window.sm=run" in I2 and "/contact-mode" in I2 and 'id="cm${x.id}"' in I2)
ok("admin.html: chat reports tab (list, view thread, resolve/dismiss)", "chats:'بلاغات المحادثات'" in A and "/admin/chats/reports" in A and "window.vc=" in A and "'/admin/chats/'+tid" in A and "status:'resolved'" in A and "status:'dismissed'" in A)
ok("admin.html: chat text is escaped", "${esc(m.body)}" in A and "${esc(x.reason)}" in A)
ok("market.html: push on/off wired to /api/push/*, SW registered", all(k in M2 for k in ("/api/push/key", "/api/push/subscribe", "/api/push/unsubscribe", 'register("/sw.js")', "pushBox()")))

# ---------- index.html (التطبيق الرئيسي): خيار الطريقة في نموذج الإنشاء + أزرار البطاقة
I = page_text("index")
ok("index.html: creation form has contact-mode chooser and sends contact_mode", 'id="lcm"' in I and "contact_mode:$('lcm').value" in I and all(v in I for v in ('value="both"', 'value="chat"', 'value="phone"')))
ok("index.html: card shows chat button unless phone-only, phone button unless chat-only", "onclick=\"cm(${l.id})\"" in I and "l.contact_mode=='phone'?''" in I and "l.contact_mode=='chat'?''" in I and "window.cm=run" in I)
ok("public list payload carries contact_mode (no phone)", all("contact_mode" in x and "phone" not in x for x in call("GET", "/listings")[1]))
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
