import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""طلب طارق عبد المنعم (8 ديسمبر 2026) — دقة «محتاج تدخل» في لوحة الإدارة:
الحكم لازم ييجي من حالة البحث الحقيقية، مش من prescriptions.status + عدّاد ردود + العمر.
العيوب اللي الملف ده بيثبتها (كانت بتطلع حالات منتهية أو صيدلية ردت عليها على إنها «محتاجة تدخل»):
  1. روشتة صيدلية ردت عليها ولسه مفتوحة → ما تتحسبش «من غير رد صيدلية».
  2. روشتة البحث فيها خلص بلا رد (status بيرجع 'pending' من محرك الحجز) → ما تتحسبش «لسه ما اتوزعتش».
  3. روشتة فعلاً بتتبحث من غير رد → تتحسب، والسبب مكتوب صح.
  4. رد بانتظار اعتماد الإدارة → سبب واضح (مش «لسه ما اتوزعتش»).
  5. سطر كل صيدلية فيه مكانها (المنطقة) وشكل ردها (كامل/جزئي) وعدد الأصناف.
"""
import os, tempfile, threading, json, time, urllib.request, urllib.error
os.environ['LAQINO_DB'] = tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS'] = tempfile.mkdtemp(prefix='ops-'); os.environ['LAQINO_WA_VERIFY'] = '0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000', 'AdminPass123')
srv = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
base = 'http://127.0.0.1:%d/api' % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(base + p, json.dumps(d).encode() if d is not None else None,
                              {'Content-Type': 'application/json', **({'Authorization': 'Bearer ' + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except Exception: return e.code, None

fails = []
def ok(name, cond, extra=''):
    print(('PASS ' if cond else 'FAIL ') + name + ((' :: ' + str(extra)[:300]) if (not cond and extra != '') else ''))
    if not cond: fails.append(name)

def user(ph, role=None):
    call('POST', '/register', {'phone': ph, 'name': 'u' + ph[-3:], 'password': 'password1'})
    t = call('POST', '/login', {'phone': ph, 'password': 'password1'})[1]['token']
    uid = call('GET', '/me', None, t)[1]['id']
    if role: c.execute("UPDATE users SET role=? WHERE id=?", (role, uid)); c.commit()
    return t, uid

at = call('POST', '/login', {'phone': '01000000000', 'password': 'AdminPass123'})[1]['token']
c = server.db(); now = int(time.time())
rid = c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز الاختبار','ops-r','markaz',1,1)").lastrowid; c.commit()
cust, cid = user('01033330001')
_, pid1 = user('01033330002'); _, pid2 = user('01033330003')
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?,?)", (rid, cid, pid1, pid2))
c.execute("UPDATE users SET role='medical_provider' WHERE id IN (?,?)", (pid1, pid2))
for uid, nm in ((pid1, 'صيدلية النور'), (pid2, 'صيدلية الشفاء')):
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,'ش','approved',?,1)", (uid, nm, rid, now))
# وضع البحث التلقائي بالحجز مفعّل، ومهلة البحث 30 دقيقة
for k, v in (('rx_distribution_mode', 'auto'), ('rx_claim_mode', '1'), ('rx_total_timeout_minutes', '30')):
    c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))
c.commit()

def feed(t=at):
    return call('GET', '/admin/notifications?limit=100', None, t)[1]

def rx_row(feed_json, rid_):
    return next((i for i in feed_json['items'] if i['kind'] == 'rx' and i['id'] == rid_), None)

def new_rx(created_ago=1800, status='forwarded', note='روشتة اختبار'):
    r = c.execute("INSERT INTO prescriptions(customer_id,region_id,status,kind,note,created_at) VALUES(?,?,?,?,?,?)",
                  (cid, rid, status, 'rx', note, now - created_ago)).lastrowid; c.commit(); return r

# ---------- 1) صيدلية ردت، الروشتة لسه مفتوحة: مش «محتاجة تدخل» ----------
r1 = new_rx(status='pending')  # محرك الحجز بيرجّع status='pending' لما مفيش رد معتمد، وبيفضل كده بعد اعتماد الرد
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (r1, pid1, now - 1700))
c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,review,updated_at) VALUES(?,?,'available',120,'approved',?)", (r1, pid1, now - 900))
c.execute("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", (r1, pid1))
for i, (nm, q, pr) in enumerate((('بنادول', 2, 60), ('أوجمنتين', 1, 60))):
    c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,?,?,1)", (r1, pid1, i, nm, q, pr))
c.commit()
f = feed(); it = rx_row(f, r1)
ok('1. روشتة صيدلية ردت عليها → مش «محتاجة تدخل»', it is not None and not it.get('needs'), it and it.get('needs'))
ok('1b. سطر الصيدلية فيه مكانها (المنطقة)', it and (it['pharmacies'][0].get('region') == 'مركز الاختبار'), it and it['pharmacies'])
ok('1c. سطر الصيدلية فيه شكل الرد (كامل) وعدد الأصناف',
   bool((it['pharmacies'][0] or {}).get('reply')) and it['pharmacies'][0]['reply'].get('shape') == 'full' and it['pharmacies'][0]['reply'].get('total') == 2,
   it and it['pharmacies'])

# ---------- 2) رد جزئي: الشكل «جزئي» وواضح كام صنف ----------
r2 = new_rx()
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (r2, pid2, now - 1700))
c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,review,updated_at) VALUES(?,?,'needs_confirmation',80,'approved',?)", (r2, pid2, now - 800))
c.execute("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", (r2, pid2))
for i, (nm, st) in enumerate((('بنادول', 'available'), ('أوجمنتين', 'unavailable'), ('فيتامين', 'available'))):
    c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,1,20,?)", (r2, pid2, i, nm, 1 if st == 'available' else 0))
    c.execute("INSERT INTO rx_quote_item_status(prescription_id,provider_id,line_no,item_status) VALUES(?,?,?,?)", (r2, pid2, i, st))
c.commit()
it = rx_row(feed(), r2)
rep = ((it['pharmacies'][0] or {}).get('reply') if it and it['pharmacies'] else None)
ok('2. الرد الجزئي متسجّل بشكل «جزئي» وكام صنف متاح من الإجمالي',
   bool(rep) and rep.get('shape') == 'partial' and rep.get('available') == 2 and rep.get('total') == 3, rep)

# ---------- 3) البحث خلص بلا رد (status رجع pending): مش «محتاجة تدخل» ----------
r3 = new_rx(created_ago=3600, status='pending')
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (r3, pid1, now - 3500))
c.execute("INSERT INTO rx_claims(prescription_id,provider_id,claimed_at,expires_at,status) VALUES(?,?,?,?,'expired')", (r3, pid1, now - 3400, now - 2800))
c.commit()
it = rx_row(feed(), r3)
ok('3. روشتة البحث فيها خلص بلا رد → مش «لسه ما اتوزعتش» ولا «محتاجة تدخل»',
   it is not None and not it.get('needs'), it and (it.get('needs'), it.get('search_state')))

# ---------- 3b) روشتة واقفة من غير أي بحث: صفر إرسال وصفر عروض وصفر محاولات ----------
r3b = new_rx(created_ago=3600, status='pending')
c.commit()
it = rx_row(feed(), r3b)
ok('3b. روشتة pending قديمة من غير أي محاولة → «لسه ما اتوزعتش» ومحتاجة تدخل',
   it is not None and it.get('needs') and it.get('needs_key') == 'not_distributed',
   it and (it.get('needs'), it.get('needs_key'), it.get('search_state')))

# ---------- 4) بتتبحث فعلاً من غير رد: محتاجة تدخل، والسبب مكتوب صح ----------
r4 = new_rx(created_ago=1500, status='forwarded')
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (r4, pid1, now - 1400))
c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'open')", (r4, pid1, now - 1400))
c.commit()
it = rx_row(feed(), r4)
ok('4. بحث شغال من غير رد → «محتاج تدخل» بسبب «من غير رد صيدلية»',
   it is not None and it.get('needs') and 'من غير رد صيدلية' in str(it['needs']), it and (it.get('needs'), it.get('search_state')))
ok('4b. حالة البحث ظاهرة في الحدث', it and it.get('search_state') == 'searching', it and it.get('search_state'))

# ---------- 5) رد بانتظار اعتماد الإدارة: سبب واضح ----------
r5 = new_rx()
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (r5, pid1, now - 1700))
c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,review,updated_at) VALUES(?,?,'available',70,'pending',?)", (r5, pid1, now - 600))
c.commit()
it = rx_row(feed(), r5)
ok('5. رد بانتظار اعتماد الإدارة → السبب «بانتظار اعتماد الإدارة» مش «لسه ما اتوزعتش»',
   it is not None and 'بانتظار اعتماد الإدارة' in str(it.get('needs')), it and it.get('needs'))

# ---------- 6) الطلب اللي كل محطاته معتذرة: مش «من غير مندوب» ----------
_, seller_id = user('01033330009', 'seller')
_t = c.execute("SELECT id FROM shop_types ORDER BY id LIMIT 1").fetchone()
if not _t: _t = (c.execute("INSERT INTO shop_types(name_ar,slug,sort) VALUES('بقالة','groc',1)").lastrowid,)
shop_id = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,'محل الاختبار','محل الاختبار','ش','0100',?,'approved',1,?,?)", (seller_id, _t[0], rid, now, now)).lastrowid
o6 = c.execute("INSERT INTO cart_orders(customer_id,region_id,status,fee,items_total,dropoff_text,delivery_code,search_started_at,created_at,updated_at) VALUES(?,?,'searching',20,100,'عنوان','0000',?,?,?)", (cid, rid, now - 3000, now - 3000, now - 3000)).lastrowid
c.execute("INSERT INTO cart_stops(cart_order_id,seq,shop_id,items_json,items_total,stop_status,created_at) VALUES(?,1,?,'[]',100,'rejected',?)", (o6, shop_id, now - 3000))
c.commit()
f = feed()
cart = next((i for i in f['items'] if i['kind'] == 'cart' and i['id'] == o6), None)
ok('6. طلب سلة كل محطاته معتذرة → مش «محتاج تدخل»', cart is not None and not cart.get('needs'), cart and cart.get('needs'))

# ---------- 7) عدّاد «محتاج تدخل» في اللوحة = عدد الأحداث اللي فعلًا محتاجة ----------
f = feed()
real = sum(1 for i in f['items'] if i.get('needs'))
ok('7. عدّاد «محتاج تدخل» = الأحداث المحتاجة فعلًا بس', f['needs'] == real, (f['needs'], real))

print('FAILED=%d' % len(fails))
if fails: raise SystemExit(1)
print('ALL PASS')
