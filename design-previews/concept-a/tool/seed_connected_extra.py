#!/usr/bin/env python3
"""seed للملفات المتصلة اللي كانت مبنية على قاعدة dev جاهزة (حسابات 0119920000x،
صيدلية بـid 246، محل بـid 48). بيشتغل على سيرفر جديد: API_URL و DB (مسار قاعدة السيرفر).
  python3 tool/seed_connected_extra.py http://127.0.0.1:8099 /path/to/server.db"""
import json, sqlite3, sys, urllib.request, urllib.error

URL, DB = sys.argv[1].rstrip('/'), sys.argv[2]
ADMIN = ('01000000001', 'adminpass1')
PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='


def call(method, path, body=None, token=None):
    req = urllib.request.Request(URL + '/api' + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None)
    req.add_header('Content-Type', 'application/json')
    if token:
        req.add_header('Authorization', 'Bearer ' + token)
    try:
        with urllib.request.urlopen(req) as r:
            t = r.read().decode()
            return json.loads(t) if t.strip() else None
    except urllib.error.HTTPError as e:
        raise SystemExit(f'{method} {path} -> {e.code}: {e.read().decode()}')


def db(sql, *a):
    c = sqlite3.connect(DB, timeout=20)
    cur = c.execute(sql, a); c.commit(); rows = cur.fetchall(); c.close(); return rows


def user(phone, name, pw='password1'):
    db('delete from throttle')
    call('POST', '/register', {'phone': phone, 'name': name, 'password': pw})
    return call('POST', '/login', {'phone': phone, 'password': pw})['token']


adm = call('POST', '/login', {'phone': ADMIN[0], 'password': ADMIN[1]})['token']
ct = user('01199200001', 'عميل اختبار')
call('POST', '/me/region', {'region_id': 3}, ct)
# الصيدلية لازم تبقى user_id = 246 (التستات ثابتة عليه): نرفع أعلى id لـ245
top = db('select max(id) from users')[0][0]
if top < 245:
    db("insert into users(id,phone,name,pw_hash,salt,role,created_at) values(245,'01199299999','حشو','x','x','customer',0)")
pt = user('01199200011', 'صيدلية اختبار أ')
pid = db("select id from users where phone='01199200011'")[0][0]
assert pid == 246, f'pharmacy user id {pid} != 246'
call('POST', '/providers/apply', {'name_ar': 'صيدلية اختبار أ', 'region_id': 3, 'address': 'شارع الاختبار'}, pt)
call('POST', f'/admin/providers/{pid}/review', {'status': 'approved'}, adm)
print('SEED pharmacy', pid)
