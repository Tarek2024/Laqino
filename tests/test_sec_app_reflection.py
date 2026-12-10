import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قسم 11+12 (لوحة الإدارة وانعكاسها على التطبيق): موظف بكل المنح على 142 مسار إداري بدون 5xx، والعمليات الحساسة لسه مرفوضة،
وكل قرار إداري/موظف بان فعليًا في واجهة التطبيق (إعلان/منتج/صيدلية/مندوب/محل)، وحماية الصور والملفات."""
import os,sys,re,glob,json,base64,tempfile,threading,time,urllib.request,urllib.error
R=_R; sys.path.insert(0,R); os.chdir(R)
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='s2-'); os.environ['LAQINO_WA_VERIFY']='0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start()
base='http://127.0.0.1:%d/api'%srv.server_address[1]
RES=[]
def call(m,p,d=None,t=None):
    r=urllib.request.Request(base+p,json.dumps(d).encode() if d is not None else None,{'Content-Type':'application/json',**({'Authorization':'Bearer '+t} if t else {})},method=m)
    try:
        with urllib.request.urlopen(r,timeout=10) as x: return x.status,x.read()
    except urllib.error.HTTPError as e: return e.code,e.read()
    except Exception as e: return 0,str(e).encode()
def J(s,b):
    try: return json.loads(b)
    except Exception: return None
def LST(s,b):
    d=J(s,b)
    if isinstance(d,dict):
        for k in ('items','products','pharmacies','listings','offers','data'):
            if isinstance(d.get(k),list): d=d[k]; break
    return [x for x in d if isinstance(x,dict)] if isinstance(d,list) else []
def chk(n,c,extra=''):
    RES.append((n,bool(c))); print(('PASS ' if c else 'FAIL ')+n+((' :: '+str(extra)[:300]) if (not c and extra!='') else ''))
def tok(ph,pw='password1'):
    call('POST','/register',{'phone':ph,'name':'u'+ph[-3:],'password':pw})
    s,b=call('POST','/login',{'phone':ph,'password':pw}); return J(s,b)['token']
_base_tok = tok  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def tok(*a, **kw):
    _r = _base_tok(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

c=server.db(); now=int(time.time())
def q(sql,a=()):
    r=c.execute(sql,a); c.commit(); return r
at=tok('01000000000','AdminPass123')
staff=tok('01044440001'); c1=tok('01044440002'); c2=tok('01044440003'); seller=tok('01044440004'); courier=tok('01044440005'); pharm=tok('01044440006'); owner=tok('01044440007')
ids={}
for nm,t in (('staff',staff),('c1',c1),('c2',c2),('seller',seller),('courier',courier),('pharm',pharm),('owner',owner)):
    ids[nm]=J(*call('GET','/me',None,t))['id']
g=q("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('محافظة س٢','s2-g','governorate',1,1)").lastrowid
m_=q("INSERT INTO regions(name_ar,slug,level,parent_id,is_active,sort) VALUES('مركز س٢','s2-m','markaz',?,1,1)",(g,)).lastrowid
rid=q("INSERT INTO regions(name_ar,slug,level,parent_id,is_active,sort) VALUES('منطقة س٢','s2-z','zone',?,1,1)",(m_,)).lastrowid
call('POST','/admin/region-fees',{'region_id':rid,'fee':25},at); call('POST','/admin/shops-settings',{'enabled':True},at)
q("UPDATE users SET region_id=? WHERE id IN (%s)"%",".join('?'*len(ids)),(rid,)+tuple(ids.values()))
q("UPDATE users SET role='courier' WHERE id=?",(ids['courier'],)); q("UPDATE users SET role='medical_provider' WHERE id=?",(ids['pharm'],))
q("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'pending',?,0,?)",(ids['courier'],rid,now))
q("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,'صيدلية س٢','pharmacy',?,'شارع','pending',?,1)",(ids['pharm'],rid,now))
import market as _mk
cat=q("SELECT id FROM categories WHERE id IN " + _mk.VISIBLE_CATEGORIES + " ORDER BY id LIMIT 1").fetchone()[0]
listing_pending=q("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?,'pending',?)",(ids['seller'],cat,rid,'إعلان س٢','وصف',100,now)).lastrowid
listing2=q("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?,'pending',?)",(ids['seller'],cat,rid,'إعلان س٢ ب','وصف',150,now)).lastrowid
offer=q("INSERT INTO product_offers(provider_id,category_id,title,brand,description,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,?,'براند','وصف',30,1,'pending',?,?,?)",(ids['pharm'],cat,'منتج س٢',now,now,now)).lastrowid
q("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,lat,lng,status,is_open,created_at,updated_at) VALUES(?,1,'محل س٢','محل س٢','شارع','01012345678',?,0,0,'approved',1,?,?)",(ids['owner'],rid,now,now))
shop=q("SELECT id FROM shops WHERE owner_id=?",(ids['owner'],)).fetchone()[0]
q("INSERT INTO shop_items(shop_id,name_ar,price,is_available,sort,status,created_at,updated_at) VALUES(?,?,20,1,1,'active',?,?)",(shop,'صنف س٢',now,now))
item=q("SELECT id FROM shop_items WHERE shop_id=?",(shop,)).fetchone()[0]
import zlib,struct
def _png(w=8,h=8):
    raw=b''.join(b'\x00'+bytes([200,10,10])*w for _ in range(h))
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    return b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b'')
PNG=_png()
import base64
print('setup ok: region=%s shop=%s item=%s listings=%s,%s offer=%s'%(rid,shop,item,listing_pending,listing2,offer))

print('--- A) موظف بكل المنح ---')
print('make staff',call('POST','/admin/users/%d/role'%ids['staff'],{'role':'staff'},at)[0])
s,b=call('GET','/admin/staff-perms',None,at); keys=J(s,b)['keys']; print('keys:',len(keys))
for k in keys:
    for m in ('read','write'):
        call('POST','/admin/staff-perms/%d'%ids['staff'],{'key':k,'mode':m,'allowed':True},at)
pm=J(*call('GET','/me/perms',None,staff))['perms']
chk('every tab granted read+write', all(pm[k]['read'] and pm[k]['write'] for k in keys), [k for k in keys if not (pm[k]['read'] and pm[k]['write'])])
src=''.join(open(f,encoding='utf8').read() for f in glob.glob(R+'/*.py') if not f.endswith('_test.py') and not os.path.basename(f).startswith('test'))
paths=sorted(set(re.findall(r'["\'](/api/admin/[A-Za-z0-9_/\-\\()+\[\]\.\*|?:<>]*)["\']',src)))
cl=[]
for p in paths:
    qq=re.sub(r'\(\\\\d\+\)|\\\\d\+|\(\[[^\]]*\]\+\)','1',p); qq=re.sub(r'\([^)]*\)\??','x',qq) if '(' in qq else qq
    qq=qq.replace('\\','')
    if re.search(r'[\[\]\*\+\?\(\)\|]',qq): continue
    cl.append(qq)
cl=sorted(set(cl))
bad403=[]; srv_err=[]; forbid=('/api/admin/staff-perms','/api/admin/community')
for p in cl:
    for m in ('GET','POST'):
        s,b=call(m,p,{} if m=='POST' else None,staff)
        if s>=500: srv_err.append((m,p,s,b[:100]))
        if s in (401,403) and not p.startswith(forbid): bad403.append((m,p,s))
        if s==401: bad403.append((m,p,'401-unauth'))
chk('no 5xx for a fully granted staff across %d admin paths'%len(cl), not srv_err, srv_err[:6])
chk('403 only on staff-perms/community', not bad403, bad403[:10])
s,b=call('POST','/admin/users/%d/role'%ids['c2'],{'role':'staff','password':'AdminPass123'},staff)
chk('role change still refused even with every grant', s==403 and J(*call('GET','/me',None,c2))['role']=='customer',(s,b[:120]))
s,b=call('GET','/admin/staff-perms',None,staff); chk('staff-perms still refused', s==403,(s,b[:80]))

print('--- B) انعكاس عمليات الإدارة والموظف على التطبيق ---')
call('POST','/admin/features',{'products_global_list':True,'products':True},at)
s,b=call('GET','/listings?region_id=%d'%rid); t1=[x['id'] for x in LST(s,b)]
chk('pending listing is not public before approval', listing_pending not in t1, t1[:5])
s,b=call('POST','/admin/listings/%d/review'%listing_pending,{'status':'approved'},staff)
chk('staff(with listings grant) approves the listing', s==200,(s,b[:120]))
s,b=call('GET','/listings?region_id=%d'%rid); t2=[x['id'] for x in LST(s,b)]
chk('approved listing is now public in the app', listing_pending in t2, t2[:5])
s,b=call('POST','/admin/listings/%d/review'%listing2,{'status':'rejected','reason':'مخالف'},staff)
s,b=call('GET','/listings?region_id=%d'%rid); t3=[x['id'] for x in LST(s,b)]
chk('rejected listing stays out of the app', listing2 not in t3 and s==200, t3[:5])
s,b=call('GET','/medical/products?region_id=%d'%rid); pl=[x.get('id') for x in LST(s,b)]
chk('pending product offer is not public', offer not in pl, pl[:5])
s,b=call('POST','/admin/products/%d/review'%offer,{'status':'approved'},staff); chk('staff approves the product offer', s==200,(s,b[:120]))
s,b=call('GET','/medical/products?region_id=%d'%rid); pl2=[x.get('id') for x in LST(s,b)]
s,b=call('GET','/medical/pharmacies?region_id=%d'%rid); ph=[(x.get('user_id') or x.get('id')) for x in LST(s,b)]
chk('pending pharmacy is not listed to customers', ids['pharm'] not in ph, ph[:5])
s,b=call('POST','/admin/providers/%d/review'%ids['pharm'],{'status':'approved'},at); chk('admin approves the pharmacy', s==200,(s,b[:120]))
s,b=call('GET','/medical/pharmacies?region_id=%d'%rid); ph2=[(x.get('user_id') or x.get('id')) for x in LST(s,b)]
chk('approved pharmacy appears to customers', ids['pharm'] in ph2, ph2[:5])
s,b=call('GET','/medical/products?region_id=%d'%rid); pl2=[x.get('id') for x in LST(s,b)]
chk('approved product is now public in the app (after its pharmacy is approved)', offer in pl2, pl2[:5])
s,b=call('POST','/admin/providers/%d/review'%ids['pharm'],{'status':'suspended','reason':'اختبار'},at)
s,b=call('GET','/medical/pharmacies?region_id=%d'%rid); ph3=[(x.get('user_id') or x.get('id')) for x in LST(s,b)]
chk('suspending the pharmacy removes it from the app', ids['pharm'] not in ph3, ph3[:5])
s,b=call('POST','/courier/online',{'online':True},courier); chk('pending courier cannot go online', s in (401,403,409),(s,b[:120]))
q("UPDATE couriers SET status='approved' WHERE user_id=?",(ids['courier'],)); s=200
s,b=call('POST','/courier/online',{'online':True},courier); chk('approved courier can go online', s==200,(s,b[:120]))
s,b=call('POST','/admin/couriers/%d/review'%ids['courier'],{'status':'suspended','reason':'اختبار'},at)
s,b=call('POST','/courier/online',{'online':True},courier); chk('suspended courier is blocked in the app', s in (401,403,409),(s,b[:120]))
s,b=call('GET','/courier/orders',None,courier); chk('suspended courier cannot see the order pool', s in (401,403),(s,b[:120]))
s,b=call('POST','/cart/items',{'shop_id':shop,'item_id':item,'qty':1},c1); chk('customer can add from an approved open shop', s==200,(s,b[:150]))
s,b=call('POST','/admin/shops/%d/review'%shop,{'status':'suspended','reason':'اختبار الإيقاف'},at); chk('admin suspends the shop', s==200,(s,b[:120]))
s,b=call('POST','/cart/items',{'shop_id':shop,'item_id':item,'qty':2},c1); chk('suspended shop cannot be ordered from', s in (403,404,409),(s,b[:150]))
s,b=call('POST','/admin/shops/%d/review'%shop,{'status':'approved'},at)
s,b=call('GET','/me',None,c1); chk('region change: deactivated region refused', call('POST','/me/region',{'region_id':999999},c1)[0]==400)

print('--- C) الصور والملفات ---')
def up(t):
    s,b=call('POST','/files',{'data':base64.b64encode(PNG).decode()},t); return s,(J(s,b) or {}).get('id')
s,fid=up(c1); chk('customer uploads an image', s==201 and fid,(s,fid))
chk('owner reads own image', call('GET','/files/%d'%fid,None,c1)[0]==200)
chk('other customer cannot read it', call('GET','/files/%d'%fid,None,c2)[0]==404)
chk('anonymous cannot read it', call('GET','/files/%d'%fid)[0]==401)
chk('courier cannot read it', call('GET','/files/%d'%fid,None,courier)[0]==404)
s,b=call('GET','/files/%d'%fid,None,staff); chk('staff cannot read an unbound file without an owning tab (403)', s==403,(s,b[:60]))
chk('the 403 body carries no file data', s==403 and str(fid).encode() not in b and b'image' not in b,(s,b[:60]))
s,ofid=up(owner); chk('shop owner uploads an item image', s==201 and ofid,(s,ofid))
s,b=call('POST','/owner/shops/%d/items/%d/edit'%(shop,item),{'name_ar':'صنف س٢','price':20,'image_ids':[ofid]},owner); chk('owner attaches it to the item', s==200,(s,b[:150]))
s,b=call('GET','/shops/%d/images/%d'%(shop,ofid)); chk('approved shop item image is public', s==200,(s,b[:80]))
call('POST','/admin/shops/%d/review'%shop,{'status':'suspended','reason':'اختبار الإيقاف'},at)
s,b=call('GET','/shops/%d/images/%d'%(shop,ofid)); chk('suspended shop item image is no longer public', s in (403,404),(s,b[:80]))
s,b=call('GET','/files/%d'%ofid); chk('suspended item image not readable anonymously via /files', s in (401,403,404),(s,b[:60]))
call('POST','/admin/shops/%d/review'%shop,{'status':'approved'},at)
s,b=call('POST','/owner/shops/%d/items/%d/edit'%(shop,item),{'name_ar':'صنف س٢','price':20,'image_ids':[fid]},owner)
chk('a prescription/other-user file cannot be attached as a shop image', s in (400,403,404,409),(s,b[:150]))
s,b=call('GET','/shops/%d/images/%d'%(shop,fid)); chk('the foreign file stays private', s in (403,404),(s,b[:80]))
call('POST','/admin/providers/%d/review'%ids['pharm'],{'status':'approved'},at)
s,lfid=up(pharm); chk('pharmacy uploads a logo', s==201 and lfid,(s,lfid))
s,b=call('POST','/admin/providers/%d/identity'%ids['pharm'],{'logo_file_id':lfid},at); chk('admin links the pharmacy logo', s==200,(s,b[:150]))
s,b=call('GET','/medical/pharmacies/%d/images/%d'%(ids['pharm'],lfid)); chk('approved pharmacy logo is public', s==200,(s,b[:80]))
call('POST','/admin/providers/%d/review'%ids['pharm'],{'status':'suspended','reason':'اختبار'},at)
s,b=call('GET','/medical/pharmacies/%d/images/%d'%(ids['pharm'],lfid)); chk('suspended pharmacy logo is not public', s in (403,404),(s,b[:80]))
s,b=call('GET','/files/%d'%lfid); chk('suspended pharmacy logo not readable anonymously', s in (401,403,404),(s,b[:60]))
s,b=call('POST','/admin/chats/reports/1/resolve',{},staff)
print()
bad=[n for n,o in RES if not o]
print('== %d checks, %d failed =='%(len(RES),len(bad)))
for n in bad: print('FAILED:',n)
sys.exit(1 if bad else 0)  # فحص فاشل = الملف يخرج بكود فشل (كان بيعدّي أخضر وهو فيه فشل)
