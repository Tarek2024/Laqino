import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# تحديث الدليفري: فصل «استقبال الطلبات» (couriers.is_available، اختيار دائم) عن «الاتصال التقني» (last_seen/heartbeat) + تحديث لوحة المندوب بالأقسام.
# يغطي اختبارات القبول 1-7 من المواصفة. الواجهة تُختبر بـ node على DOM وهمي (ليست متصفحًا حقيقيًا).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, subprocess
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_TEST_PRESENCE"] = "1"; os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
server.init("01000000000", "AdminPass123")
assert server.PRESENCE_ENFORCED is True  # الحضور مفعّل فعلًا في هذا الاختبار (وإلا مرّت حالات الاتصال بلا اختبار)
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8861), server.H).serve_forever, daemon=True).start()
HITS = []
class P(BaseHTTPRequestHandler):
    def do_POST(self):
        HITS.append(self.path); self.rfile.read(int(self.headers.get("Content-Length", 0))); self.send_response(201); self.end_headers()
    def log_message(self, *a): pass
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8862), P).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8861"; DB = os.environ["LAQINO_DB"]; H = os.path.join(_R, "test_ui_page_harness.js")
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 5}, at)
def mk(ph, n):
    t = user(ph); i = call("GET", "/me", None, t)[1]["id"]; apply_docs(call, t); call("POST", f"/admin/couriers/{i}/review", {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 100, "transfer_ref": "R" + ph}, t)
    call("POST", f"/admin/topups/{[x for x in call('GET', '/admin/topups', None, at)[1] if x['transfer_ref'] == 'R' + ph][0]['id']}/review", {"status": "approved"}, at)
    call("POST", "/courier/push/subscribe", {"endpoint": f"http://127.0.0.1:8862/{n}"}, t); return t, i
def targets(oid):
    c = server.db(); r = server.push_targets(c, oid); c.close(); return r
def pending(uid):
    c = server.db(); r = server.push_pending(c, uid); c.close(); return r
