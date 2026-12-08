import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""إيقاف/تفعيل حساب عميل من الإدارة (قرار المالك 6 ديسمبر 2026): عمود users.status (إضافة فقط، الافتراضي active)،
مساري suspend/activate للأدمن فقط (مش بالمنح)، الإيقاف يمنع الدخول ويُلغي كل الجلسات القائمة، والطلبات القديمة تفضل زي ما هي.
وكمان الحذف الإداري لصورة/ملف مستخدم آخر: أدمن فقط، حماية 409 للملفات المرتبطة، وحذف من التخزين + سجل."""
import os,tempfile,threading,json,time,zlib,struct,base64,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='us-'); os.environ['LAQINO_WA_VERIFY']='0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d/api'%srv.server_address[1]
def call(m,p,d=None,t=None):
    r=urllib.request.Request(base+p,json.dumps(d).encode() if d is not None else None,{'Content-Type':'application/json',**({'Authorization':'Bearer '+t} if t else {})},method=m)
    try:
        with urllib.request.urlopen(r,timeout=8) as x: return x.status,json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code,json.loads(e.read())
        except Exception: return e.code,None
def ok(n,c,extra=''): print(('PASS ' if c else 'FAIL ')+n+((' :: '+str(extra)[:200]) if (not c and extra!='') else '')); c or exit(1)
def user(ph):
    call('POST','/register',{'phone':ph,'name':'u'+ph[-3:],'password':'password1'}); t=call('POST','/login',{'phone':ph,'password':'password1'})[1]['token']
    return t, call('GET','/me',None,t)[1]['id']
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def png(w=8,h=8):
    raw=b''.join(b'\x00'+bytes([40,140,90])*w for _ in range(h))
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    return b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b'')
at=call('POST','/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
aid=call('GET','/me',None,at)[1]['id']
c=server.db(); now=int(time.time())
rid=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز','us-r','markaz',1,1)").lastrowid; c.commit()
cust,cid=user('01033330001'); other,_=user('01033330002'); stf,sid=user('01033330003')
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?)",(rid,cid,sid)); c.commit()
oid=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,status,commission,created_at,updated_at) VALUES(?,?,'أ','ب',25,'searching',0,?,?)",(cid,rid,now,now)).lastrowid; c.commit()

ok('customer works before suspension', call('GET','/me',None,cust)[0]==200)
ok('suspend the customer', call('POST','/admin/users/%d/suspend'%cid,{'reason':'إساءة'},at)[0]==200)
s,b=call('GET','/me',None,cust); ok('the old token is refused (its session was revoked)', s==401,(s,b))
import hashlib,secrets as _sec
_t=_sec.token_urlsafe(32); c.execute("INSERT INTO sessions VALUES(?,?,?)",(hashlib.sha256(_t.encode()).hexdigest(),cid,int(time.time())+3600)); c.commit()
s,b=call('GET','/me',None,_t); ok('even a live session is refused while suspended (403 account_suspended)', s==403 and (b or {}).get('code')=='account_suspended',(s,b))
c.execute("DELETE FROM sessions WHERE user_id=?",(cid,)); c.commit()
s,b=call('POST','/login',{'phone':'01033330001','password':'password1'}); ok('login is refused with a clear code', s==403 and (b or {}).get('code')=='account_suspended',(s,b))
ok('no sessions left for him', c.execute("SELECT COUNT(*) FROM sessions WHERE user_id=?",(cid,)).fetchone()[0]==0)
ok('his order is untouched and still readable by the admin', c.execute("SELECT status FROM delivery_orders WHERE id=?",(oid,)).fetchone()[0]=='searching' and any(o['id']==oid for o in (call('GET','/admin/orders',None,at)[1] or [])))
ok('the users list shows him as suspended', any(u['id']==cid and u['status']=='suspended' for u in (call('GET','/admin/users?q=01033330001',None,at)[1] or [])))
ok('staff cannot suspend anyone', call('POST','/admin/users/%d/suspend'%cid,{},stf)[0]==403)
ok('admin cannot suspend an admin', call('POST','/admin/users/1/suspend',{},at)[0]==409)
ok('admin cannot suspend himself', call('POST','/admin/users/%d/suspend'%aid,{},at)[0]==409)

ok('activate the customer', call('POST','/admin/users/%d/activate'%cid,{},at)[0]==200)
s,b=call('POST','/login',{'phone':'01033330001','password':'password1'}); ok('he can log in again', s==200 and bool((b or {}).get('token')),(s,b))
cust=(b or {}).get('token')
ok('and uses the app normally', call('GET','/me',None,cust)[0]==200 and call('GET','/delivery/orders',None,cust)[0]==200)
ok('his old order is still there', c.execute("SELECT status FROM delivery_orders WHERE id=?",(oid,)).fetchone()[0]=='searching')

def up(t):
    s,b=call('POST','/files',{'data':base64.b64encode(png()).decode()},t); return (b or {}).get('id')
fid=up(cust); ok('customer uploads a standalone image', fid is not None)
fpath=c.execute("SELECT path FROM files WHERE id=?",(fid,)).fetchone()[0]
ok('staff cannot delete it', call('POST','/admin/files/%d/delete'%fid,{},stf)[0]==403)
ok('admin deletes it', call('POST','/admin/files/%d/delete'%fid,{'reason':'محتوى مخالف'},at)[0]==200)
ok('the row is gone and the bytes are gone from storage', c.execute("SELECT COUNT(*) FROM files WHERE id=?",(fid,)).fetchone()[0]==0 and not os.path.exists(os.path.join(server.UP, fpath)))
r=c.execute("SELECT * FROM audit_log WHERE action='file.admin_delete' AND target=?",(str(fid),)).fetchone()
ok('the admin delete is audited with actor, owner and reason', r is not None and r['actor_id']==aid and str(cid) in (r['detail'] or '') and 'محتوى مخالف' in (r['detail'] or ''), dict(r) if r else None)
fid2=up(cust)
cat=c.execute("SELECT MIN(id) FROM categories").fetchone()[0]
lid=c.execute("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?,'approved',?)",(cid,cat,rid,'إعلان','و',10,now)).lastrowid
c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,0,?)",(lid,fid2,now)); c.commit()
ok('a file linked to a listing is refused (409, protection kept)', call('POST','/admin/files/%d/delete'%fid2,{},at)[0]==409)
ok('it is still there', c.execute("SELECT COUNT(*) FROM files WHERE id=?",(fid2,)).fetchone()[0]==1)
print('ALL PASS')
