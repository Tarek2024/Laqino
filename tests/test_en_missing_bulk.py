import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""«ناقص إنجليزي» — أصناف المحلات + تصدير/استيراد CSV: أصناف المحلات في القائمة، التصدير بيرجّع صفوفها، الاستيراد بيحدّث name_en فعلًا وبيتخطى الصفوف الغلط، والمسارات أدمن فقط."""
import os,tempfile,threading,json,time,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='enmb-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server, enmissing
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(m,p,data=None,tok=None,raw=None,ctype=None):
    hd={'Content-Type':ctype or 'application/json'}
    if tok: hd['Authorization']='Bearer '+tok
    body=raw if raw is not None else (json.dumps(data).encode() if data is not None else None)
    r=urllib.request.Request(base+p,body,hd,method=m)
    try:
        with urllib.request.urlopen(r,timeout=10) as x: return x.status,x.headers, x.read()
    except urllib.error.HTTPError as e: return e.code,e.headers,e.read()
def js(m,p,data=None,tok=None):
    st,h,b=call(m,p,data,tok)
    try: return st,json.loads(b)
    except Exception: return st,None

# ---- 0) أصناف المحلات بقت في القائمة
assert 'shop_items' in enmissing.TYPES and enmissing.TYPES['shop_items'][3][0][0]=='name_en', enmissing.TYPES.get('shop_items')
assert enmissing.TYPES['shop_items'][3][0][1]=='name_ar'

# ---- 1) المسارات أدمن فقط (401 بلا توكن)
for p in ('/api/admin/en-missing/export',):
    st,_,_=call('GET',p); assert st==401,(p,st)
st,_,_=call('POST','/api/admin/en-missing/import',{'csv':'type,ref,field,en\n'}); assert st==401,st
st,_=js('POST','/api/admin/shop-items/1/en',{'name_en':'X'}); assert st==401,st

tok=js('POST','/api/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']

# ---- 2) محل وصنفين عربيين بلا إنجليزي
c=server.db()
uid=c.execute("SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1").fetchone()[0]
tid=c.execute("SELECT MIN(id) FROM shop_types").fetchone()[0]; rid=c.execute("SELECT MIN(id) FROM regions").fetchone()[0]
now=int(time.time())
sid=c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',?,?)",
              (uid,tid,'محل اختبار','محل اختبار','عنوان','01000000000',rid,now,now)).lastrowid
def add_item(nm):
    return c.execute("INSERT INTO shop_items(shop_id,name_ar,description,price,is_available,sort,is_featured,status,created_at,updated_at) VALUES(?,?,?,?,1,0,0,'active',?,?)",
                     (sid,nm,'',10.0,now,now)).lastrowid
i1=add_item('صنف أول'); i2=add_item('صنف تاني'); c.commit()

# ---- 3) القائمة: الصنف يظهر بـref مركّب shop_id:item_id
st,r=js('GET','/api/admin/en-missing?type=shop_items&limit=100',tok=tok)
assert st==200 and r['counts']['shop_items']['missing']>=2, (st,r and r.get('counts'))
it=[x for x in r['items'] if x['id']==i1][0]
assert it['ref']=='%d:%d'%(sid,i1) and it['shop_id']==sid and it['fields'][0]['key']=='name_en' and it['fields'][0]['ar']=='صنف أول' and it['fields'][0]['en']=='', it
# فلتر البحث العربي شغال على الأصناف
st,rq=js('GET','/api/admin/en-missing?type=shop_items&q='+urllib.request.quote('صنف تاني'),tok=tok)
assert [x['id'] for x in rq['items']]==[i2], rq

# ---- 4) التصدير CSV: BOM + أعمدة ثابتة + صفوف الأصناف + اسم الملف
st,h,b=call('GET','/api/admin/en-missing/export?type=shop_items',tok=tok)
assert st==200,(st,b[:200])
assert b.startswith(b'\xef\xbb\xbf'), b[:20]
assert 'text/csv' in (h.get('Content-Type') or ''), h.get('Content-Type')
assert 'en-missing-%s.csv'%time.strftime('%Y-%m-%d') in (h.get('Content-Disposition') or ''), h.get('Content-Disposition')
txt=b.decode('utf-8-sig'); lines=txt.strip().split('\r\n')
assert lines[0]=='type,ref,field,label,ar,en', lines[0]
assert any(l.startswith('shop_items,%d:%d,name_en,'%(sid,i1)) for l in lines), lines[:4]
# نفس الفلاتر بتتطبق على التصدير (بحث مفيش نتيجته)
st,h2,b2=call('GET','/api/admin/en-missing/export?type=shop_items&q=zzz-none',tok=tok)
assert st==200 and b2.decode('utf-8-sig').strip().split('\r\n')==['type,ref,field,label,ar,en'], b2

# ---- 5) الاستيراد: يحدّث الخانة المطلوبة بس ويتخطى الغلط
rows=[['shop_items','%d:%d'%(sid,i1),'name_en','الاسم','صنف أول','First item'],
      ['nope','1','name_en','الاسم','س','X'],                       # نوع غير معروف
      ['shop_items','%d:%d'%(sid,i2),'title_en','الاسم','صنف تاني','X'],  # حقل غير معروف للأصناف
      ['shop_items','%d:999999'%(sid),'name_en','الاسم','مش موجود','X'],  # ref مش موجود
      ['shop_items','%d:%d'%(sid,i2),'name_en','الاسم','صنف تاني','']]    # مفيش en
csv_txt='type,ref,field,label,ar,en\n'+'\n'.join(','.join(r) for r in rows)+'\n'
st,res=js('POST','/api/admin/en-missing/import',{'csv':csv_txt},tok=tok)
assert st==200, (st,res)
assert res['updated']==1 and res['skipped']==4 and len(res['errors'])==4, res
assert [e['row'] for e in res['errors']]==[3,4,5,6], res['errors']
c=server.db()
assert c.execute("SELECT name_en,name_ar FROM shop_items WHERE id=?",(i1,)).fetchone()[:2]==('First item','صنف أول')
assert c.execute("SELECT name_en FROM shop_items WHERE id=?",(i2,)).fetchone()[0] is None  # ما اتغيّرش
# الحفظ انعكس على القائمة: الأول بقى مكتمل والتاني لسه ناقص
st,r2=js('GET','/api/admin/en-missing?type=shop_items&limit=100',tok=tok)
assert i1 not in [x['id'] for x in r2['items']] and i2 in [x['id'] for x in r2['items']], r2['items']
# audit مكتوب
assert c.execute("SELECT COUNT(*) FROM audit_log WHERE action='enmissing.import'").fetchone()[0]==1
assert c.execute("SELECT COUNT(*) FROM audit_log WHERE action='enmissing.import_summary'").fetchone()[0]==1

# ---- 6) نفس المسار بيشتغل على نوع تاني (تصنيفات) وبيرفض نوع مركّب بلا shop_id
cid=c.execute("SELECT MIN(id) FROM categories").fetchone()[0]
c.execute("UPDATE categories SET name_en=NULL WHERE id=?",(cid,)); c.commit()
st,res2=js('POST','/api/admin/en-missing/import',{'csv':'type,ref,field,en\ncategories,%d,name_en,QA cat\n'%cid},tok=tok)
assert st==200 and res2['updated']==1 and res2['skipped']==0, res2
assert c.execute("SELECT name_en FROM categories WHERE id=?",(cid,)).fetchone()[0]=='QA cat'
st,res3=js('POST','/api/admin/en-missing/import',{'csv':'type,ref,field,en\nshop_items,%d,name_en,X\n'%i2},tok=tok)
assert st==200 and res3['updated']==0 and res3['skipped']==1 and 'shop_id' in res3['errors'][0]['reason'], res3

# ---- 7) حدود الاستيراد: ملف كبير / صفوف كتير / أعمدة ناقصة
st,_=js('POST','/api/admin/en-missing/import',{'csv':'x\n'*10},tok=tok); assert st==400,st
big='type,ref,field,en\n'+'\n'.join('categories,%d,name_en,X'%cid for _ in range(enmissing.MAX_IMPORT_ROWS+1))+'\n'
st,_=js('POST','/api/admin/en-missing/import',{'csv':big},tok=tok); assert st==400,st
st,_=js('POST','/api/admin/en-missing/import',{},tok=tok); assert st==400,st

# ---- 8) مسار الأدمن للصنف: بيحدّث، وبيتحقق من الطول، ويرفض غير الأدمن
st,rr=js('POST','/api/admin/shop-items/%d/en'%i2,{'name_en':'Second item'},tok=tok)
assert st==200 and rr['name_en']=='Second item', (st,rr)
assert server.db().execute("SELECT name_en FROM shop_items WHERE id=?",(i2,)).fetchone()[0]=='Second item'
st,_=js('POST','/api/admin/shop-items/%d/en'%i2,{'name_en':'x'*81},tok=tok); assert st==400,st
st,_=js('POST','/api/admin/shop-items/999999/en',{'name_en':'x'},tok=tok); assert st==404,st
assert server.db().execute("SELECT COUNT(*) FROM audit_log WHERE action='shopitem.en'").fetchone()[0]==1

ph='01000000077'
js('POST','/api/register',{'phone':ph,'name':'مستخدم','password':'password1'})
utok=js('POST','/api/login',{'phone':ph,'password':'password1'})[1]['token']
for m,p,d in (('GET','/api/admin/en-missing/export',None),('POST','/api/admin/en-missing/import',{'csv':'type,ref,field,en\n'}),('POST','/api/admin/shop-items/%d/en'%i1,{'name_en':'Z'})):
    st,_,_=call(m,p,d,utok); assert st==403,(m,p,st)
print('ALL OK')
