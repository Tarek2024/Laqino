#!/usr/bin/env python3
"""Seed the pharmacy flow of a FRESH TEST instance with fake data. Run after seed_test_instance.py.
Usage: python3 testenv/seed_pharmacy.py BASE_URL IMAGES_DIR     (needs LAQINO_ADMIN_PASSWORD)
Creates: 2 approved pharmacies, 1 customer prescription (fake image), admin forward,
one priced offer per pharmacy, admin-approved so the customer can see them. All fake. Never production."""
import sys, os, json, base64, urllib.request, urllib.error
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = sys.argv[1].rstrip("/"); IMG = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "testenv", "seed_images")
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def must(r, w):
    if r[0] >= 300: sys.exit("seed_pharmacy failed at %s: %s %s" % (w, r[0], r[1]))
    return r[1]
at = must(call("POST", "/login", {"phone": "01000000000", "password": os.environ.get("LAQINO_ADMIN_PASSWORD", "AdminPass123")}), "admin")["token"]
zone = must(call("GET", "/regions?parent_id=3"), "regions")[0]["id"]
# 2 pharmacies
pharms = []
for ph, nm, price, note in (("01090004001", "صيدلية الشفاء", 240, "كل الأصناف متوفرة"),
                            ("01090004002", "صيدلية النور", 265, "التوصيل خلال ساعة")):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "test1234"})
    t = must(call("POST", "/login", {"phone": ph, "password": "test1234"}), "login " + ph)["token"]
    uid = must(call("GET", "/me", None, t), "me " + ph)["id"]
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": zone, "address": "شارع النصر"}, t)
    must(call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at), "approve provider " + nm)
    pharms.append((uid, t, price, note))
# customer prescription (customer 01090001001 was created by seed_test_instance.py)
ct = must(call("POST", "/login", {"phone": "01090001001", "password": "test1234"}), "customer login")["token"]
img = os.path.join(IMG, "ad-honda-city.jpg")
with open(img, "rb") as f: fid = must(call("POST", "/files", {"data": base64.b64encode(f.read()).decode()}, ct), "rx upload")["id"]
rx = must(call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": zone, "note": "روشتة تجريبية", "kind": "rx"}, ct), "rx create")["id"]
for uid, t, price, note in pharms:
    must(call("POST", "/admin/prescriptions/%d/forward" % rx, {"provider_id": uid}, at), "forward rx")
    must(call("POST", "/provider/prescriptions/%d/respond" % rx, {"status": "available", "price": price, "note": note}, t), "respond rx")
    r = call("POST", "/admin/rx/responses/%d/%d/review" % (rx, uid), {"decision": "approve"}, at)
    if r[0] not in (200, 409): sys.exit("seed_pharmacy failed at review: %s %s" % (r[0], r[1]))
got = must(call("GET", "/medical/prescriptions", None, ct), "verify")
n = len(got[0]["responses"]) if got else 0
if not got or n < 2: sys.exit("seed_pharmacy verify failed: %s" % json.dumps(got, ensure_ascii=False)[:400])
print("pharmacy seeded: rx #%d with %d approved offers" % (rx, n))
