import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# نداء أهلية واحد لكل جولة، لكن الدلالة محفوظة: الإشعار الداخلي «طلب متاح» بيروح لكل المؤهلين
# (حتى اللي من غير جهاز)، والإيقاظ + رقم swept في التدقيق بيروحوا للمؤهلين اللي عندهم جهاز بس.
import os, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
import server
server.init("01000000000", "AdminPass123")
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
db = sqlite3.connect(server.DB); now = int(time.time())
cols = lambda t: {r[1] for r in db.execute("PRAGMA table_info(%s)" % t)}
cc, oc = cols("couriers"), cols("delivery_orders")
reg = db.execute("SELECT id FROM regions LIMIT 1").fetchone()[0]
cust = db.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES('01099990002','عميل','x','y','customer',?)", (now,)).lastrowid
def courier(phone, device):
    uid = db.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES(?,?, 'x','y','courier',?)", (phone, 'مندوب', now)).lastrowid
    row = {"user_id": uid, "status": "approved", "region_id": reg, "created_at": now, "is_available": 1}
    if "vehicle_type" in cc: row["vehicle_type"] = "motorcycle"
    db.execute("INSERT INTO couriers(%s) VALUES(%s)" % (",".join(row), ",".join("?" * len(row))), tuple(row.values()))
    db.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (uid, "topup", 100, "test", uid, now))
    if device: db.execute("INSERT INTO push_subs(endpoint,user_id,created_at) VALUES('http://127.0.0.1:9/d',?,?)", (uid, now))
    return uid
with_dev = courier("01099990003", True)
no_dev = courier("01099990004", False)
orow = {"customer_id": cust, "region_id": reg, "pickup_text": "a", "dropoff_text": "b", "fee": 20, "status": "searching",
        "commission": 10, "created_at": now, "updated_at": now}
if "search_started_at" in oc: orow["search_started_at"] = now
if "vehicle_type" in oc: orow["vehicle_type"] = "motorcycle"
oid = db.execute("INSERT INTO delivery_orders(%s) VALUES(%s)" % (",".join(orow), ",".join("?" * len(orow))), tuple(orow.values())).lastrowid
db.commit()

wakes, notifs, audits = [], [], []
server._push_to_users = lambda c, uids, ttl, native=True, kind="order", oid=None, oid_kind=None: wakes.append(tuple(uids)) or len(uids)
server.notif.order_available = lambda c, o, uids: notifs.append(tuple(uids))
server.audit = lambda c, u, act, ref, data=None: audits.append((act, data))
server.PUSH_MIN_GAP = 0.01
server.PUSH_MAX_ROUNDS = 1
_cfg = server.cfg
server.cfg = lambda c, k, d=None: 0.01 if k == "push_repeat_secs" else (_cfg(c, k, d))

server.push_new_order(oid)
for _ in range(100):
    if any(a[0] == "push.stop" for a in audits): break
    time.sleep(0.05)

ok("first wake-up goes to the courier WITH a device only", wakes and wakes[0] == (with_dev,))
ok("in-app «order available» notification still reaches every eligible courier (device or not)",
   notifs and set(notifs[0]) == {with_dev, no_dev})
stop = [d for a, d in audits if a == "push.stop"]
ok("swept counts only couriers who actually got a push (device holders)", stop and stop[0]["swept"] == 1)
ok("round wake-ups never include a courier without a device", all(with_dev in w and no_dev not in w for w in wakes))
db.close()
print("ALL PASSED")
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
