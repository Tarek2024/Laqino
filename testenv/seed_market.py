#!/usr/bin/env python3
"""Seed the souq (market) of a FRESH TEST instance with fake listings. Run after seed_test_instance.py.
Usage: python3 testenv/seed_market.py BASE_URL IMAGES_DIR     (needs LAQINO_DB of the test DB and LAQINO_ADMIN_PASSWORD)
Categories come from the repo's own market_seed.py (test DB only). Never use against production."""
import sys, os, json, base64, sqlite3, urllib.request, urllib.error
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, ROOT)
import market_seed
BASE = sys.argv[1].rstrip("/"); IMG = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "testenv", "seed_images")
DB = os.environ["LAQINO_DB"]
db = sqlite3.connect(DB); market_seed.seed_all(db, True); db.execute("UPDATE categories SET is_active=1"); db.commit()
CAT = {r[0]: r[1] for r in db.execute("SELECT slug,id FROM categories")}; db.close()
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def must(r, w):
    if r[0] >= 300: sys.exit("seed_market failed at %s: %s %s" % (w, r[0], r[1]))
    return r[1]
at = must(call("POST", "/login", {"phone": "01000000000", "password": os.environ.get("LAQINO_ADMIN_PASSWORD", "AdminPass123")}), "admin")["token"]
call("POST", "/register", {"phone": "01090003001", "name": "بائع تجريبي", "password": "test1234"})
t = must(call("POST", "/login", {"phone": "01090003001", "password": "test1234"}), "seller")["token"]
zone = must(call("GET", "/regions?parent_id=3"), "regions")[0]["id"]
ADS = [("هوندا سيتي 2016", "souq-cars", 615000, "ad-honda-city.jpg", {"brand": "هوندا سيتي", "year": 2016}),
       ("عباية بيتي", "souq-clothing", 1500, "ad-abaya-home.jpg", {"gender": "حريمي"}),
       ("فستان سهرة", "souq-clothing", 350, "ad-evening-dress.jpg", {"gender": "حريمي"}),
       ("عباية سوداء مطرزة", "souq-clothing", 800, "ad-abaya-black.jpg", {"gender": "حريمي"}),
       ("آيفون 13 - 128GB", "souq-electronics", 18500, "ad-iphone.jpg", {"item_type": "موبايل", "brand": "آبل"}),
       ("كنبة 3 مقاعد", "souq-furniture", 4200, "ad-sofa.jpg", {"item_type": "أثاث"}),
       ("شقة 90م - إيجار", "souq-realestate", 8500, "ad-apartment.jpg", {"offer": "إيجار", "property_type": "شقة", "area": 90}),
       ("غسالة أوتوماتيك", "souq-electronics", 6800, "ad-washer.jpg", {"item_type": "أخرى"})]
for title, slug, price, img, fields in ADS:
    ids = []
    p = os.path.join(IMG, img)
    if os.path.exists(p):
        with open(p, "rb") as f: ids = [must(call("POST", "/listings/images", {"data": base64.b64encode(f.read()).decode()}, t), "img " + img)["id"]]
    lid = must(call("POST", "/listings", {"title": title, "description": "إعلان تجريبي", "category_id": CAT[slug], "region_id": zone, "fields": {"price": price, **fields}, "image_file_ids": ids}, t), "listing " + title)["id"]
    must(call("POST", "/admin/listings/%d/review" % lid, {"status": "approved"}, at), "approve " + title)
print("market seeded:", len(ADS), "listings")
