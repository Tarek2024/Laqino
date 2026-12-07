import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""أرشفة الروشتة من الأدمن + إخفاؤها عند صيدلية (قرار المالك 7 ديسمبر 2026، وتعديل 12:19: «اقفلها لو في توزيع»).

الأرشفة حقيقية: الصفوف والصور بتفضل مكانها، والروشتة بتخرج من قوايم العرض (أدمن/صيدلية/عميل/جرس اللوحة)
وبترجع بالـunarchive. ولو الروشتة لسه في التوزيع، الأرشفة كمان بتقفلها (status='closed') وتفكك أي حجز نشط
(status='released'); ولو مقفولة أصلًا بتتأرشف بس من غير أي تغيير في الحالة.
الإخفاء من الصيدلية مش أرشفة: بيخفيها عند الصيدلية دي بس، والأدمن والعميل ما بيتأثروش.
خادم HTTP حقيقي وقاعدة SQLite مؤقتة؛ كل الطلبات على المسارات الفعلية بالتوكنات.
"""
import base64, json, os, struct, tempfile, threading, time, urllib.request, urllib.error, zlib
from http.server import ThreadingHTTPServer

os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(prefix="laqino-rx-arch-", suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rx-arch-up-")

import server

server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]
PORT = 8993
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(.4)


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def check(cond, name):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        raise SystemExit(1)


def png(seed=0):
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 4, 1, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"\x00" + bytes([seed % 256, 90, 150]) * 4)) + ch(b"IEND", b"")


c = server.db()
now = int(time.time())
region = int(c.execute("SELECT id FROM regions WHERE is_active=1 ORDER BY id LIMIT 1").fetchone()["id"])


def setting(k, v):
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))


for k, v in (("rx_distribution_mode", "auto"), ("rx_claim_mode", "1"), ("rx_claim_timeout_minutes", "10"), ("rx_total_timeout_minutes", "60")):
    setting(k, v)
c.commit()  # بلا commit، الاتصال ده بيمسك قفل كتابة والخادم بيرجع «database is locked»


def add_user(phone, role, name):
    uid = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                    (phone, name, server.hp("password1", "efefefefefefefef"), "efefefefefefefef", role, region, now)).lastrowid
    c.commit()
    return uid


def login(phone, pw="password1"):
    return call("POST", "/login", {"phone": phone, "password": pw})[1]["token"]


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cust = add_user("01092000001", "customer", "عميل الأرشفة")
ct = login("01092000001")
ph_ids = []
for i, ph in enumerate(("01092000011", "01092000012"), start=1):
    pid = add_user(ph, "medical_provider", "صيدلية %d" % i)
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled,is_open) VALUES(?,?,'pharmacy',?,?,'approved',?,1,1)",
              (pid, "صيدلية %d" % i, region, "شارع", now))
    ph_ids.append(pid)
c.commit()
p1t, p2t = login("01092000011"), login("01092000012")
SEED = [0]


def new_rx(note):
    SEED[0] += 1
    fid = call("POST", "/files", {"data": base64.b64encode(png(SEED[0])).decode()}, ct)[1]["id"]
    st, r = call("POST", "/medical/prescriptions", {"file_ids": [fid], "note": note, "region_id": region}, ct)
    assert st == 201, (st, r)
    return int(r["id"]), fid


def ids(path, tok):
    st, r = call("GET", path, None, tok)
    assert st == 200, (path, st, r)
    return [int(x["id"]) for x in r]


def feed():
    st, r = call("GET", "/admin/notifications", None, at)
    assert st == 200, (st, r)
    return r


def in_lists(rid):
    """ظاهرة ولا لأ في كل شاشة. قايمة الأدمن بتتفلتر بالحالة، فبندور في الحالات التلاتة."""
    return {"admin": any(rid in ids("/admin/prescriptions?status=%s" % s, at) for s in ("pending", "forwarded", "closed")),
            "customer": rid in ids("/medical/prescriptions", ct),
            "p1": rid in ids("/provider/prescriptions", p1t),
            "p2": rid in ids("/provider/prescriptions", p2t),
            "feed": rid in [int(x["id"]) for x in feed()["items"] if x["kind"] == "rx"]}


RX, RX_FILE = new_rx("روشتة الأرشفة والإخفاء")
RX_OLD = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'قديمة','pending',?,'rx')",
                   (cust, region, now - 3600)).lastrowid
c.commit()

# ---------- أ) الأساس: الروشتة ظاهرة في كل الشاشات قبل أي أرشفة ----------
base = in_lists(RX)
check(all(base.values()), "الروشتة ظاهرة قبل الأرشفة في الأدمن والعميل والصيدليتين والجرس %s" % base)
check(any(int(x["id"]) == RX_OLD for x in feed()["items"]), "الروشتة القديمة ظاهرة في الجرس")
needs_before = feed()["needs"]
check(needs_before >= 1, "عدّاد needs بيعدّ الروشتة القديمة (%d)" % needs_before)

# ---------- ب) تحقق المدخلات ----------
check(call("POST", "/admin/prescriptions/%d/archive" % RX, {"reason": "ab"}, at)[0] == 400, "سبب أقل من 3 حروف = 400")
check(call("POST", "/admin/prescriptions/%d/archive" % RX, {}, at)[0] == 400, "بدون سبب = 400")
check(call("POST", "/admin/prescriptions/999999/archive", {"reason": "سبب مقبول"}, at)[0] == 404, "روشتة غير موجودة = 404")
check(call("POST", "/admin/prescriptions/%d/archive" % RX, {"reason": "سبب مقبول"}, ct)[0] == 403, "العميل ما يقدرش يأرشف = 403")

# ---------- ج) الإخفاء من صيدلية: عندها بس، ومش أرشفة ----------
check(call("POST", "/provider/prescriptions/%d/hide" % RX, {}, p1t)[0] == 200, "الصيدلية 1 خبّت الروشتة")
check(c.execute("SELECT COUNT(*) FROM rx_hidden WHERE provider_id=? AND prescription_id=?", (ph_ids[0], RX)).fetchone()[0] == 1, "صف rx_hidden متسجل")
hid = in_lists(RX)
check(not hid["p1"] and hid["p2"], "مخفية عند الصيدلية 1 وظاهرة عند الصيدلية 2 %s" % hid)
check(hid["admin"] and hid["customer"] and hid["feed"], "الأدمن والعميل والجرس ما اتأثروش بالإخفاء %s" % hid)
check(call("POST", "/provider/prescriptions/%d/hide" % RX, {}, p1t)[0] == 200, "إخفاء تاني للصيدلية نفسها idempotent")
check(call("POST", "/provider/prescriptions/%d/hide" % RX, {}, p2t)[0] == 200, "الصيدلية 2 خبّتها كمان")
both = in_lists(RX)
check(not both["p1"] and not both["p2"] and both["admin"] and both["customer"], "الاتنين خبّوها والأدمن والعميل لسه شايفينها")
check(call("POST", "/provider/prescriptions/%d/unhide" % RX, {}, p1t)[0] == 200, "الصيدلية 1 رجّعتها")
un = in_lists(RX)
check(un["p1"] and not un["p2"], "رجعت عند 1 ولسه مخفية عند 2")
check(c.execute("SELECT COUNT(*) FROM rx_hidden WHERE provider_id=?", (ph_ids[0],)).fetchone()[0] == 0, "صف الإخفاء اتشال للصيدلية 1")
RX_FREE = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'مش موجهة','pending',?,'rx')",
                    (cust, region, now)).lastrowid
c.commit()
check(call("POST", "/provider/prescriptions/%d/hide" % RX_FREE, {}, p1t)[0] == 404, "إخفاء روشتة مش متاحة للصيدلية = 404")
check(call("POST", "/provider/prescriptions/%d/hide" % RX, {}, ct)[0] == 403, "العميل ما يقدرش يستخدم إخفاء الصيدلية = 403")

# ---------- د) أرشفة روشتة لسه في التوزيع: تتقفل ويتفك الحجز ----------
RX2, RX2_FILE = new_rx("روشتة هتتقفل بالأرشفة")
st, r = call("POST", "/provider/prescriptions/%d/accept" % RX2, {}, p1t)
check(st == 200, "الصيدلية 1 استلمت حجز على الروشتة (%s)" % st)
check(c.execute("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", (RX2,)).fetchone()[0] == 1, "حجز نشط موجود قبل الأرشفة")
open_before = c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", (RX2,)).fetchone()[0]
check(c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", (RX2,)).fetchone()[0] >= 1, "فيه عروض متسجلة قبل الأرشفة (مفتوح: %d)" % open_before)
st, r = call("POST", "/admin/prescriptions/%d/archive" % RX2, {"reason": "قفل مع الأرشفة"}, at)
check(st == 200 and r.get("closed") is True, "أرشفة روشتة شغالة بترجع closed=true (%s)" % st)
check(r.get("released_claims") == 1, "الرد بيقول إن حجز واحد اتفك (%s)" % r.get("released_claims"))
check(r.get("expired_offers") == open_before, "الرد بيقول إن %d عرض مفتوح اتقفل" % open_before)
row = c.execute("SELECT status,archived_at,file_id FROM prescriptions WHERE id=?", (RX2,)).fetchone()
check(row["status"] == "closed" and row["archived_at"] and row["file_id"] == RX2_FILE, "الحالة بقت closed والصف والصورة محفوظين")
cl = c.execute("SELECT status,released_at FROM rx_claims WHERE prescription_id=? ORDER BY id DESC LIMIT 1", (RX2,)).fetchone()
check(cl["status"] == "released" and cl["released_at"], "الحجز النشط اتحوّل released واتسجل released_at")
check(c.execute("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", (RX2,)).fetchone()[0] == 0, "مفيش حجز نشط فاضل")
check(c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", (RX2,)).fetchone()[0] == 0, "مفيش عرض مفتوح فاضل")
check(c.execute("SELECT COUNT(*) FROM files WHERE id=?", (RX2_FILE,)).fetchone()[0] == 1, "ملف الصورة لسه موجود")
det = json.loads(c.execute("SELECT detail FROM audit_log WHERE action='prescription.archive' AND target=? ORDER BY id DESC LIMIT 1", (str(RX2),)).fetchone()["detail"])
check(det.get("reason") == "قفل مع الأرشفة" and det.get("closed", {}).get("from_status") == "forwarded" and det["closed"]["released_claims"] == 1,
      "audit فيه السبب وتفاصيل القفل %s" % det)
gone = in_lists(RX2)
check(not any(gone.values()), "المؤرشفة المقفولة اختفت من الأدمن والعميل والصيدليتين والجرس %s" % gone)
check(call("POST", "/admin/prescriptions/%d/archive" % RX2, {"reason": "تاني"}, at)[0] == 409, "أرشفة تانية = 409")

# الرجوع من الأرشفة بيرجّعها للعرض، بس مش بيعيد فتحها ولا بيرجّع الحجز
check(call("POST", "/admin/prescriptions/%d/unarchive" % RX2, {}, at)[0] == 200, "unarchive ناجح")
back = in_lists(RX2)
check(back["admin"] and back["customer"] and back["feed"], "رجعت للأدمن (بحالة closed) والعميل والجرس %s" % back)
check(not back["p1"] and not back["p2"], "مرجعتش لقايمة الصيدليات لأنها مقفولة %s" % back)
check(c.execute("SELECT status FROM prescriptions WHERE id=?", (RX2,)).fetchone()["status"] == "closed", "الحالة فضلت closed بعد الرجوع من الأرشفة")
check(c.execute("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=? AND status='active'", (RX2,)).fetchone()[0] == 0, "الحجز مرجعش بعد الرجوع من الأرشفة")
check(c.execute("SELECT COUNT(*) FROM audit_log WHERE action='prescription.unarchive' AND target=?", (str(RX2),)).fetchone()[0] == 1, "audit prescription.unarchive متسجل")
check(call("POST", "/admin/prescriptions/%d/unarchive" % RX2, {}, at)[0] == 409, "unarchive لروشتة مش مؤرشفة = 409")
check(call("POST", "/admin/prescriptions/%d/unarchive" % RX2, {}, ct)[0] == 403, "العميل ما يقدرش يرجّع من الأرشفة = 403")

# ---------- د2) أرشفة روشتة معروضة على الصيدليات ومحدش قبلها: العروض المفتوحة تتقفل ----------
RX4, _ = new_rx("روشتة معروضة من غير قبول")
open4 = c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", (RX4,)).fetchone()[0]
check(open4 >= 1, "روشتة جديدة عندها %d عرض مفتوح" % open4)
st, r = call("POST", "/admin/prescriptions/%d/archive" % RX4, {"reason": "قفل عروض مفتوحة"}, at)
check(st == 200 and r.get("expired_offers") == open4, "الأرشفة قفلت %d عرض مفتوح (%s)" % (open4, r.get("expired_offers")))
check(c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", (RX4,)).fetchone()[0] == 0, "مفيش عرض مفتوح بعد الأرشفة")
check(c.execute("SELECT status FROM prescriptions WHERE id=?", (RX4,)).fetchone()["status"] == "closed", "الروشتة المعروضة اتقفلت بالأرشفة")

# ---------- هـ) أرشفة روشتة مقفولة أصلًا: أرشفة بس من غير أي تغيير في الحالة ----------
RX3 = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'مقفولة','closed',?,'rx')",
                (cust, region, now)).lastrowid
c.commit()
st, r = call("POST", "/admin/prescriptions/%d/archive" % RX3, {"reason": "أرشيف تاريخي"}, at)
check(st == 200 and r.get("closed") is False, "أرشفة روشتة مقفولة: closed=false (%s)" % st)
check(c.execute("SELECT status,archived_at FROM prescriptions WHERE id=?", (RX3,)).fetchone()["status"] == "closed", "حالتها فضلت closed زي ما هي")
check(c.execute("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=?", (RX3,)).fetchone()[0] == 0, "مفيش أي حجز اتلمس")
check(c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", (RX3,)).fetchone()[0] == 0, "مفيش أي عرض اتلمس")
det3 = json.loads(c.execute("SELECT detail FROM audit_log WHERE action='prescription.archive' AND target=? ORDER BY id DESC LIMIT 1", (str(RX3),)).fetchone()["detail"])
check("closed" not in det3, "audit مفيش فيه تفاصيل قفل %s" % det3)
check(c.execute("SELECT COUNT(*) FROM audit_log WHERE action='prescription.archive' AND target=?", (str(RX3),)).fetchone()[0] == 1, "الأرشفة نفسها متسجلة")

# ---------- و) الأرشفة بتشيل الروشتة القديمة من عدّاد needs ----------
call("POST", "/admin/prescriptions/%d/archive" % RX_OLD, {"reason": "تنضيف"}, at)
needs_after = feed()["needs"]
check(needs_after == needs_before - 1, "عدّاد needs نقص واحد بعد الأرشفة (%d → %d)" % (needs_before, needs_after))

# ---------- ز) الإخفاء مش بيلمس حالة الروشتة، والأرشفة مش بتمسح الردود ----------
check(c.execute("SELECT status FROM prescriptions WHERE id=?", (RX,)).fetchone()["status"] != "closed", "الروشتة اللي اتخبّت فضلت زي ما هي (الإخفاء مش قفل)")
check(c.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", (RX,)).fetchone()[0] >= 1, "عروض الروشتة التاريخية لسه في الداتابيز")

print("ALL PASS test_phase98_rx_archive_and_hide")
c.close()
