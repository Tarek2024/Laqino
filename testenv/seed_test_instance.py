#!/usr/bin/env python3
"""Seed a FRESH test instance (never production) with fake data through the public HTTP API only.
Usage: python3 testenv/seed_test_instance.py http://127.0.0.1:8700 [IMAGES_DIR]
Requires the server started on an empty DB with LAQINO_WA_VERIFY=0 (see testenv/README.txt).
Creates: admin settings (commission, fees, cart flag ON in this instance only), 5 restaurants + 1 market shop with menus,
1 customer, 2 couriers (approved, online, topped up), shop owners. All fake. Idempotent only on an empty DB."""
import sys, json, base64, os, urllib.request, urllib.error
BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8700").rstrip("/"); IMG = sys.argv[2] if len(sys.argv) > 2 else None
ADMIN = ("01000000000", os.environ.get("LAQINO_ADMIN_PASSWORD", "AdminPass123"))
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def must(r, what):
    if r[0] >= 300: sys.exit("seed failed at %s: %s %s" % (what, r[0], r[1]))
    return r[1]
def user(ph, name):
    call("POST", "/register", {"phone": ph, "name": name, "password": "test1234"})
    return must(call("POST", "/login", {"phone": ph, "password": "test1234"}), "login " + ph)["token"]
def upload(path, t):
    with open(path, "rb") as f: return must(call("POST", "/files", {"data": base64.b64encode(f.read()).decode()}, t), "upload " + path)["id"]
at = must(call("POST", "/login", {"phone": ADMIN[0], "password": ADMIN[1]}), "admin login")["token"]
must(call("POST", "/admin/shops-settings", {"enabled": True}, at), "shops on")
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shop-delivery", {"enabled": True}, at)
call("POST", "/admin/cart", {"enabled": True}, at)
zones = must(call("GET", "/regions?parent_id=3"), "regions"); z1 = zones[0]["id"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
for z in zones[:3]: call("POST", "/admin/region-fees", {"region_id": z["id"], "fee": 25}, at)
types = must(call("GET", "/shop-types"), "types")["items"]; T = {t["slug"]: t["id"] for t in types}
tid = types[0]["id"]
SHOPS = [("بيتزا كينج", "pizza", [("مارجريتا", 105, "pizza.jpg"), ("سوبر سوبريم", 140, "pizza2.jpg"), ("فطير مشكل", 40, "pizza3.jpg")]),
         ("برجر هاوس", "burger", [("برجر كلاسيك", 95, "burger.jpg"), ("بطاطس", 30, "fries.jpg")]),
         ("كبابجي الرياض", "bbq", [("كباب مشكل", 180, "bbq.jpg"), ("سلطة", 25, "salad.jpg")]),
         ("شاورما زمان", "shawarma", [("ساندوتش شاورما", 55, "sandwich.jpg"), ("زنجر", 115, "crispy.jpg")])]
out = {"shops": []}
for i, (nm, _slug, items) in enumerate(SHOPS):
    ph = "0109000%04d" % (i + 1); t = user(ph, "مالك " + nm)
    sid = must(call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": z1}, t), "apply " + nm)
    sid = sid.get("id", sid) if isinstance(sid, dict) else sid
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, t)
    ids = []
    for (inm, pr, img) in items:
        d = {"name_ar": inm, "price": pr, "description": "صنف تجريبي"}
        if IMG and os.path.exists(os.path.join(IMG, img)): d["image_ids"] = [upload(os.path.join(IMG, img), t)]
        ids.append(must(call("POST", "/owner/shops/%d/items" % sid, d, t), "item " + inm)["id"])
    out["shops"].append({"id": sid, "name": nm, "owner_phone": ph, "items": ids})
PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
out["couriers"] = []
for j in (1, 2):
    ph = "0109000200%d" % j; t = user(ph, "مندوب تجريبي %d" % j)
    ids = {k: must(call("POST", "/files", {"data": PNG}, t), "doc")["id"] for k in ("id_front_file_id", "id_back_file_id")}
    r = must(call("POST", "/couriers/apply", {"region_id": 3, **ids}, t), "courier apply")
    uid = must(call("GET", "/me", None, t), "me")["id"]
    call("POST", "/admin/couriers/%d/review" % uid, {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "SEED%04d" % uid}, t)
    out["couriers"].append({"phone": ph, "password": "test1234"})
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
for c_ in out["couriers"]: call("POST", "/courier/online", {"online": True}, must(call("POST", "/login", {"phone": c_["phone"], "password": "test1234"}), "cl")["token"])
cust = user("01090001001", "عميل تجريبي")
out["customer"] = {"phone": "01090001001", "password": "test1234"}
print(json.dumps(out, ensure_ascii=False, indent=1))
