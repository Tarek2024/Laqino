import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""حقول *_en: تُقبل اختياريًا، نص فاضي = مسح (NULL)، وترجع في GET الأدمن. مسارات /en أدمن فقط وبدون تغيير status."""
import os,tempfile,threading,time,json,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='laqino-i18n-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
c=server.db(); now=int(time.time())
try:
    reg=c.execute("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1").fetchone() or c.execute("SELECT id FROM regions WHERE is_active=1 ORDER BY id LIMIT 1").fetchone()
    rid=reg['id']
    _sp=c.execute("SELECT id FROM specialties LIMIT 1").fetchone()
    sp=_sp['id'] if _sp else c.execute("INSERT INTO specialties(name_ar,name_norm,is_active) VALUES('باطنة','باطنة',1)").lastrowid
    _cat=c.execute("SELECT id FROM categories LIMIT 1").fetchone()
    cat=_cat['id'] if _cat else c.execute("INSERT INTO categories(section,slug,name_ar,sort,is_active) VALUES('medical','general','عام',1,1)").lastrowid
    # صيدلية معتمدة (مزوّد) + مستخدم عادي للتقديم + صيدلية قيد المراجعة
    salt='11'*16
    prov=c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",('01077770001','صيدلية',server.hp('password1',salt),salt,'medical_provider',rid,now)).lastrowid
    c.execute("INSERT INTO providers(user_id,name_ar,region_id,address,status,created_at) VALUES(?,?,?,?,'approved',?)",(prov,'صيدلية الاختبار',rid,'عنوان',now))
    app=c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",('01077770002','متقدم',server.hp('password1',salt),salt,'medical_provider',rid,now)).lastrowid
    po=c.execute("INSERT INTO product_offers(provider_id,category_id,title,description,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,?,?,?,1,'pending',?,?,?)",(prov,cat,'منتج','وصف',50,now,now,now)).lastrowid
    ex=c.execute("INSERT INTO exchange_deals(provider_id,title,details,qty,expiry_date,orig_price,price,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'pending',?,?)",(prov,'إعلان','تفاصيل',5,'2030-01-01',100,80,now,now)).lastrowid
    c.commit()
finally:c.close()
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(method,path,data=None,token=None):
    headers={'Content-Type':'application/json'}
    if token: headers['Authorization']='Bearer '+token
    req=urllib.request.Request(base+path,json.dumps(data).encode() if data is not None else None,headers,method=method)
    try:
        with urllib.request.urlopen(req,timeout=8) as r:return r.status,json.loads(r.read())
    except urllib.error.HTTPError as e:
        try: return e.code,json.loads(e.read())
        except Exception: return e.code,None
fails=[]
def ok(label,cond,extra=''):
    print(('PASS ' if cond else 'FAIL ')+label+('' if cond else ' :: '+str(extra)))
    if not cond: fails.append(label)
_,lg=call('POST','/api/login',{'phone':'01000000000','password':'AdminPass123'}); at=lg['token']
_,lg2=call('POST','/api/login',{'phone':'01077770001','password':'password1'}); pt=lg2['token']
_,lg3=call('POST','/api/login',{'phone':'01077770002','password':'password1'}); apt=lg3['token']

# 1) تقديم صيدلية بـaddress_en
st,r=call('POST','/api/providers/apply',{'name_ar':'صيدلية متقدمة','name_en':'Applicant Pharmacy','region_id':rid,'address':'شارع 1','address_en':'1 Main Street'},apt)
ok('apply يقبل address_en', st==201, (st,r))
st,pend=call('GET','/api/admin/providers?status=pending',token=at)
row=next((x for x in pend if x.get('address_en')=='1 Main Street'),None)
ok('GET الأدمن يرجّع address_en', row is not None, pend[:2])
# 2) تعديل ثم مسح address_en
if row:
    uid=row['user_id']
    st,_=call('POST','/api/admin/providers/%d/settings'%uid,{'address_en':'7 New Road'},at)
    st,pend=call('GET','/api/admin/providers?status=pending',token=at)
    ok('settings يحدّث address_en', next(x for x in pend if x['user_id']==uid)['address_en']=='7 New Road', '')
    call('POST','/api/admin/providers/%d/settings'%uid,{'address_en':''},at)
    st,pend=call('GET','/api/admin/providers?status=pending',token=at)
    ok('نص فاضي يمسح address_en (NULL)', next(x for x in pend if x['user_id']==uid)['address_en'] is None, '')

# 3) طبيب
st,r=call('POST','/api/admin/doctors',{'name_ar':'د. اختبار','name_en':'Dr Test','specialty_id':sp,'region_id':rid,'clinic_name':'عيادة','clinic_name_en':'Test Clinic','address':'عنوان','address_en':'Clinic Street'},at)
ok('إضافة طبيب تقبل الحقول الإنجليزية', st==201, (st,r))
st,docs=call('GET','/api/admin/doctors',token=at)
d=next((x for x in docs if x.get('id')==(r or {}).get('id')),None)
ok('GET الأطباء يرجّع clinic_name_en/address_en', d is not None and d.get('clinic_name_en')=='Test Clinic' and d.get('address_en')=='Clinic Street', d)

# 4) معمل
st,r2=call('POST','/api/admin/labs',{'name_ar':'معمل اختبار','name_en':'Test Lab','region_id':rid,'address':'عنوان','address_en':'Lab Street','hours':'9-5','hours_en':'9am-5pm','phone':'01000000001'},at)
ok('إضافة معمل تقبل الحقول الإنجليزية', st==201, (st,r2))
st,labs=call('GET','/api/admin/labs',token=at)
lb=next((x for x in labs if x.get('id')==(r2 or {}).get('id')),None)
ok('GET المعامل يرجّع address_en/hours_en', lb is not None and lb.get('address_en')=='Lab Street' and lb.get('hours_en')=='9am-5pm', lb)

# 5) منتج: مسار /en
st,_=call('POST','/api/admin/products/%d/en'%po,{'title_en':'Product EN','description_en':'Desc EN'},at)
st,rows=call('GET','/api/admin/products?status=pending',token=at)
p=next((x for x in rows if x.get('id')==po),None)
ok('منتج: /en يحفظ وGET يرجّع', p is not None and p.get('title_en')=='Product EN' and p.get('description_en')=='Desc EN', p)
st,rows=call('GET','/api/admin/products?status=pending',token=at)
ok('منتج: status لم يتغيّر', next(x for x in rows if x['id']==po)['status']=='pending', '')
st,_=call('POST','/api/admin/products/%d/en'%po,{'description_en':''},at)
st,rows=call('GET','/api/admin/products?status=pending',token=at)
ok('منتج: نص فاضي يمسح description_en', next(x for x in rows if x['id']==po)['description_en'] is None, '')
st,_=call('POST','/api/admin/products/%d/en'%po,{'title_en':'x'*161},at)
ok('منتج: عنوان إنجليزي >160 → 400', st==400, st)

# 6) تبادل: مسار /en
st,_=call('POST','/api/admin/exchange/%d/en'%ex,{'title_en':'Deal EN','details_en':'Details EN'},at)
st,rows=call('GET','/api/admin/exchange?status=pending',token=at)
e=next((x for x in rows if x.get('id')==ex),None)
ok('تبادل: /en يحفظ وGET يرجّع', e is not None and e.get('title_en')=='Deal EN' and e.get('details_en')=='Details EN', e)
st,rows=call('GET','/api/admin/exchange?status=pending',token=at)
ok('تبادل: status لم يتغيّر', next(x for x in rows if x['id']==ex)['status']=='pending', '')

# 7) مسارات /en أدمن فقط
st,_=call('POST','/api/admin/products/%d/en'%po,{'title_en':'Nope'},pt)
ok('منتج /en: صيدلية → 403', st==403, st)
st,_=call('POST','/api/admin/exchange/%d/en'%ex,{'title_en':'Nope'},pt)
ok('تبادل /en: صيدلية → 403', st==403, st)

print('FAILS:', fails if fails else 'لا شيء')
raise SystemExit(1 if fails else 0)