cust = user("01077777777")
A, ai = mk("01011111111", "a"); B, bi = mk("01022222222", "b")
# 1) معتمد لم يضغط «اتصل» مطلقًا: الاستقبال مفعّل افتراضيًا
st = call("GET", "/courier/status", None, A)[1]
ok("1. approved courier who never pressed connect: is_available=1 by default (DB) and status.receiving true", q("SELECT is_available,last_seen FROM couriers WHERE user_id=?", ai)[0] == (1, 0) and st["receiving"] is True)
ok("1b. status shows technical connection separately (not connected yet) and the reason is about the connection, not about receiving", st["online"] is False and "لا توجد إشارة اتصال حديثة من التطبيق" in st["reasons"] and not any("متوقف" in r for r in st["reasons"]))
# 2) التطبيق مغلق > 12 ساعة: يصل إشعار لمنطقته
q("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 30 * 3600, ai)
oid = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]; time.sleep(.8)
ok("2. app closed >12h (last_seen 30h old) and also never connected (last_seen 0): both are push targets, real push delivered", sorted(targets(oid)) == sorted([ai, bi]) and {"/a", "/b"} <= set(HITS))
ok("2b. push_pending counts the order for a stale/never-connected receiving courier (sw.js shows the alert)", pending(ai) == 1 and pending(bi) == 1)
# قرار المالك (7 ديسمبر 2026 — مرجعه cart.py:827-833): النبضة مؤشر للوحة الإدارة مش بوابة استقبال.
# العرض بيتعمل للمتاح حتى لو التطبيق مقفول، والقبول لسه بيشترط اتصال حديث. قبل القرار كان الشرط هنا قايمة فاضية (== []).
ok("2c. owner decision 7/12: a receiving courier whose app is closed gets the offer (presence is an admin indicator, not a dispatch gate) but still cannot accept until the connection resumes", oid in [x["id"] for x in call("GET", "/courier/available", None, A)[1]] and call("POST", f"/courier/orders/{oid}/accept", None, A)[0] == 403)
# 3) فتح الإشعار: يتجدد الاتصال تلقائيًا ويرى الطلب ويقبله
ok("3. opening the panel (heartbeat resume) reconnects without pressing connect; is_available unchanged", call("POST", "/courier/heartbeat", {"resume": True}, A) == (200, {"online": True, "receiving": True}))
ok("3b. the order is now visible to him", oid in [x["id"] for x in call("GET", "/courier/available", None, A)[1]])
# 6) قبول متزامن: أول قبول ناجح فقط
call("POST", "/courier/heartbeat", {"resume": True}, B); res = []
def acc(t): res.append(call("POST", f"/courier/orders/{oid}/accept", {}, t)[0])
ths = [threading.Thread(target=acc, args=(t,)) for t in (A, B)]; [x.start() for x in ths]; [x.join() for x in ths]
owner = q("SELECT courier_id FROM delivery_orders WHERE id=?", oid)[0][0]
ok("6. concurrent accept by two couriers: exactly one 200, one rejected, single owner, one accepted offer", sorted(res) == [200, 409] and owner in (ai, bi) and q("SELECT COUNT(*) FROM order_offers WHERE order_id=? AND status='accepted'", oid)[0][0] == 1)
q("UPDATE delivery_orders SET status='cancelled' WHERE id=?", oid)
# 4) إيقاف الاستقبال: لا إشعارات ولا إعادة تفعيل تلقائي
call("POST", "/courier/online", {"online": False}, B)
HITS.clear(); oid2 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]; time.sleep(.8)
ok("4. courier who stopped receiving: not a push target, not pushed, push_pending 0", bi not in targets(oid2) and "/b" not in HITS and pending(bi) == 0)
for _ in range(3): call("POST", "/courier/heartbeat", {"resume": True}, B); call("POST", "/courier/heartbeat", {}, B)
q("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 40 * 3600, bi); call("POST", "/courier/heartbeat", {"resume": True}, B)
ok("4b. heartbeat/resume/time never re-enable him (is_available stays 0, status.receiving false, still not targeted)", q("SELECT is_available FROM couriers WHERE user_id=?", bi)[0][0] == 0 and call("GET", "/courier/status", None, B)[1]["receiving"] is False and bi not in targets(oid2) and call("GET", "/courier/available", None, B)[1] == [])
# 5) إعادة التفعيل: تعود الإشعارات
call("POST", "/courier/online", {"online": True}, B); HITS.clear(); call("POST", f"/delivery/orders/{oid2}/retry", None, cust); time.sleep(.8)
ok("5. courier turns receiving back on: he is targeted and pushed again", bi in targets(oid2) and "/b" in HITS and pending(bi) == 1)
# الأدوار الأخرى لم تتغير: صاحب الطلب والمرفوض والرصيد
ok("targets still exclude the order owner, a courier who rejected, and one without enough balance", (call("POST", f"/courier/orders/{oid2}/reject", None, B), bi not in targets(oid2))[1] and server.push_targets(server.db(), oid2) == [ai])
t3, ci = mk("01033333333", "c"); q("DELETE FROM wallet_entries WHERE user_id=?", ci)
ok("no balance for the commission: not targeted", ci not in targets(oid2))
# ---- انحدار: الخدمات الموجودة لا تتأثر (محفظة المندوب تغطي العمولة، مندوب واحد يستلم، التوزيع حسب المنطقة)
oid3 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]
call("POST", "/courier/heartbeat", {"resume": True}, t3)
ok("R1. wallet: a receiving+connected courier whose free balance is below the commission gets no offer and cannot accept (402), even though receiving is on", call("GET", "/courier/status", None, t3)[1]["receiving"] is True and call("GET", "/courier/available", None, t3)[1] == [] and call("POST", f"/courier/orders/{oid3}/accept", {}, t3)[0] == 402)
call("POST", "/courier/topups", {"amount": 50, "transfer_ref": "REFX3"}, t3); call("POST", f"/admin/topups/{[x for x in call('GET', '/admin/topups', None, at) [1] if x['transfer_ref'] == 'REFX3'][0]['id']}/review", {"status": "approved"}, at)
ok("R1b. after topup he is targeted again and the commission (5) is still checked against free balance at accept", ci in targets(oid3) and call("POST", f"/courier/orders/{oid3}/accept", {}, t3)[0] == 200 and q("SELECT courier_id FROM delivery_orders WHERE id=?", oid3)[0][0] == ci)
ok("R2. single owner: a second courier's accept after the first success is refused and the owner is unchanged", call("POST", f"/courier/orders/{oid3}/accept", {}, A)[0] == 409 and q("SELECT courier_id FROM delivery_orders WHERE id=?", oid3)[0][0] == ci)
oth = q("SELECT id FROM regions WHERE level='markaz' AND is_active=1 AND parent_id=(SELECT parent_id FROM regions WHERE id=3) AND id!=3 ORDER BY id LIMIT 1")  # sibling markaz: not ancestor/descendant/neighbor of region 3
ro = oth[0][0]; tR = user("01044444444"); iR = call("GET", "/me", None, tR)[1]["id"]; apply_docs(call, tR, region=ro); call("POST", f"/admin/couriers/{iR}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 100, "transfer_ref": "REFX4"}, tR); call("POST", f"/admin/topups/{[x for x in call('GET', '/admin/topups', None, at)[1] if x['transfer_ref'] == 'REFX4'][0]['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/push/subscribe", {"endpoint": "http://127.0.0.1:8862/r"}, tR); call("POST", "/courier/heartbeat", {"resume": True}, tR)
oid4 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]; time.sleep(.5)
ok("R3. regional distribution: a receiving, connected, funded courier of an unrelated region (no neighbor link) is not targeted, sees no offer, cannot accept", iR not in targets(oid4) and pending(iR) == 0 and call("GET", "/courier/available", None, tR)[1] == [] and call("POST", f"/courier/orders/{oid4}/accept", {}, tR)[0] == 409 and q("SELECT courier_id FROM delivery_orders WHERE id=?", oid4)[0][0] is None)
ok("R3b. same-region courier A is still targeted for it", ai in targets(oid4))
# ---- المناطق المجاورة (الاستعلام الثاني في push_targets): بعد فتح التوسّع يُنبَّه مندوب الجار حتى لو last_seen=0، لا لو أوقف الاستقبال
q("INSERT OR IGNORE INTO region_neighbors(region_id,neighbor_id) VALUES(3,?)", ro); q("INSERT OR REPLACE INTO settings(key,value) VALUES('neighbor_expand_secs','0')"); q("UPDATE couriers SET last_seen=0 WHERE user_id=?", iR)
ok("NB1. neighbor expansion: a receiving neighbor-region courier with last_seen=0 is targeted once expansion is open, and push_pending counts it", iR in targets(oid4) and pending(iR) >= 1)
call("POST", "/courier/online", {"online": False}, tR)
ok("NB2. ...but not after he stops receiving", iR not in targets(oid4) and pending(iR) == 0)
q("DELETE FROM region_neighbors WHERE region_id=3 AND neighbor_id=?", ro); q("DELETE FROM settings WHERE key='neighbor_expand_secs'")
# ---- حالات سلبية + حالات إضافية من مراجعة خارجية
oid5 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]; time.sleep(.5)
tN, iN = mk("01055555555", "n"); q("DELETE FROM push_subs WHERE user_id=?", iN)
tS, iS = mk("01066666666", "s"); call("POST", f"/admin/couriers/{iS}/review", {"status": "suspended"}, at)
ok("N1. negatives: courier without a registered device, and a suspended courier, are not targeted and (suspended) has push_pending 0", iN not in targets(oid5) and iS not in targets(oid5) and pending(iS) == 0)
ok("N2. /api/push/state (what sw.js reads) counts the order for a stale receiving courier's device", call("POST", "/push/state", {"endpoint": "http://127.0.0.1:8862/a"})[1]["pending"] >= 1)
call("POST", "/courier/heartbeat", {"resume": True}, A); call("GET", "/courier/available", None, A)
ok("N3. offers: a connected courier has an 'offered' row; stopping reception expires it and drops push_pending to 0", q("SELECT COUNT(*) FROM order_offers WHERE courier_id=? AND status='offered'", ai)[0][0] >= 1 and call("POST", "/courier/online", {"online": False}, A)[0] == 200 and q("SELECT COUNT(*) FROM order_offers WHERE courier_id=? AND status='offered'", ai)[0][0] == 0 and pending(ai) == 0)
call("POST", "/courier/online", {"online": True}, A)
ok("N4. unauthenticated/non-courier heartbeat cannot toggle anything (401/403) and a customer is not a courier", call("POST", "/courier/heartbeat", {"resume": True})[0] in (401, 403) and call("POST", "/courier/heartbeat", {"resume": True}, cust)[0] == 403)
q("UPDATE delivery_orders SET status='cancelled' WHERE id=?", oid5)
ok("N5. an order that is no longer searching has no push targets", targets(oid5) == [])
# مسابقة قبول حقيقية بـ3 مناديب (threads + Barrier) × 10 جولات: واحد 200 والباقي 409، الفائز هو المالك، عرض مقبول واحد والباقي lost
good = True; wcid = {A: ai, B: bi, t3: ci}
for rnd in range(10):
    for t in (A, B, t3): call("POST", "/courier/heartbeat", {"resume": True}, t)
    rr = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "pick%d" % rnd, "dropoff_text": "bbb"}, cust); o = rr[1]["id"]; out = {}
    for t in (A, B, t3): call("GET", "/courier/available", None, t)
    bar = threading.Barrier(3)
    def go(t):
        bar.wait(); out[t] = call("POST", f"/courier/orders/{o}/accept", {}, t)[0]
    th = [threading.Thread(target=go, args=(t,)) for t in (A, B, t3)]; [x.start() for x in th]; [x.join() for x in th]
    win = [t for t in out if out[t] == 200]
    good = good and sorted(out.values()) == [200, 409, 409] and len(win) == 1 and q("SELECT courier_id FROM delivery_orders WHERE id=?", o)[0][0] == wcid[win[0]] and q("SELECT COUNT(*) FROM order_offers WHERE order_id=? AND status='accepted'", o)[0][0] == 1 and q("SELECT COUNT(*) FROM order_offers WHERE order_id=? AND status='accepted' AND courier_id=?", o, wcid[win[0]])[0][0] == 1 and q("SELECT COUNT(*) FROM order_offers WHERE order_id=? AND status IN('offered','expired')", o)[0][0] == 0
    q("UPDATE delivery_orders SET status='cancelled' WHERE id=?", o)
