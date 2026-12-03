#!/usr/bin/env python3
"""Play the shop owners and the courier on a seeded TEST instance, so one person can run a full cart trip with the app.
Usage: python3 testenv/play.py BASE_URL COMMAND [arg]
  status                 show the customer's latest cart order, its stops and fare
  shops-accept           every shop owner accepts all new stops
  shops-ready            every shop owner marks all accepted stops ready
  shop-reject SHOP_ID    that shop rejects its open stop (tests mid-trip rejection)
  courier-take [FEE]     courier 1 accepts the first available order and proposes FEE (default: the reference fee)
  courier-pick           courier picks up every stop still open (needs the customer's fare approval first)
  courier-deliver        courier goes heading -> arrived -> handover (reads the delivery code from the customer's own order; test convenience)
Accounts are the fake seed accounts (testenv/seed_test_instance.py). Never use against production."""
import sys, json, urllib.request, urllib.error
BASE = sys.argv[1].rstrip("/"); CMD = sys.argv[2] if len(sys.argv) > 2 else "status"; ARG = sys.argv[3] if len(sys.argv) > 3 else None
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def login(ph): return call("POST", "/login", {"phone": ph, "password": "test1234"})[1]["token"]
def shows(tag, r): print(tag, r[0], json.dumps(r[1], ensure_ascii=False)[:160])
cust = login("01090001001"); courier = login("01090002001")
call("POST", "/courier/online", {"online": True}, courier); call("POST", "/courier/heartbeat", {}, courier)  # presence expires if the courier app is not open
if CMD == "status":
    for o in call("GET", "/cart/orders", None, cust)[1][:1]:
        print("order", o["id"], o["status"], "fare:", o["fare_status"], o["fee"], "code:", o["delivery_code"])
        for s in o["stops"]: print("  stop", s["id"], s["shop_name"], s["stop_status"], s["reject_reason"] or "")
elif CMD in ("shops-accept", "shops-ready"):
    act = "accept" if CMD == "shops-accept" else "ready"; want = "new" if act == "accept" else "accepted"
    for sid in range(1, 5):
        t = login("0109000%04d" % sid)
        for s in call("GET", "/cart/shop/%d/stops" % sid, None, t)[1]:
            if s["status"] == want: shows("shop %d stop %d %s" % (sid, s["stop_id"], act), call("POST", "/cart/shop/%d/stops/%d/%s" % (sid, s["stop_id"], act), {}, t))
elif CMD == "shop-reject":
    sid = int(ARG); t = login("0109000%04d" % sid)
    for s in call("GET", "/cart/shop/%d/stops" % sid, None, t)[1]:
        if s["status"] in ("new", "accepted", "ready"): shows("reject", call("POST", "/cart/shop/%d/stops/%d/reject" % (sid, s["stop_id"]), {"reason": "الصنف خلص"}, t)); break
elif CMD == "courier-take":
    av = call("GET", "/cart/courier/available", None, courier)[1]
    if not av: sys.exit("no available order (the customer must check out first)")
    o = av[0]; shows("accept", call("POST", "/cart/courier/%d/accept" % o["id"], {}, courier))
    fee = float(ARG) if ARG else (o.get("reference_fee") or 25); shows("fare %s" % fee, call("POST", "/cart/courier/%d/fare" % o["id"], {"fee": fee}, courier))
else:
    mine = call("GET", "/cart/courier/mine", None, courier)[1]
    if not mine: sys.exit("courier has no active order")
    o = mine[0]; oid = o["id"]
    if CMD == "courier-pick":
        for s in o["stops"]:
            if s["stop_status"] in ("new", "accepted", "ready"): shows("pick %d" % s["id"], call("POST", "/cart/courier/%d/stops/%d/picked" % (oid, s["id"]), {}, courier))
    elif CMD == "courier-deliver":
        code = [x for x in call("GET", "/cart/orders", None, cust)[1] if x["id"] == oid][0]["delivery_code"]
        shows("heading", call("POST", "/cart/courier/%d/advance" % oid, {"to": "heading_customer"}, courier))
        shows("arrived", call("POST", "/cart/courier/%d/advance" % oid, {"to": "arrived"}, courier))
        shows("handover", call("POST", "/cart/courier/%d/handover" % oid, {"code": code}, courier))
    else: sys.exit("unknown command")
