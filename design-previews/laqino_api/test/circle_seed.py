"""Seed helper for circle_test.dart. Local TEST db only (never a real server).
usage: circle_seed.py setup <db> <base>  -> prints JSON {codes:[...]}
       circle_seed.py activate <db> <nickname>  -> approves ID for the member, activates its area, makes it lead
"""
import json, sqlite3, sys, urllib.request


def call(base, m, p, d=None, t=None):
    r = urllib.request.Request(base + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    x = urllib.request.urlopen(r)
    return json.loads(x.read() or b"{}")


if sys.argv[1] == "setup":
    db, base = sys.argv[2], sys.argv[3]
    c = sqlite3.connect(db)
    c.execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); c.commit()
    at = call(base, "POST", "/login", {"phone": "01000000001", "password": "AdminPass123"})["token"]
    aid = call(base, "POST", "/admin/community/areas", {"name": "قرية اختبار", "pack": "village"}, at)["id"]
    call(base, "POST", f"/admin/community/areas/{aid}/status", {"status": "collecting"}, at)
    for t in call(base, "GET", "/admin/community/templates", None, at):
        call(base, "POST", f"/admin/community/templates/{t['id']}/areas", {"area_id": aid, "active": True}, at)
    codes = call(base, "POST", "/admin/community/invites/generate", {"area_id": aid, "count": 6}, at)["codes"]
    print(json.dumps({"codes": codes}))
elif sys.argv[1] == "activate":
    c = sqlite3.connect(sys.argv[2])
    m = c.execute("SELECT id, area_id FROM community_members WHERE nickname=?", (sys.argv[3],)).fetchone()
    c.execute("UPDATE community_members SET id_status='approved', stage='id' WHERE id=?", (m[0],))
    c.execute("UPDATE community_areas SET status='active', lead_member_id=? WHERE id=?", (m[0], m[1]))
    c.commit()