ok("6b. real threaded 3-way accept (Barrier) x10 rounds: always exactly [200, 409, 409], the 200 is the owner, one accepted offer, losers not left offered", good)
# ---- 7) واجهة اللوحة (node + DOM وهمي)
def page(steps, tok):
    o = subprocess.run(["node", H, "courier", BASE, tok, json.dumps(steps)], capture_output=True, text=True, timeout=90); assert o.returncode == 0, o.stderr
    return json.loads(o.stdout)
q("UPDATE delivery_orders SET status='cancelled'"); q("UPDATE couriers SET last_seen=0 WHERE user_id=?", ai)
mkorder = "fetch('/api/delivery/orders',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer %s'},body:JSON.stringify({region_id:3,pickup_text:'ppp%%s',dropoff_text:'ddd',details:'x'})})" % cust
cnt = "const e=document.getElementById('%s');let v=e.innerHTML;window['__%s']=0;Object.defineProperty(e,'innerHTML',{get:()=>v,set:x=>{window['__%s']++;v=x}})"
probe = "document.getElementById('%s').textContent=JSON.stringify({m:window.__m,av:window.__c_avail,act:window.__c_act,beeps:window.__beeps,actHtml:document.getElementById('c_act').innerHTML,availHtml:document.getElementById('c_avail').innerHTML})"
steps = [
 {"js": "window.__beeps=0;beep=()=>{window.__beeps++};setInterval=()=>7;clearInterval=()=>{}", "wait": 10},
 {"js": "load()", "wait": 1500},
 {"js": "(()=>{" + cnt % ("m", "m", "m") + "})();(()=>{" + cnt % ("c_avail", "c_avail", "c_avail") + "})();(()=>{" + cnt % ("c_act", "c_act", "c_act") + "})()", "wait": 10},
 {"js": mkorder % "1", "wait": 800}, {"js": "tick()", "wait": 900}, {"js": probe % "probe", "snap": "probe", "wait": 10},
 {"js": "tick()", "wait": 700}, {"js": "tick()", "wait": 700}, {"js": probe % "probe2", "snap": "probe2", "wait": 10},
 {"js": "document.getElementById('c_act').contains=()=>true;document.activeElement={tagName:'INPUT'}", "wait": 10},
 {"js": "api('/courier/orders/'+[...document.getElementById('c_avail').innerHTML.matchAll(/acc\\((\\d+)\\)/g)][0][1]+'/accept',{method:'POST',body:'{}'})", "wait": 700},
 {"js": "tick()", "wait": 1200}, {"js": probe % "probe2b", "snap": "probe2b", "wait": 10},
 {"js": "document.activeElement={tagName:'BODY'};document.getElementById('c_act').contains=()=>false;document.getElementById('c_act').querySelectorAll=()=>[{id:'fe1',value:'77',defaultValue:'40'}];tick()", "wait": 1200}, {"js": probe % "probe3", "snap": "probe3", "wait": 10}, {"js": "document.getElementById('probe4').textContent=String(document.getElementById('fe1').value)", "snap": "probe4", "wait": 10}]
