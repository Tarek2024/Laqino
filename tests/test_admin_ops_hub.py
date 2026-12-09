import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""مركز العمليات في «المتابعة» (قرار المالك 8 ديسمبر 2026): ليستة واحدة للتلات أنواع.
الملف بيثبت:
  1. طلب العميل العادي = «طلب دليفري»، وأي origin_type مؤسسة = «طلب مندوب» (صيدلية/محل) — نفس الجدول، تفريق بالـorigin_type.
  2. اسم المحل/الصيدلية الحقيقي (مش نص حر): shop_delivery_links للمحل، providers لطلب الصيدلية.
  3. المندوب: قبل ولا لسه + وقت القبول + الأجرة اللي حددها وحالتها.
  4. طلب السلة: محطاته وحالة كل محطة.
  5. الروشتة: عدّادات صيدليات/ردّت/جزئي/رفض/سكتت/انتهت مهلتها، وعلامة «ردود جزئية».
  6. عدّادات الفلاتر مطابقة للليستة.
  7. القراءة فقط: صفوف الطلبات ما بتتغيرش من عرض الشاشة.
"""
import os, tempfile, threading, json, time, urllib.request, urllib.error
os.environ['LAQINO_DB'] = tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS'] = tempfile.mkdtemp(prefix='hub-'); os.environ['LAQINO_WA_VERIFY'] = '0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000', 'AdminPass123')
srv = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
base = 'http://127.0.0.1:%d/api' % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(base + p, json.dumps(d).encode() if d is not None else None,
                              {'Content-Type': 'application/json', **({'Authorization': 'Bearer ' + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=30) as x: return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except Exception: return e.code, None

fails = []
def ok(name, cond, extra=''):
    print(('PASS ' if cond else 'FAIL ') + name + ((' :: ' + str(extra)[:300]) if (not cond and extra != '') else ''))
    if not cond: fails.append(name)

def user(ph):
    call('POST', '/register', {'phone': ph, 'name': 'u' + ph[-3:], 'password': 'password1'})
    t = call('POST', '/login', {'phone': ph, 'password': 'password1'})[1]['token']
    return t, call('GET', '/me', None, t)[1]['id']

at = call('POST', '/login', {'phone': '01000000000', 'password': 'AdminPass123'})[1]['token']
c = server.db(); now = int(time.time())
rid = c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز الاختبار','hub-r','markaz',1,1)").lastrowid; c.commit()

def feed():
    return call('GET', '/admin/notifications?limit=100', None, at)[1]

def row(f, kind, oid):
    return next((i for i in f['items'] if i['kind'] == kind and i['id'] == oid), None)

# ---------- مستخدمين: عميل + صيدليتين + مندوب ----------
_, cid = user('01044440001')
_, p1 = user('01044440002'); _, p2 = user('01044440003')
c.execute("UPDATE users SET region_id=?, role='medical_provider' WHERE id IN (?,?)", (rid, p1, p2))
for uid, nm in ((p1, 'صيدلية النور'), (p2, 'صيدلية الشفاء')):
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,'ش','approved',?,1)", (uid, nm, rid, now))
c.execute("UPDATE users SET region_id=? WHERE id=?", (rid, cid))
c.commit()
_, cou = user('01044440009')
c.execute("UPDATE users SET region_id=?, role='courier' WHERE id=?", (rid, cou))
try: c.execute("INSERT INTO couriers(user_id,status,region_id,vehicle_type,is_available,last_seen,created_at) VALUES(?,?,?,'motorcycle',1,?,?)", (cou, 'approved', rid, now, now))
except Exception as e: print('couriers row warn:', e)
c.commit()

# ---------- طلبات ----------
def order(origin, customer, pickup, status='searching', fee=0.0, fare_status='approved', courier_id=None, ago=3000, **kw):
    cols = dict(origin_type=origin, pickup_text=pickup, dropoff_text='٧ شارع الجيزة', details=kw.get('details', ''),
                fee=fee, status=status, commission=0, created_at=now - ago, updated_at=now - ago,
                search_started_at=now - ago, delivery_code=kw.get('code', '%06d' % (now % 999999)),
                fare_status=fare_status, comm_type='fixed', comm_value=0, vehicle_type='motorcycle')
    if courier_id: cols['courier_id'] = courier_id
    for k in ('pd_price', 'pd_note'):
        if k in kw: cols[k] = kw[k]
    ks = ','.join(cols)
    oid = c.execute("INSERT INTO delivery_orders(customer_id,region_id,%s) VALUES(?,?,%s)" % (ks, ','.join('?' * len(cols))),
                    (customer, rid, *cols.values())).lastrowid
    c.commit(); return oid

o_cust = order(None, cid, 'مطعم النور — الدقي', code='900001')                                    # طلب عميل عادي
o_ph = order('provider_pickup', p1, 'صيدلية النور — الدقي', code='900002', pd_price=40, pd_note='معايا روشتة العميل')  # طلب مندوب من صيدلية
o_asg = order('provider_pickup', p2, 'صيدلية الشفاء — المهندسين', status='assigned', fee=35.0, courier_id=cou, ago=2400, code='900003')
c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,NULL,'searching',?)", (o_asg, p2, now - 2400))
c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,'searching','assigned',?)", (o_asg, cou, now - 600))
# محل (مطعم) يطلب مندوب: الاسم الحقيقي من shop_delivery_links
c.execute("INSERT OR IGNORE INTO shop_types(slug,name_ar,sort,is_active,created_at) VALUES('restaurant','مطاعم',1,1,?)", (now,))
c.commit()
tid = c.execute("SELECT id FROM shop_types ORDER BY id LIMIT 1").fetchone()[0]
_, sown = user('01044440008')
c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,'مطعم البركة','مطعم البركة','ش','01044440008',?,'approved',1,?,?)", (sown, tid, rid, now, now))
sid = c.execute("SELECT id FROM shops WHERE name_ar='مطعم البركة'").fetchone()[0]
o_shop = order('shop_order', sown, 'نص حر مش اسم المحل', ago=1500, fare_status='none', code='900004')
c.execute("INSERT INTO shop_delivery_links(order_id,shop_id,kind,items_json,items_total,note,created_at) VALUES(?,?,'shop_order','[]',210,'٣ وجبات',?)", (o_shop, sid, now - 1500))
c.commit()

# ---------- طلبات السلة: واحدة بمحطات حية، وواحدة كل محطاتها اعتذرت ----------
def cart(status='searching', ago=2600, fare_status='none', fee=0.0, code='800001'):
    return c.execute("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,items_total,status,fee,fare_status,commission,delivery_code,search_started_at,created_at,updated_at) "
                     "VALUES(?,?,'١٢ شارع التحرير',310,?,?,?,0,?,?,?,?)", (cid, rid, status, fee, fare_status, code, now - ago, now - ago, now - ago)).lastrowid
co_live = cart(code='800001')
c.execute("INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,stop_status,accepted_at,created_at) VALUES(?,1,'shop',?,'[]',210,'accepted',?,?)", (co_live, sid, now - 2400, now - 2600))
rx_for_stop = c.execute("INSERT INTO prescriptions(customer_id,region_id,status,kind,note,created_at) VALUES(?,?,'forwarded','rx','روشتة محطة',?)", (cid, rid, now - 2600)).lastrowid
c.execute("INSERT INTO cart_rx_stops(cart_order_id,seq,provider_id,prescription_id,items_json,items_total,stop_status,created_at) VALUES(?,2,?,?,'[]',100,'new',?)", (co_live, p2, rx_for_stop, now - 2600))
co_dead = cart(ago=3000, code='800002')
c.execute("INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,stop_status,created_at) VALUES(?,1,'shop',?,'[]',210,'rejected',?)", (co_dead, sid, now - 3000))
c.commit()

# ---------- روشتات: واحدة برد جزئي وواحدة برد كامل ----------
def new_rx(ago=1800, status='forwarded'):
    r = c.execute("INSERT INTO prescriptions(customer_id,region_id,status,kind,note,created_at) VALUES(?,?,?,'rx','روشتة',?)", (cid, rid, status, now - ago)).lastrowid
    c.commit(); return r
def reply(prid, pid, status, price, items):
    c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (prid, pid, now - 1700))
    c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,review,updated_at) VALUES(?,?,?,?,'approved',?)", (prid, pid, status, price, now - 900))
    c.execute("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", (prid, pid))
    for i, (nm, st) in enumerate(items):
        c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,1,20,?)", (prid, pid, i, nm, 1 if st == 'available' else 0))
        c.execute("INSERT INTO rx_quote_item_status(prescription_id,provider_id,line_no,item_status) VALUES(?,?,?,?)", (prid, pid, i, st))
    c.commit()
rx_part = new_rx(); reply(rx_part, p1, 'needs_confirmation', 180, [('بنادول', 'available'), ('أوجمntين', 'unavailable'), ('فيتامين', 'available')])
rx_full = new_rx(); reply(rx_full, p2, 'available', 240, [('بنادول', 'available'), ('أوجمنتين', 'available')])

# ---------- حالات إضافية: استلام من محل، طلب منتجات لسه مستني القبول، رد جزئي رفضته الإدارة ----------
o_pick = order('shop_pickup', sown, 'مطعم البركة — الدقي', ago=600, fare_status='approved', code='900005')
c.execute("INSERT INTO shop_delivery_links(order_id,shop_id,kind,items_json,items_total,note,created_at) VALUES(?,?,'shop_pickup','[]',0,'',?)", (o_pick, sid, now - 600))
c.commit()
c.execute("INSERT INTO product_orders(customer_id,provider_id,items_json,items_total,note,dropoff_text,status,created_at,updated_at) "
          "VALUES(?,?,'[]',120,'','١٢ شارع التحرير','new',?,?)", (cid, p2, now - 3000, now - 3000))
c.commit()
rx_rej = new_rx(ago=1200)
c.execute("INSERT INTO prescription_access(prescription_id,provider_id,sent_at) VALUES(?,?,?)", (rx_rej, p1, now - 1100))
c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,review,updated_at) VALUES(?,?,'needs_confirmation',90,'rejected',?)", (rx_rej, p1, now - 600))
c.execute("UPDATE prescription_responses SET review='rejected' WHERE prescription_id=? AND provider_id=?", (rx_rej, p1))  # الترigger بيحطها pending
c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,0,'بنادول',1,20,1)", (rx_rej, p1))
c.execute("INSERT INTO rx_quote_item_status(prescription_id,provider_id,line_no,item_status) VALUES(?,?,0,'available')", (rx_rej, p1))
c.commit()

# ---------- القراءة فقط: لقطة قبل/بعد ----------
snap_sql = ("SELECT COUNT(*) FROM delivery_orders", "SELECT COUNT(*) FROM cart_orders",
            "SELECT COALESCE(SUM(fee),0) FROM delivery_orders", "SELECT COALESCE(SUM(items_total),0) FROM cart_orders")
before = [c.execute(q).fetchone()[0] for q in snap_sql]
f = feed()
after = [c.execute(q).fetchone()[0] for q in snap_sql]
ok('٠. الشاشة قراءة فقط — صفوف وإجماليات الطلبات ما اتغيرتش', before == after, (before, after))

# ---------- ١) التفريق بين طلب العميل وطلب المؤسسة ----------
it = row(f, 'delivery', o_cust)
ok('١. طلب العميل العادي = «طلب دليفري»', it is not None and it['kind'] == 'delivery' and 'مطعم النور' in (it.get('party') or ''), it and it.get('party'))
it = row(f, 'courier', o_ph)
ok('١ب. طلب مندوب من صيدلية = «طلب مندوب» مش «طلب دليفري»',
   it is not None and it['origin'] == 'provider_pickup' and it['origin_label'] == 'طلب مندوب من صيدلية', it and (it.get('origin'), it.get('origin_label')))
ok('١ج. اسم الصيدلية الحقيقي من providers (مش نص حر)', it is not None and it.get('origin_name') == 'صيدلية النور', it and it.get('origin_name'))
ok('١د. السعر اللي الصيدلية كتبته والملاحظة ظاهرين', it is not None and it.get('pd_price') == 40 and it.get('pd_note') == 'معايا روشتة العميل', it and (it.get('pd_price'), it.get('pd_note')))
ok('١هـ. طلب المندوب اللي بيتبحث له = «محتاج تدخل» بسبب واضح', it is not None and bool(it.get('needs')) and 'من غير مندوب' in it['needs'], it and it.get('needs'))
it = row(f, 'courier', o_shop)
ok('١و. طلب مندوب من محل: الاسم الحقيقي من shop_delivery_links مش النص الحر',
   it is not None and it.get('origin_name') == 'مطعم البركة' and 'مطعم البركة' in (it.get('party') or ''), it and (it.get('origin_name'), it.get('party')))

# ---------- ٢) المندوب: قبل ولا لسه + الأجرة اللي حددها ----------
it = row(f, 'courier', o_asg)
ok('٢. طلب عليه مندوب: قبل + اسمه + وقت القبول', it is not None and it['accepted'] and it.get('courier') == 'u009' and it.get('accepted_at'), it and (it.get('accepted'), it.get('courier'), it.get('accepted_at')))
ok('٢ب. الأجرة اللي المندوب حددها + حالتها', it is not None and it.get('fare') == 35.0 and it.get('fare_status') == 'approved', it and (it.get('fare'), it.get('fare_status')))
ok('٢ج. الطلب المسند مش «محتاج تدخل»', it is not None and not it.get('needs'), it and it.get('needs'))
it = row(f, 'courier', o_ph)
ok('٢د. الطلب اللي لسه محدش قبله: الأجرة لسه محددة', it is not None and it.get('accepted') is False and it.get('fare') is None, it and (it.get('accepted'), it.get('fare')))

# ---------- ٣) طلب السلة: المحطات ----------
it = row(f, 'cart', co_live)
ok('٣. طلب السلة: محطتيه ظاهرين بحالتهم', it is not None and len(it.get('stops') or []) == 2 and {s['state'] for s in it['stops']} == {'accepted', 'new'}, it and it.get('stops'))
ok('٣ب. طلب السلة من غير مندوب = «محتاج تدخل»', it is not None and bool(it.get('needs')), it and it.get('needs'))
it = row(f, 'cart', co_dead)
ok('٣ج. طلب السلة اللي كل محطاته اعتذرت مش «محتاج تدخل»', it is not None and not it.get('needs'), it and it.get('needs'))

# ---------- ٤) الروشتات: العدّادات وعلامة الرد الجزئي ----------
it = next(i for i in f['items'] if i['kind'] == 'rx' and i['id'] == rx_part)
k = it.get('rx_counts') or {}
ok('٤. الروشتة اللي فيها رد جزئي معلّمة «ردود جزئية»', it.get('partial') is True, it.get('partial'))
ok('٤ب. عدّاد الصيدليات: اتبعتت لواحدة، ردّت واحدة، جزئي ١', k.get('sent') == 1 and k.get('replied') == 1 and k.get('partial') == 1, k)
it = next(i for i in f['items'] if i['kind'] == 'rx' and i['id'] == rx_full)
ok('٤ج. الرد الكامل مش بيتحسب «ردود جزئية»', it.get('partial') is False and (it.get('rx_counts') or {}).get('partial') == 0, it.get('rx_counts'))

# ---------- ٥) عدّادات الفلاتر: كل عدّاد = عدد الصفوف اللي الفلتر بيعرضها من نفس الرد ----------
C = f.get('counts') or {}
items = f['items']

def match(i, k):
    if k == 'all': return True
    if k == 'partial': return bool(i.get('partial'))
    if k == 'needs': return bool(i.get('needs'))
    if k == 'delivery':
        # shop_order = توصيل لعميل + طلب مندوب في نفس الوقت، فبيدخل الفلترين
        return i['kind'] == 'delivery' or (i['kind'] == 'courier' and i.get('origin') == 'shop_order')
    return i['kind'] == k

exp = {k: sum(1 for i in items if match(i, k)) for k in ('all', 'rx', 'delivery', 'cart', 'courier', 'product', 'partial', 'needs')}
ok('٥. كل عدّاد مطابق لعدد صفوفه من نفس الرد', C == exp, {'got': C, 'exp': exp})
ok('٥ب. «طلبات دليفري» مش بتجمع السلة ولا المنتجات معاها',
   C.get('delivery') == sum(1 for i in items if i['kind'] == 'delivery' or (i['kind'] == 'courier' and i.get('origin') == 'shop_order')),
   (C.get('delivery'), [i['kind'] for i in items]))
ok('٥ز. طلب العميل من محل (shop_order) داخل «طلبات دليفري» و«طلبات مندوب» الاتنين',
   any(i['id'] == o_shop and i.get('origin') == 'shop_order' and match(i, 'delivery') and match(i, 'courier') for i in items),
   [i.get('origin') for i in items if i['id'] == o_shop])
ok('٥ج. «طلبات سلة» عندها عدّاد لوحده (مش صفر)', C.get('cart') == 2, C.get('cart'))
ok('٥د. «طلبات مندوب» فيها الصيدلية اللي لسه + المسندة + المحل + الاستلام من محل', C.get('courier') == 4, C.get('courier'))
ok('٥هـ. «ردود جزئية» فيها روشتة واحدة بس', C.get('partial') == 1, C.get('partial'))
ok('٥و. «محتاج تدخل» في الهيدر = نفس رقم الحبة', f.get('needs') == C.get('needs'), (f.get('needs'), C.get('needs')))

# ---------- ٦) حقول معلومة ناقصة/مضللة ----------
it = row(f, 'delivery', o_cust)
ok('٦. تليفون العميل موجود في الفيد', it is not None and it.get('phone') == '01044440001', it and it.get('phone'))
it = row(f, 'cart', co_live)
ok('٦ب. طلب السلة: عنوان التسليم مش فاضي',
   it is not None and it.get('dropoff') == '١٢ شارع التحرير', it and (it.get('dropoff'), it.get('details')))
it = row(f, 'courier', o_pick)
ok('٦ج. «استلام من محل» نوعه صح ومش «طلب دليفري»',
   it is not None and it.get('origin') == 'shop_pickup' and it.get('origin_label') == 'طلب مندوب من محل', it and (it.get('origin'), it.get('origin_label')))
ok('٦د. اسم المحل جاي من shop_delivery_links (استلام كمان)', it is not None and it.get('origin_name') == 'مطعم البركة', it and it.get('origin_name'))
ok('٦هـ. أجرة صفر معتمدة = «بلا أجرة داخل التطبيق» مش «لسه ما اتحددتش»',
   it is not None and it.get('no_fee_in_app') is True and it.get('fare') is None, it and (it.get('no_fee_in_app'), it.get('fare'), it.get('fare_status')))
it = next((i for i in items if i['kind'] == 'product'), None)
ok('٦و. طلب منتجات لسه مستني قبول الصيدلية ظاهر', it is not None and it.get('pre') is True and it.get('status') == 'new', it and (it.get('pre'), it.get('status')))
ok('٦ز. ومالوش مندوب ولا أجرة لسه', it is not None and it.get('courier_id') == 0 and it.get('fare') is None, it and (it.get('courier_id'), it.get('fare')))
it = row(f, 'courier', o_asg)
ok('٦ح. وقت التعيين = آخر حدث تعيين (MAX) مش أقدمه', it is not None and it.get('accepted_at') == now - 600, it and it.get('accepted_at'))
ok('٦ط. الفيد بيقول لو قصّ عند 200 صف', f.get('truncated') is False, f.get('truncated'))

# ---------- ٧) الروشتات: الاستبعاد والعدّادات ----------
rx_ids = [i['id'] for i in items if i['kind'] == 'rx']
ok('٧. روشتة محطة السلة مش ظاهرة روشتة مستقلة', rx_for_stop not in rx_ids, rx_ids)
it = next((i for i in items if i['kind'] == 'rx' and i['id'] == rx_rej), None)
ok('٧ب. رد جزئي رفضته الإدارة مش «ردود جزئية»', it is not None and it.get('partial') is False, it and (it.get('partial'), it.get('rx_counts')))
it = next(i for i in items if i['kind'] == 'rx' and i['id'] == rx_part)
k2 = it.get('rx_counts') or {}
ok('٧ج. «سكتت» و«اطّلعت بلا رد» عدّادين منفصلين', 'silent' in k2 and 'seen' in k2, k2)
it = next(i for i in items if i['kind'] == 'rx' and i['id'] == rx_full)
ph0 = (it.get('pharmacies') or [{}])[0]
ok('٧د. «آخر حدث» مش نفس وقت «اتبعتت» لما الصيدلية ردت', ph0.get('at') != ph0.get('sent_at'), ph0)

# ---------- ٨) اللوحة الويب: نفس مفاتيح الفلاتر ونفس شرطها (خلط السلة مع الدليفري كان بيكسر العدّاد) ----------
import re as _re
import admin_notifications as _an
_js = open(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'static', 'js', 'admin.js'), encoding='utf-8').read()
_mf = _re.search(r"const MON_F=\[(.*?)\];", _js)
_keys_js = _re.findall(r"\['(\w+)'", _mf.group(1)) if _mf else []
ok('٨. حبات فلتر اللوحة الويب = مفاتيح عدّادات السيرفر', _keys_js == list(_an.COUNT_KEYS), (_keys_js, list(_an.COUNT_KEYS)))
_mm = _re.search(r"const MON_MATCH=\(i,k\)=>(.*?);", _js)
_cond = _mm.group(1) if _mm else ''
ok('٨ب. «طلبات دليفري» في الويب دليفري بس، والسلة والمنتجات لهم حبات لوحدهم',
   "(k==='delivery'&&(i.kind==='delivery'||i.kind==='cart'))" not in _cond and "(k==='cart'&&i.kind==='cart')" in _cond and "(k==='product'&&i.kind==='product')" in _cond, _cond[:200])


# ---------- ٩) دفعة مراجعة الحدود (9 ديسمبر 2026): الوصول لما بعد أول صفحة، عدّاد الرجوع للبحث،
#             سبب الاعتراض، كل المحطات اعتذرت، تليفون الصيدلية، عنوان «بحث نواقص»، والردود المرفوضة ----------
f1 = call('GET', '/admin/notifications?limit=1', None, at)[1]
f150 = call('GET', '/admin/notifications?limit=150', None, at)[1]
ok('٩. limit أكبر من 100 بيتقبل والصفحة الكبيرة بترجّع كل الصفوف',
   len(f150['items']) == f150['total'] and len(f1['items']) == 1 and f1['total'] == f150['total'],
   (len(f1['items']), f1['total'], len(f150['items'])))
ok('٩ب. total بيفضل إجمالي كل الأحداث مهما كانت الصفحة صغيرة', f1['total'] > 1, f1['total'])

for i in range(3):
    c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)",
              (1, 'order.reassign', str(o_cust), None, now - 100 - i))
c.commit()
it = row(feed(), 'delivery', o_cust)
ok('٩ج. عدّاد «رجع للبحث» في الفيد', it is not None and it.get('reassigns') == 3, it and it.get('reassigns'))

c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)",
          (cid, 'order.dispute', str(o_cust), json.dumps({'reason': 'الطلب وصل ناقص'}, ensure_ascii=False), now - 50))
c.commit()
it = row(feed(), 'delivery', o_cust)
ok('٩د. سبب الاعتراض جاي في الفيد', it is not None and it.get('dispute_reason') == 'الطلب وصل ناقص', it and it.get('dispute_reason'))

ok('٩هـ. طلب السلة اللي كل محطاته اعتذرت معلّم stops_declined',
   row(feed(), 'cart', co_dead).get('stops_declined') is True, row(feed(), 'cart', co_dead).get('stops_declined'))
ok('٩و. طلب السلة اللي لسه محطاته شغالة مش معلّم', row(feed(), 'cart', co_live).get('stops_declined') is False)

it = next(i for i in f150['items'] if i['kind'] == 'product')
ok('٩ز. تليفون الصيدلية في صف طلب المنتجات', it.get('party_phone') == '01044440003', it.get('party_phone'))

c.execute("UPDATE prescriptions SET kind='item' WHERE id=?", (rx_full,)); c.commit()
it = row(feed(), 'rx', rx_full)
ok('٩ح. عنوان روشتة kind=item من السيرفر «بحث نواقص»', it is not None and it.get('title').startswith('بحث نواقص #'), it and it.get('title'))

it = row(feed(), 'rx', rx_rej)
k = it.get('rx_counts') or {}
ok('٩ط. رد مرفوض إداريًا بيتحسب في «ردّت» و«ردود مرفوضة»',
   k.get('replied') == 1 and k.get('rejected') == 1, k)
ok('٩ي. بادج الصيدلية بيقول «رد مرفوض» مش «رد»',
   any(p.get('state') == 'رد مرفوض' for p in (it.get('pharmacies') or [])), [p.get('state') for p in (it.get('pharmacies') or [])])

c.execute("INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,created_at) "
          "SELECT cart_order_id,99,kind,shop_id,items_json,items_total,created_at FROM cart_stops WHERE cart_order_id=? ORDER BY seq LIMIT 1", (co_live,))
c.commit()
it = row(feed(), 'cart', co_live)
shop1 = c.execute("SELECT COALESCE(NULLIF(sh.name_ar,''),NULLIF(sh.name_en,''),'') n FROM cart_stops s JOIN shops sh ON sh.id=s.shop_id WHERE s.cart_order_id=? ORDER BY s.seq LIMIT 1", (co_live,)).fetchone()[0]
ok('٩ك. محطتين لنفس المحل بيظهروا الاتنين في سطر المحطات (التكرار بالمفتاح مش بالاسم)',
   it is not None and (it.get('party') or '').count(shop1) == 2, (it and it.get('party'), shop1))
c.execute("DELETE FROM cart_stops WHERE cart_order_id=? AND seq=99", (co_live,)); c.commit()


# ---------- ١٠) آخر دفعة: عمر المحطة، ملاحظة وصور الروشتة في الفيد، وربط بحث النواقص بأصله ----------
c.execute("INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,created_at) "
          "SELECT cart_order_id,98,kind,shop_id,items_json,items_total,? FROM cart_stops WHERE cart_order_id=? ORDER BY seq LIMIT 1",
          (now - 5400, co_live,)); c.commit()
it = row(feed(), 'cart', co_live)
mins = [s.get('minutes') for s in (it.get('stops') or [])]
ok('١٠. عمر كل محطة بالدقايق في الفيد', 90 in mins, mins)
c.execute("DELETE FROM cart_stops WHERE cart_order_id=? AND seq=98", (co_live,)); c.commit()

c.execute("UPDATE prescriptions SET note='خد الدوا مرتين في اليوم' WHERE id=?", (rx_full,)); c.commit()
it = row(feed(), 'rx', rx_full)
ok('١٠ب. ملاحظة العميل على الروشتة جاية في الفيد', it is not None and it.get('note') == 'خد الدوا مرتين في اليوم', it and it.get('note'))
try:
    _fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                     (cid, 'rx-full.png', 'image/png', 20000, now)).lastrowid
    c.execute("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(?,?,?)", (rx_full, _fid, 1)); c.commit()
except Exception as e:
    print('rx_images warn:', e)
it = row(feed(), 'rx', rx_full)
ok('١٠ج. صور الروشتة في الفيد (ids للعرض في الكارت)', isinstance(it.get('files'), list) and len(it.get('files')) >= 1,
   it and it.get('files'))

try:
    c.execute("INSERT INTO rx_search_links(parent_prescription_id,child_prescription_id,search_kind,created_at) VALUES(?,?,?,?)",
              (rx_full, rx_rej, 'typed_items', now)); c.commit()
except Exception as e:
    print('rx_search_links warn:', e)
f = feed()
ok('١٠د. بحث النواقص عارف الروشتة الأصلية', (row(f, 'rx', rx_rej) or {}).get('parent_rx') == rx_full,
   (row(f, 'rx', rx_rej) or {}).get('parent_rx'))
ok('١٠هـ. الروشتة الأصلية بتعرض أبحاث النواقص اللي عليها', rx_rej in ((row(f, 'rx', rx_full) or {}).get('searches') or []),
   (row(f, 'rx', rx_full) or {}).get('searches'))

print('\n' + ('ALL PASS' if not fails else 'FAILED=%d' % len(fails)))
