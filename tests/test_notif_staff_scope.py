import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""إشعارات المندوبين والشحن للأدمن فقط (الستاف مالوش صلاحية يفتح الأقسام دي)، وإشعارات الصيدليات تفضل توصل للستاف كمان."""
import os, tempfile, time, sqlite3
DB = tempfile.mktemp(suffix='.db'); UP = tempfile.mkdtemp(prefix='laqino-notifscope-')
os.environ['LAQINO_DB'] = DB; os.environ['LAQINO_UPLOADS'] = UP
import server
server.init('01000000000', 'AdminPass123')
fails = []
def ok(label, cond, extra=''):
    print(('PASS ' if cond else 'FAIL ') + label + ('' if cond else ' :: ' + str(extra)))
    if not cond: fails.append(label)
c = server.db(); now = int(time.time())
try:
    rid = (c.execute("SELECT id FROM regions WHERE is_active=1 ORDER BY id LIMIT 1").fetchone()
           or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone())['id']
    admin_id = c.execute("SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1").fetchone()['id']
    salt = '77' * 16
    def user(phone, role):
        return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                         (phone, role, server.hp('password1', salt), salt, role, rid, now)).lastrowid
    staff_id = user('01077760001', 'staff')
    cour_id = user('01077760002', 'courier')
    prov_id = user('01077760003', 'medical_provider')
    c.execute("INSERT INTO couriers(user_id,region_id,status,created_at) VALUES(?,?,'pending',?)", (cour_id, rid, now))
    c.execute("INSERT INTO topup_requests(courier_id,amount,transfer_ref,status,created_at) VALUES(?,?,?,'pending',?)", (cour_id, 50, 'REF-SCOPE-1', now))
    c.execute("INSERT INTO providers(user_id,name_ar,region_id,address,status,created_at) VALUES(?,?,?,?,'pending',?)", (prov_id, 'صيدلية اختبار', rid, 'عنوان', now))
    c.commit()
    def cnt(uid, kinds):
        q = "SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind IN (%s)" % ",".join("?" * len(kinds))
        return c.execute(q, (uid, *kinds)).fetchone()[0]
    ok("الأدمن بيوصله إشعار انضمام مندوب", cnt(admin_id, ['admin.couriers']) >= 1, cnt(admin_id, ['admin.couriers']))
    ok("الأدمن بيوصله إشعار شحن رصيد", cnt(admin_id, ['admin.topup']) >= 1, cnt(admin_id, ['admin.topup']))
    ok("الستاف ما بيوصلهوش إشعار مندوب", cnt(staff_id, ['admin.couriers']) == 0, cnt(staff_id, ['admin.couriers']))
    ok("الستاف ما بيوصلهوش إشعار شحن", cnt(staff_id, ['admin.topup']) == 0, cnt(staff_id, ['admin.topup']))
    ok("الستاف بيوصله إشعار صيدلية (لسه زي الأول)", cnt(staff_id, ['admin.providers']) >= 1, cnt(staff_id, ['admin.providers']))
finally:
    c.close()
print('FAILS:', fails if fails else 'لا شيء')
raise SystemExit(1 if fails else 0)