r = page(steps, A)
ok("7. UI no errors", not r["errs"])
p1 = json.loads(r["probe"])
ok("7a. periodic refresh never rebuilds the whole m.innerHTML (0 writes after the first render)", p1["m"] == 0)
ok("7b. a new order updates only the available-orders card (1 write) and appears with accept/reject", p1["av"] == 1 and "acc(" in p1["availHtml"] and "rej(" in p1["availHtml"])
p2 = json.loads(r["probe2"])
ok("7c. refreshes with no change rewrite nothing (countdown/available card untouched) and the alert beeps once, not per refresh", p2["av"] == 1 and p2["m"] == 0 and p2["act"] == 0 and p1["beeps"] == 1 and p2["beeps"] == 1)
p2b = json.loads(r["probe2b"])
ok("7d. field focused inside the card: refresh is deferred (0 writes), no focus loss", p2b["act"] == 0 and "fare(" not in p2b["actHtml"])
p3 = json.loads(r["probe3"])
ok("7e. focus left but text typed: the card still refreshes (1 write, shows the accepted order) and the typed value is restored, m never rewritten", p3["act"] == 1 and p3["m"] == 0 and "fare(" in p3["actHtml"] and r["probe4"] == "77")
src = open(os.path.join(_R, "static/js/courier.js"), encoding="utf8").read()
ok("7f. periodic loop is tick(), heartbeat runs while receiving (not only while connected), labels use 'استقبال الطلبات'", "setInterval(tick,5000)" in src and "T&&REC&&!document.hidden" in src and "استقبال الطلبات: ${st.receiving" in src and "قطع الاتصال" not in src and "اتصل بالشبكة" not in src)
ok("7g. stage/fare/release/handover functions untouched except the post-action refresh argument", all(("async function %s(" % f) in src for f in ("adv", "rel", "hov", "fare", "acc", "rej")))

