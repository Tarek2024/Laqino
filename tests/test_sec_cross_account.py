import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قسم 12 (عزل البيانات والجلسات والسجلات): عميل ضد عميل، مندوب ضد مندوب، صيدلية ضد صيدلية، الملفات والصور،
الجلسات (خروج/انتهاء/تغيير دور)، وعدم كشف أسرار في السجلات. نسخة محلية بعملية سيرفر داخل العملية."""
import os,sys,json,tempfile,threading,time,io,contextlib,urllib.request,urllib.error
R=_R; sys.path.insert(0,R); os.chdir(R)
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='sec-'); os.environ['LAQINO_WA_VERIFY']='0'
import server, errorlog
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start()
base='http://127.0.0.1:%d/api'%srv.server_address[1]
RES=[]
def call(m,p,d=None,t=None):
    r=urllib.request.Request(base+p,json.dumps(d).encode() if d is not None else None,{'Content-Type':'application/json',**({'Authorization':'Bearer '+t} if t else {})},method=m)
    try:
        with urllib.request.urlopen(r,timeout=8) as x: return x.status,x.read()
    except urllib.error.HTTPError as e: return e.code,e.read()
    except Exception as e: return 0,str(e).encode()
def J(s,b):
    try: return json.loads(b)
    except Exception: return None
def chk(name,cond,note=''):
    RES.append((name,bool(cond),note)); print(('PASS ' if cond else 'FAIL ')+name+(' :: '+str(note) if note and not cond else ''))
def tok(ph,pw='password1'):
    call('POST','/register',{'phone':ph,'name':'u'+ph[-2:],'password':pw})
    s,b=call('POST','/login',{'phone':ph,'password':pw}); return J(s,b)['token']
_base_tok = tok  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def tok(*a, **kw):
    _r = _base_tok(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at=tok('01000000000','AdminPass123')
c1,c2,s1=tok('01011110001'),tok('01011110002'),tok('01011110003')
k1,k2=tok('01011110011'),tok('01011110012')
p1,p2=tok('01011110021'),tok('01011110022')
ids={}
for nm,t in (('c1',c1),('c2',c2),('s1',s1),('k1',k1),('k2',k2),('p1',p1),('p2',p2)):
    ids[nm]=J(*call('GET','/me',None,t))['id']
c=server.db(); now=int(time.time())
def one(sql,a=()): return c.execute(sql,a).fetchone()
rid=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز اختبار','qa-region','markaz',1,1)").lastrowid
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?,?,?,?,?,?)",(rid,)+tuple(ids.values()))
for nm,role in (('k1','courier'),('k2','courier'),('p1','medical_provider'),('p2','medical_provider')):
    c.execute("UPDATE users SET role=? WHERE id=?",(role,ids[nm]))
for nm in ('k1','k2'):
    c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?, 'approved', ?, 1, ?)",(ids[nm],rid,now))
for nm,name in (('p1','صيدلية ١'),('p2','صيدلية ٢')):
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at) VALUES(?,?, 'pharmacy', ?, 'شارع', 'approved', ?)",(ids[nm],name,rid,now))
cat=one("SELECT MIN(id) FROM categories")[0]
lid=c.execute("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?, 'approved', ?)",(ids['s1'],cat,rid,'إعلان','وصف',100,now)).lastrowid
o1=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,courier_id,status,commission,created_at,updated_at) VALUES(?,?,?,?,?,?,?, 'picked_up',0,?,?)",(ids['c1'],rid,'من','إلى','تفاصيل',25,ids['k1'],now,now)).lastrowid
co1=c.execute("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,items_total,status,fee,delivery_code,search_started_at,created_at,updated_at) VALUES(?,?,?,?, 'searching',25,'1234',?,?,?)",(ids['c1'],rid,'عنوان',100,now,now,now)).lastrowid
f1=c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",(ids['c1'],'qa1.png','image/png',10,now)).lastrowid
open(os.path.join(server.UP,'qa1.png'),'wb').write(b'\x89PNG\r\n\x1a\nxx')
rx1=c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,?, 'pending', ?, 'rx')",(ids['c1'],rid,f1,'ملاحظة',now)).lastrowid
c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)",(rx1,ids['p1']))
th1=c.execute("INSERT INTO chat_threads(listing_id,buyer_id,seller_id,created_at,last_message_at) VALUES(?,?,?,?,?)",(lid,ids['c1'],ids['s1'],now,now)).lastrowid
c.execute("INSERT INTO chat_messages(thread_id,sender_id,body,created_at) VALUES(?,?,?,?)",(th1,ids['c1'],'رسالة خاصة',now))
po1=c.execute("INSERT INTO product_orders(customer_id,provider_id,items_json,items_total,note,dropoff_text,status,created_at,updated_at) VALUES(?,?,?,?,?,?, 'new', ?, ?)",(ids['c1'],ids['p1'],'[]',50,'ملاحظة','عنوان',now,now)).lastrowid
c.commit()
print('setup: region=%s listing=%s order=%s cart=%s file=%s rx=%s thread=%s porder=%s'%(rid,lid,o1,co1,f1,rx1,th1,po1))

print('--- 1) عميل ضد عميل ---')
s,b=call('GET','/delivery/orders',None,c2); d=J(s,b) or []
chk('c2 order list excludes c1 order', s==200 and (not isinstance(d,list) or o1 not in [x.get('id') for x in d]),(s,b[:120]))
s1_,b1=call('GET','/delivery/orders',None,c1); d1=J(s1_,b1) or []
chk('positive: c1 sees own order', s1_==200 and isinstance(d1,list) and o1 in [x.get('id') for x in d1],(s1_,b1[:120]))
s,b=call('POST','/delivery/orders/%d/cancel'%o1,{},c2); chk('c2 cannot cancel c1 order', s in (401,403,404,409),(s,b[:100]))
chk('c1 order untouched', one("SELECT status FROM delivery_orders WHERE id=?",(o1,))[0]=='picked_up')
s,b=call('GET','/cart/orders/%d'%co1,None,c2); chk('c2 cannot read c1 cart order', s in (401,403,404),(s,b[:100]))
s,b=call('POST','/cart/orders/%d/cancel'%co1,{},c2); chk('c2 cannot cancel c1 cart order', s in (401,403,404,409),(s,b[:100]))
s,b=call('GET','/medical/prescriptions/%d'%rx1,None,c2); chk('c2 cannot read c1 prescription', s in (401,403,404),(s,b[:100]))
s,b=call('GET','/chats/%d/messages'%th1,None,c2); chk('c2 cannot read c1 chat', s in (401,403,404),(s,b[:100]))
s,b=call('POST','/chats/%d/messages'%th1,{'text':'تسلل'},c2); chk('c2 cannot post into c1 chat', s in (401,403,404,409),(s,b[:100]))
s,b=call('POST','/my/product-orders/%d/cancel'%po1,{},c2); chk('c2 cannot cancel c1 product order', s in (401,403,404,409),(s,b[:100]))
s,b=call('GET','/files/%d'%f1,None,c2); chk('c2 cannot read c1 file', s in (401,403,404),(s,b[:80]))
s,b=call('GET','/files/%d'%f1,None,c1); chk('positive: owner reads own file', s==200,(s,b[:80]))
s,b=call('GET','/files/%d'%f1); chk('anonymous cannot read file', s in (401,403,404),(s,b[:80]))
s,b=call('GET','/notifications',None,c2); d=J(s,b) or {}; it=d.get('items',[]) if isinstance(d,dict) else d
chk('c2 notifications do not include c1 ids', s==200 and all(x.get('ref_id')!=o1 for x in it),(s,b[:100]))

print('--- 2) مندوب ضد مندوب ---')
s,b=call('POST','/courier/orders/%d/accept'%o1,{},k2); chk('k2 cannot accept k1 order', s in (401,403,404,409),(s,b[:100]))
chk('order still k1', one("SELECT courier_id,status FROM delivery_orders WHERE id=?",(o1,))[0]==ids['k1'])
s,b=call('POST','/courier/orders/%d/status'%o1,{'status':'delivered'},k2); chk('k2 cannot change k1 order status', s in (401,403,404,409),(s,b[:100]))
s,b=call('POST','/delivery/orders/%d/fare/approve'%o1,{},k2); chk('k2 cannot approve fare on k1 order', s in (401,403,404,409),(s,b[:100]))
s,b=call('GET','/courier/orders',None,k2); d=J(s,b) or []
chk('k2 courier list excludes k1 order', s==200 and isinstance(d,list) and o1 not in [x.get('id') for x in d],(s,b[:120]))
s,b=call('GET','/files/%d'%f1,None,k2); chk('k2 cannot read c1 file', s in (401,403,404),(s,b[:80]))

print('--- 3) صيدلية ضد صيدلية ---')
s,b=call('GET','/provider/prescriptions/%d'%rx1,None,p2); chk('p2 cannot read rx assigned to p1', s in (401,403,404),(s,b[:100]))
s,b=call('POST','/provider/prescriptions/%d/quote'%rx1,{'price':10},p2); chk('p2 cannot quote rx assigned to p1', s in (401,403,404,409),(s,b[:100]))
s,b=call('GET','/files/%d'%f1,None,p2); chk('p2 cannot read rx image', s in (401,403,404),(s,b[:80]))
s,b=call('GET','/provider/product-orders',None,p2); d=J(s,b) or []
chk('p2 product order list excludes p1 order', s==200 and isinstance(d,list) and po1 not in [x.get('id') for x in d],(s,b[:150]))
s,b=call('POST','/provider/product-orders/%d/accept'%po1,{},p2); chk('p2 cannot accept p1 product order', s in (401,403,404,409),(s,b[:100]))

print('--- 4) الجلسات ---')
s,b=call('GET','/me',None,c2); chk('session valid before logout', s==200)
call('POST','/logout',{},c2)
s,b=call('GET','/me',None,c2); chk('token dead after logout', s==401,(s,b[:80]))
tk=tok('01011110031'); s,b=call('GET','/me',None,tk); chk('fresh token works', s==200)
c.execute("UPDATE sessions SET expires=? WHERE user_id=(SELECT id FROM users WHERE phone='01011110031')",(int(time.time())-5,)); c.commit()
s,b=call('GET','/me',None,tk); chk('expired session refused', s==401,(s,b[:80]))
tk2=tok('01011110032'); uid2=J(*call('GET','/me',None,tk2))['id']
c.execute("UPDATE users SET role='staff' WHERE id=?",(uid2,)); c.commit()
s,b=call('GET','/me',None,tk2); chk('role change takes effect on live token', s==200 and J(s,b)['role']=='staff',(s,b[:80]))
s,b=call('GET','/admin/users',None,tk2); chk('new staff still refused admin users route', s==403,(s,b[:80]))
c.execute("UPDATE users SET role='customer' WHERE id=?",(uid2,)); c.commit()
s,b=call('GET','/admin/orders',None,tk2); chk('demoted staff loses admin access immediately', s==403,(s,b[:80]))

print('--- 5) السجلات ---')
buf=io.StringIO()
with contextlib.redirect_stdout(buf):
    call('POST','/login',{'phone':'01011110003','password':'password1'})
    time.sleep(0.2)
log=buf.getvalue()
chk('access log does not contain the password', 'password1' not in log, log[:200])
chk('access log has no Authorization header value', 'Bearer' not in log, log[:200])
s,b=call('POST','/admin/users/%d/role'%ids['s1'],{'role':'staff','password':'SUPERSECRETVAL'},at)
row=None
for _ in range(30):
    row=one("SELECT detail FROM audit_log WHERE action='admin.http' AND target LIKE '%/role' ORDER BY id DESC LIMIT 1")
    if row: break
    time.sleep(0.1)
chk('audit detail redacts secret-looking fields', row is not None and 'SUPERSECRETVAL' not in (row[0] or '') and '***' in (row[0] or ''), row[0] if row else None)
chk('errorlog.sanitize strips JWT/bearer/phone/email', all(x not in errorlog.sanitize(x,'message') for x in ('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U','Bearer abcdef123456','01012345678','a@b.com')))


print('--- 6) صور الإعلانات والمحادثات وحذف الملفات ---')
lid=c.execute("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?,'pending',?)",(ids['c1'],cat,rid,'إعلان معلق','و',10,now)).lastrowid; c.commit()
lfid=c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",(ids['c1'],'qa-pend.png','image/png',10,now)).lastrowid
open(os.path.join(server.UP,'qa-pend.png'),'wb').write(b'\x89PNG\r\n\x1a\nxx'); c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,0,?)",(lid,lfid,now)); c.commit()
chk('image of a pending listing is not public', call('GET','/listings/%d/images/%d'%(lid,lfid))[0] in (401,403,404))
chk('image of a pending listing is not readable by another user', call('GET','/listings/%d/images/%d'%(lid,lfid),None,c2)[0] in (401,403,404))
c2b=tok('01011110002'); staffb=tok('01011110051'); c.execute("UPDATE users SET role='staff' WHERE phone='01011110051'"); c.commit(); staffb=tok('01011110051')
th2=c.execute("INSERT INTO chat_threads(listing_id,buyer_id,seller_id,created_at,last_message_at) VALUES(?,?,?,?,?)",(lid,ids['c1'],ids['c2'],now,now)).lastrowid
mid=c.execute("INSERT INTO chat_messages(thread_id,sender_id,body,created_at,file_id) VALUES(?,?,?,?,?)",(th2,ids['c1'],'صورة',now,lfid)).lastrowid; c.commit()
chk('chat participant reads the image', call('GET','/chats/%d/images/%d'%(th2,mid),None,c2b)[0]==200)
chk('outsider cannot read a chat image', call('GET','/chats/%d/images/%d'%(th2,mid),None,s1)[0] in (401,403,404))
chk('anonymous cannot read a chat image', call('GET','/chats/%d/images/%d'%(th2,mid))[0] in (401,403,404))
chk('another user cannot delete my file', call('POST','/files/%d/delete'%lfid,{},c2b)[0] in (401,403,404))
chk('staff cannot delete another user\'s file (owner only)', call('POST','/files/%d/delete'%lfid,{},staffb)[0] in (401,403,404))
chk('the file is still there after the refused deletes', call('GET','/files/%d'%lfid,None,c1)[0]==200)
chk('a file linked to a listing/chat cannot be deleted (409, by design)', call('POST','/files/%d/delete'%lfid,{},c1)[0]==409)
solo=c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",(ids['c1'],'qa-solo.png','image/png',10,now)).lastrowid
open(os.path.join(server.UP,'qa-solo.png'),'wb').write(b'\x89PNG\r\n\x1a\nxx'); c.commit()
chk('owner deletes an unlinked file of his own', call('POST','/files/%d/delete'%solo,{},c1)[0]==200)

print('--- 7) تغيير كلمة المرور وحذف الحساب وتخمين الدخول ---')
chk('admin issues a reset code', call('POST','/admin/users/%d/reset-code'%ids['c2'],{},at)[0]==200)
code=J(*call('POST','/admin/users/%d/reset-code'%ids['c2'],{},at))['code']
chk('reset with the code', call('POST','/password/reset',{'phone':'01011110002','code':code,'new_password':'NewPass12345'})[0]==200)
chk('the old token dies after the password reset', call('GET','/me',None,c2)[0]==401)
tk3=tok('01011110041')
chk('account delete works', call('POST','/me/delete',{'password':'password1'},tk3)[0]==200)
chk('token after account delete is dead', call('GET','/me',None,tk3)[0]==401)
chk('deleted account cannot log in', call('POST','/login',{'phone':'01011110041','password':'password1'})[0]==401)
codes=[call('POST','/login',{'phone':'01011110002','password':'wrong%d'%i})[0] for i in range(10)]
chk('brute-force logins are throttled (429 appears)', 429 in codes, codes)

bad=[n for n,o,_ in RES if not o]
print('\n== %d checks, %d failed =='%(len(RES),len(bad)))
for n in bad: print('FAILED:',n)
