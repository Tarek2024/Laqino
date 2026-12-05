import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""«إشعار عرض»: بث إداري — أدمن فقط، تحقق الإدخال، منع التكرار بـclient_token، حد 10 دقايق،
صندوق إشعارات لكل مستخدم، تمرير title/body/image/url لـFCM، حذف توكن ميت، وصورة عامة للصف وحده.
الشبكة مقطوعة: fcm._deliver وpush_send متبدّلين، والتنفيذ متزامن (push_broadcast.SYNC)."""
import json, os, tempfile, threading, time, urllib.error, urllib.request
DB = tempfile.mktemp(suffix='.db'); UP = tempfile.mkdtemp(prefix='pb-')
os.environ['LAQINO_DB'] = DB; os.environ['LAQINO_UPLOADS'] = UP
import server, push_broadcast, fcm
from http.server import ThreadingHTTPServer
server.init('01000000000', 'AdminPass123')
srv = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
base = 'http://127.0.0.1:%d' % srv.server_address[1]


def call(m, p, data=None, tok=None):
    hd = {'Content-Type': 'application/json'}
    if tok: hd['Authorization'] = 'Bearer ' + tok
    r = urllib.request.Request(base + p, json.dumps(data).encode() if data is not None else None, hd, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x:
            raw = x.read()
            try: return x.status, json.loads(raw), dict(x.headers)
            except ValueError: return x.status, raw, dict(x.headers)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try: return e.code, json.loads(raw), dict(e.headers)
        except ValueError: return e.code, raw, dict(e.headers)


def mkuser(phone, name, role):
    c = server.db(); salt = 'a' * 32
    uid = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES(?,?,?,?,?,?)",
                    (phone, name, server.hp('password1', salt), salt, role, int(time.time()))).lastrowid
    c.commit(); c.close(); return uid


def login(phone, pw):
    return call('POST', '/api/login', {'phone': phone, 'password': pw})[1]['token']


admin = login('01000000000', 'AdminPass123')
staff_uid = mkuser('01000000011', 'موظف', 'staff'); staff = login('01000000011', 'password1')
cust_uid = mkuser('01000000022', 'عميل', 'customer'); cust = login('01000000022', 'password1')

# توكنات: واحد سليم للعميل + واحد ميت (هيتحذف في اختبار fcm)
c = server.db()
c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES('tok-live-000000000001',?,'android',?,?)", (cust_uid, int(time.time()), int(time.time())))
c.execute("INSERT INTO push_subs(endpoint,user_id,created_at) VALUES('https://push.example/dead',?,?)", (cust_uid, int(time.time())))
c.commit(); c.close()

# ---- 1) غير الأدمن ممنوع على الثلاثة (والموظف كمان) ----
for who, tok in (('staff', staff), ('customer', cust)):
    assert call('GET', '/api/admin/push/broadcast/audience', tok=tok)[0] == 403, who
    assert call('GET', '/api/admin/push/broadcasts', tok=tok)[0] == 403, who
    assert call('POST', '/api/admin/push/broadcast', {'title': 'x y', 'body': 'a b', 'confirm': True, 'client_token': 'tok-aaaaaaaa'}, tok=tok)[0] == 403, who
assert call('GET', '/api/admin/push/broadcasts')[0] == 401  # بلا توكن

# ---- 2) صورة: ملف بتاع الأدمن وملف بتاع العميل ----
def mkfile(owner_id, name, mime, data):
    open(os.path.join(UP, name), 'wb').write(data)
    c = server.db(); fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                                     (owner_id, name, mime, len(data), int(time.time()))).lastrowid
    c.commit(); c.close(); return fid


PNG = b'\x89PNG\r\n\x1a\n' + b'0' * 200
admin_file = mkfile(1, 'bc_admin.png', 'image/png', PNG)
cust_file = mkfile(cust_uid, 'mine.png', 'image/png', PNG)

st, aud, _ = call('GET', '/api/admin/push/broadcast/audience', tok=admin)
assert st == 200 and aud['users'] == 3 and aud['devices'] >= 2, (st, aud)

# ---- 3) تحقق الإدخال ----
bad = [
    ({'title': 'عرض', 'body': 'نص', 'client_token': 'tok-bbbbbbbb'}, 'confirm'),
    ({'title': 'x', 'body': 'نص طويل', 'confirm': True, 'client_token': 'tok-cccccccc'}, 'short title'),
    ({'title': 'عرض جديد', 'body': 'نص', 'confirm': True, 'client_token': 'tok-dddddddd', 'destination_type': 'screen', 'destination_value': 'nope.screen'}, 'bad screen'),
    ({'title': 'عرض جديد', 'body': 'نص', 'confirm': True, 'client_token': 'tok-eeeeeeee', 'image_file_id': cust_file}, 'image not owned'),
]
for body, why in bad:
    st, r, _ = call('POST', '/api/admin/push/broadcast', body, tok=admin)
    assert st == 400, (why, st, r)

# ---- 4) FCM متبدّل: يسجّل العنوان/النص/الصورة/الرابط لكل دفعة ----
calls = []
push_broadcast.SYNC = True
push_broadcast._H['fcm_send_custom'] = lambda c, uids, ttl, title, body, image_url, url, bid: (calls.append((list(uids), title, body, image_url, url, bid)) or (2, 1))
push_broadcast._H['push_send'] = lambda ep, priv, pub, ttl: 410  # اشتراك ميت → يتمسح

st, r, _ = call('POST', '/api/admin/push/broadcast',
                {'title': 'عرض اليوم', 'body': 'خصم على المنتجات الطبية', 'confirm': True, 'client_token': 'tok-ffffffff',
                 'destination_type': 'screen', 'destination_value': 'medical.products', 'image_file_id': admin_file}, tok=admin)
assert st == 200 and r['status'] == 'partial' and r['sent'] == 2 and r['failed'] == 2, (st, r)
bid = r['id']
assert calls and calls[0][1] == 'عرض اليوم' and calls[0][3] == '/api/push/broadcast/%d/image' % bid and calls[0][4] == '/?screen=medical.products', calls

# صندوق الإشعارات: صف لكل مستخدم مستهدف، بالعنوان والنص والرابط
c = server.db()
rows = c.execute("SELECT user_id,kind,title,body,link FROM notifications WHERE ref_type='broadcast' AND ref_id=?", (bid,)).fetchall()
assert len(rows) == 3 and all(x['kind'] == 'broadcast' and x['title'] == 'عرض اليوم' and x['link'] == '/?screen=medical.products' for x in rows), [dict(x) for x in rows]
assert c.execute("SELECT COUNT(*) FROM push_subs WHERE endpoint='https://push.example/dead'").fetchone()[0] == 0  # اشتراك ميت اتمسح
c.close()

# ---- 5) نفس client_token مرتين = بث واحد ----
st2, r2, _ = call('POST', '/api/admin/push/broadcast',
                  {'title': 'عرض اليوم', 'body': 'خصم على المنتجات الطبية', 'confirm': True, 'client_token': 'tok-ffffffff',
                   'destination_type': 'screen', 'destination_value': 'medical.products', 'image_file_id': admin_file}, tok=admin)
assert st2 == 200 and r2.get('duplicate') is True and r2['id'] == bid, (st2, r2)
c = server.db(); assert c.execute("SELECT COUNT(*) FROM push_broadcasts").fetchone()[0] == 1; c.close()

# ---- 6) بث تاني خلال 10 دقايق = 429 ----
st3, r3, _ = call('POST', '/api/admin/push/broadcast',
                  {'title': 'عرض تاني', 'body': 'نص تاني', 'confirm': True, 'client_token': 'tok-gggggggg'}, tok=admin)
assert st3 == 429, (st3, r3)

# ---- 7) الصورة العامة بلا توكن، وللصف وحده ----
st4, raw, hd = call('GET', '/api/push/broadcast/%d/image' % bid)
assert st4 == 200 and raw == PNG and hd.get('Content-Type') == 'image/png' and 'public' in hd.get('Cache-Control', ''), (st4, hd)
assert call('GET', '/api/push/broadcast/9999/image')[0] == 404
# ملف مش بتاع بث مبيتقدّمش من المسار ده (المسار بيخدم صور صفوف push_broadcasts بس)
assert call('GET', '/api/push/broadcast/%d/image' % cust_file)[0] == 404

# ---- 8) السجل: عنصر واحد بالشكل المتفق عليه ----
st5, lst, _ = call('GET', '/api/admin/push/broadcasts', tok=admin)
assert st5 == 200 and len(lst['items']) == 1 and lst['next_before_id'] is None, (st5, lst)
it = lst['items'][0]
assert it['id'] == bid and it['status'] == 'partial' and it['recipients'] == 3 and it['image_url'] == '/api/push/broadcast/%d/image' % bid, it
assert it['created_by_name'] == 'مدير النظام', it
assert call('GET', '/api/admin/push/broadcasts/%d' % bid, tok=admin)[1]['id'] == bid

# ---- 9) fcm.build_broadcast + send_custom: payload الصح، والتوكن الميت يتمسح ----
c = server.db()
c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES('tok-dead-000000000009',?,'android',?,?)", (cust_uid, int(time.time()), int(time.time())))
c.commit(); c.close()
msg = fcm.build_broadcast('tok-live-000000000001', 'عنوان', 'نص', '/api/push/broadcast/1/image', '/?screen=medical.products', 1, 86400)['message']
assert msg['notification'] == {'title': 'عنوان', 'body': 'نص', 'image': '/api/push/broadcast/1/image'}, msg
assert msg['data'] == {'kind': 'broadcast', 'broadcast_id': '1', 'url': '/?screen=medical.products'}, msg
assert msg['android']['collapse_key'] == 'broadcast_1' and msg['android']['ttl'] == '86400s', msg['android']

orig_deliver, orig_sa = fcm._deliver, fcm.service_account
fcm.service_account = lambda: {'project_id': 'p'}
fcm._deliver = lambda sa, payload: (404, True) if payload['message']['token'].startswith('tok-dead') else (200, False)
c = server.db()
sent, failed = fcm.send_custom(c, [cust_uid], 86400, 't', 'b', None, None, 1)
assert (sent, failed) == (1, 1), (sent, failed)
assert c.execute("SELECT COUNT(*) FROM fcm_tokens WHERE token='tok-dead-000000000009'").fetchone()[0] == 0
c.close()
fcm._deliver, fcm.service_account = orig_deliver, orig_sa

print("ALL PUSH BROADCAST TESTS PASSED")