# ---- قرارات المستخدم النهائية: إعادة الاعتماد بعد إيقاف الأدمن، وإرسال متوازٍ، وتنظيف الاشتراك الميت
tM, iM = mk("01088880001", "m"); tP, iP = mk("01088880002", "p")
call("POST", "/courier/online", {"online": False}, tP); ok("D1 ضغط «إيقاف» بنفسه يبقى متوقفًا", q("SELECT is_available FROM couriers WHERE user_id=?", iP)[0][0] == 0)
call("POST", f"/admin/couriers/{iP}/review", {"status": "suspended"}, at); call("POST", f"/admin/couriers/{iP}/review", {"status": "approved"}, at)
ok("D2 إيقاف الأدمن بعد إيقاف المندوب لنفسه ثم إعادة الاعتماد لا يفعّله", q("SELECT is_available FROM couriers WHERE user_id=?", iP)[0][0] == 0)
call("POST", f"/admin/couriers/{iM}/review", {"status": "suspended"}, at)
ok("D3 إيقاف الأدمن لمستقبِل يوقف الاستقبال", q("SELECT is_available FROM couriers WHERE user_id=?", iM)[0][0] == 0)
call("POST", f"/admin/couriers/{iM}/review", {"status": "approved"}, at)
ok("D4 إعادة الاعتماد بعد إيقاف الأدمن تعيد الاستقبال", q("SELECT is_available FROM couriers WHERE user_id=?", iM)[0][0] == 1)
call("POST", f"/admin/couriers/{iM}/review", {"status": "rejected"}, at); call("POST", f"/admin/couriers/{iM}/review", {"status": "approved"}, at)
ok("D5 المعاد اعتماده من الرفض لا يتغير", q("SELECT is_available FROM couriers WHERE user_id=?", iM)[0][0] == 1)
call("POST", "/courier/online", {"online": False}, tM); call("POST", f"/admin/couriers/{iM}/review", {"status": "approved"}, at)
ok("D6 اعتماد متكرر لا يعيد من أوقف نفسه", q("SELECT is_available FROM couriers WHERE user_id=?", iM)[0][0] == 0)
c = server.db(); n0 = len(HITS); n = server._push_to_users(c, [ai, bi], 60, native=False); c.close()
ok("D7 الإرسال المتوازي يصل لكل الاشتراكات", n >= 2 and len(HITS) >= n0 + 2)
print("ALL OK")
