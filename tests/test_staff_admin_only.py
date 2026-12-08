import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""عمليات الهوية والفلوس للمدير فقط حتى لو الموظف عنده منح كامل على التبويب:
كود استعادة كلمة المرور، إنشاء حساب، اعتماد شحن، تعديل محفظة، عكس عمولة (دليفري وسلة).
باقي التبويب يفضل بالمنح (قراءة المستخدمين/الشحن شغالة)، والمنح ما بيتسرّبش من تاب لتاب."""
import os,tempfile,threading,json,time,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='ao-'); os.environ['LAQINO_WA_VERIFY']='0'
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
    call('POST','/register',{'phone':ph,'name':'u'+ph[-2:],'password':'password1'}); t=call('POST','/login',{'phone':ph,'password':'password1'})[1]['token']
    return t, call('GET','/me',None,t)[1]['id']
at=call('POST','/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
c=server.db(); now=int(time.time())
rid=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز','ao-r','markaz',1,1)").lastrowid; c.commit()
st,sid=user('01077770001'); victim,vid=user('01077770002'); cur,cid2=user('01077770003')
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?,?)",(rid,sid,vid,cid2)); c.commit()
ok('make staff', call('POST','/admin/users/%d/role'%sid,{'role':'staff'},at)[0]==200)
c.execute("UPDATE users SET role='courier' WHERE id=?",(vid,)); c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'approved',?,1,?)",(vid,rid,now)); c.commit()
ok('victim is a courier with a wallet', call('GET','/me',None,victim)[1]['role']=='courier')
def grant(k,m='write'): return call('POST','/admin/staff-perms/%d'%sid,{'key':k,'mode':m,'allowed':True},at)[0]==200

# ---- users: قراءة شغالة، هوية مقفولة
ok('grant users write', grant('users'))
ok('staff still reads the users list', call('GET','/admin/users?q=01077770002',None,st)[0]==200)
ok('staff cannot issue a password reset code for any account', call('POST','/admin/users/%d/reset-code'%vid,{},st)[0]==403)
ok('staff cannot create a new account', call('POST','/admin/users/activate',{'name':'عميل','phone':'01077779999'},st)[0]==403)
ok('admin still issues the reset code', call('POST','/admin/users/%d/reset-code'%vid,{},at)[0]==200)
ok('admin still creates accounts', call('POST','/admin/users/activate',{'name':'عميل','phone':'01077779998'},at)[0]==201)
ok('role change still admin-only for staff', call('POST','/admin/users/%d/role'%cid2,{'role':'staff'},st)[0]==403)

# ---- topups: قراءة شغالة، اعتماد الشحن مقفول
tp=c.execute("INSERT INTO topup_requests(courier_id,amount,transfer_ref,status,created_at) VALUES(?,100,'REF-AO','pending',?)",(vid,now)).lastrowid; c.commit()
ok('grant topups write', grant('topups'))
ok('staff reads the topup queue', call('GET','/admin/topups',None,st)[0]==200)
ok('staff cannot approve a topup (money)', call('POST','/admin/topups/%d/review'%tp,{'status':'approved'},st)[0]==403)
ok('the refused approval credited nothing', c.execute("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='topup' AND ref_id=?",(tp,)).fetchone()[0]==0)
ok('admin approves it', call('POST','/admin/topups/%d/review'%tp,{'status':'approved'},at)[0]==200 and c.execute("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='topup' AND ref_id=?",(tp,)).fetchone()[0]==1)

# ---- couriers: تعديل المحفظة مقفول
ok('grant couriers write', grant('couriers'))
ok('staff cannot adjust a wallet', call('POST','/admin/couriers/%d/wallet-adjust'%vid,{'amount':500,'reason':'اختبار'},st)[0]==403)
ok('admin adjusts the wallet', call('POST','/admin/couriers/%d/wallet-adjust'%vid,{'amount':500,'reason':'اختبار'},at)[0]==201)

# ---- عكس العمولة: دليفري وسلة
oid=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,courier_id,status,commission,created_at,updated_at) VALUES(?,?,'أ','ب',25,?,'completed',5,?,?)",(cid2,rid,vid,now,now)).lastrowid
c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,'commission',-5,'order',?,?)",(vid,oid,now)); c.commit()
ok('grant orders write', grant('orders'))
ok('staff cannot reverse a delivery commission', call('POST','/admin/orders/%d/reverse-commission'%oid,{'reason':'اختبار'},st)[0]==403)
ok('admin reverses it', call('POST','/admin/orders/%d/reverse-commission'%oid,{'reason':'اختبار'},at)[0]==200)
co=c.execute("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,items_total,status,fee,delivery_code,search_started_at,created_at,updated_at,commission) VALUES(?,?,'ع',50,'completed',10,'1',?,?,?,10)",(cid2,rid,now,now,now)).lastrowid
c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,'commission',-10,'cart_order',?,?)",(vid,co,now)); c.commit()
call('POST','/admin/shops-settings',{'enabled':True},at)  # السلة شغالة طول ما المحلات شغالة (cart.enabled)
ok('grant cart write', grant('cart'))
ok('staff cannot reverse a cart commission', call('POST','/admin/cart/orders/%d/reverse-commission'%co,{'reason':'اختبار'},st)[0]==403)
ok('admin reverses it', call('POST','/admin/cart/orders/%d/reverse-commission'%co,{'reason':'اختبار'},at)[0]==200)

# ---- حسم الاعتراض (بيقرر مصير العمولة) مقفول على الموظف حتى بمنح orders write
d1=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,courier_id,status,commission,created_at,updated_at) VALUES(?,?,'أ','ب',25,?,'disputed',5,?,?)",(cid2,rid,vid,now,now)).lastrowid
c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,'commission',-5,'order',?,?)",(vid,d1,now)); c.commit()
ok('staff cannot resolve a customer dispute (it decides the commission)', call('POST','/admin/orders/%d/dispute-resolve'%d1,{'outcome':'customer','reason':'اختبار'},st)[0]==403)
ok('the refused resolve changed nothing', c.execute("SELECT status FROM delivery_orders WHERE id=?",(d1,)).fetchone()[0]=='disputed' and c.execute("SELECT COUNT(*) FROM wallet_entries WHERE kind='reversal' AND ref_type='order' AND ref_id=?",(d1,)).fetchone()[0]==0)
ok('admin resolves it and the commission is reversed', call('POST','/admin/orders/%d/dispute-resolve'%d1,{'outcome':'customer','reason':'اختبار'},at)[0]==200 and c.execute("SELECT status FROM delivery_orders WHERE id=?",(d1,)).fetchone()[0]=='completed' and c.execute("SELECT COUNT(*) FROM wallet_entries WHERE kind='reversal' AND ref_type='order' AND ref_id=?",(d1,)).fetchone()[0]==1)

# ---- لا تسرّب بين التابات، وstaff-perms مقفول
st2,sid2=user('01077770004'); ok('second staff', call('POST','/admin/users/%d/role'%sid2,{'role':'staff'},at)[0]==200)
ok('grant only cart read to the second staff', call('POST','/admin/staff-perms/%d'%sid2,{'key':'cart','mode':'read','allowed':True},at)[0]==200)
ok('no leak: users/topups/couriers still 403 for him', all(call('GET',p,None,st2)[0]==403 for p in ('/admin/users','/admin/topups','/admin/couriers','/admin/reports')))
ok('the orders tab stays open by default for staff (unchanged)', call('GET','/admin/orders',None,st2)[0]==200)
ok('staff-perms itself still 403', call('GET','/admin/staff-perms',None,st)[0]==403 and call('POST','/admin/staff-perms/%d'%sid2,{'key':'users','mode':'write','allowed':True},st)[0]==403)
print('ALL PASS')
