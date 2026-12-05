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
    ok("إشعار المندوب: courier_order + /courier.html + رقم الطلب (%s)" % cap,
       cap.get("kind") == "courier_order" and cap.get("target") == "/courier.html" and cap.get("oid") == 77 and cap.get("oid_kind") == "delivery")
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
m2 = fcm.build_message("t", "courier_order", 60, "/courier.html", oid=77, oid_kind="delivery")["message"]
ok("payload المندوب: kind/courier_order + url + oid + oid_kind (%s)" % m2["data"], m2["data"] == {"kind": "courier_order", "url": "/courier.html", "oid": "77", "oid_kind": "delivery"})
ok("نص courier_order مش نص طلب جديد ولا نص العميل", m2["notification"]["body"] == fcm.TEXTS["courier_order"] and m2["notification"]["body"] not in (fcm.TEXTS["order"], fcm.TEXTS["order_update"]))
# --- الإشعارات المخزّنة: المندوب courier_order والعميل order ---
now = int(time.time())
for _u, _role in ((41, "customer"), (42, "courier")):
    c.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,role,created_at) VALUES(?,?,?,?,?,?,?)", (_u, "0100000%04d" % _u, "u%d" % _u, "x", "s", _role, now))
c.commit()
c.execute("INSERT INTO delivery_orders(id,customer_id,region_id,pickup_text,dropoff_text,fee,created_at,updated_at,status,courier_id) VALUES(9001,41,1,'أ','ب',20,?,?,'assigned',42)", (now, now)); c.commit()
c.execute("UPDATE delivery_orders SET status='completed' WHERE id=9001"); c.commit()
rows = {r[0]: r[1] for r in c.execute("SELECT user_id,ref_type FROM notifications WHERE ref_id=9001").fetchall()}
ok("حالة الطلب: العميل ref_type=order والمندوب ref_type=courier_order (%s)" % rows, rows.get(41) == "order" and rows.get(42) == "courier_order")
c.execute("DELETE FROM notifications WHERE ref_id=9001"); c.execute("UPDATE delivery_orders SET status='assigned',courier_id=42 WHERE id=9001"); c.commit()
c.execute("UPDATE delivery_orders SET fare_status='proposed' WHERE id=9001"); c.commit()
c.execute("DELETE FROM notifications WHERE ref_id=9001 AND kind='order.fare' AND user_id=41"); c.commit()
c.execute("UPDATE delivery_orders SET fare_status='approved' WHERE id=9001"); c.commit()
r2 = c.execute("SELECT ref_type FROM notifications WHERE user_id=42 AND ref_id=9001 AND kind='order.fare'").fetchone()
ok("موافقة الأجرة للمندوب: ref_type=courier_order (%s)" % (r2[0] if r2 else None), bool(r2) and r2[0] == "courier_order")
c.execute("DELETE FROM notifications WHERE ref_id=9001"); c.execute("UPDATE delivery_orders SET courier_id=NULL WHERE id=9001"); c.commit()
r3 = c.execute("SELECT ref_type FROM notifications WHERE user_id=42 AND ref_id=9001 AND kind='order.released'").fetchone()
ok("سحب الطلب من المندوب: ref_type=courier_order (%s)" % (r3[0] if r3 else None), bool(r3) and r3[0] == "courier_order")
ok("chat.py بيمرر رقم المحادثة للهوك", 'hook(other, t["id"])' in inspect.getsource(chat._finish_send))
print("كل اختبارات الـpayloads نجحت", flush=True)
