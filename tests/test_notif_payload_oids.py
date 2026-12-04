import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""كل إشعار لازم يحمل مكانه الصح: رقم الطلب/المحادثة + الشاشة، و/community.html مسموح في الـpayload."""
import json, os, sys, tempfile, time, inspect
os.environ["LAQINO_DB"] = tempfile.mktemp(prefix="laqino-oids-", suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, fcm, chat, shop_delivery
server.init("01000000000", "AdminPass123")
c = server.db()
def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n, flush=True)
    if not cond: sys.exit(1)
cap = {}
def fake_send(cc, uids, ttl=300, kind="order", target=None, oid=None, oid_kind=None):
    cap.update(uids=list(uids), kind=kind, target=target, oid=oid, oid_kind=oid_kind); return len(uids)
orig = fcm.send; fcm.send = fake_send
try:
    c.execute("INSERT INTO fcm_tokens_user(user_id,token,platform,created_at,updated_at) VALUES(9,'T'||'1'*151,'android',?,?)", (int(time.time()), int(time.time()))); c.commit()
    server.courier_order_push(9, 77); time.sleep(0.8)
    ok("إشعار المندوب: order_update + /courier.html + رقم الطلب (%s)" % cap,
       cap.get("kind") == "order_update" and cap.get("target") == "/courier.html" and cap.get("oid") == 77 and cap.get("oid_kind") == "delivery")
    cap.clear()
    server.order_update_push(9, 78); time.sleep(0.8)
    ok("إشعار العميل: order_update على \"/\" + رقم الطلب (%s)" % cap,
       cap.get("kind") == "order_update" and cap.get("target") == "/" and cap.get("oid") == 78)
    cap.clear()
    server.chat_push(9, 55); time.sleep(0.8)
    ok("إشعار المحادثة: chat + رقم المحادثة (%s)" % cap, cap.get("kind") == "chat" and cap.get("oid") == 55 and cap.get("target") == "/market.html#/chats")
finally:
    fcm.send = orig
m = fcm.build_message("t", "community", 60, "/community.html")["message"]
ok("/community.html مسموح في الـurl (%s)" % m["data"].get("url"), m["data"].get("url") == "/community.html")
ok("نص community مش نص المندوب", m["notification"]["body"] == fcm.TEXTS["community"] != fcm.TEXTS["order"])
got = {}
shop_delivery._H["courier_push"] = lambda uid, oid=None: got.update(uid=uid, oid=oid)
shop_delivery._best_effort_push("courier_push", 9, 77)
ok("shop_delivery بيمرر رقم الطلب للمندوب (%s)" % got, got.get("uid") == 9 and got.get("oid") == 77)
got.clear(); shop_delivery._best_effort_push("courier_push", 9)
ok("من غير رقم: الهوك بمعامل واحد زي الأول", got.get("uid") == 9 and got.get("oid") is None)
shop_delivery._H["courier_push"] = lambda uid: got.update(one_arg=uid)
try:
    shop_delivery._best_effort_push("courier_push", 9, 77)
    ok("هوك قديم بمعامل واحد لسه شغال", got.get("one_arg") == 9)
except Exception as e:
    ok("هوك قديم بمعامل واحد لسه شغال (%r)" % (e,), False)
ok("chat.py بيمرر رقم المحادثة للهوك", 'hook(other, t["id"])' in inspect.getsource(chat._finish_send))
print("كل اختبارات الـpayloads نجحت", flush=True)
