import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""صلاحيات الموظف الافتراضية (قرار المالك 6 ديسمبر 2026، عبر Main): تأكيد واتساب، تهيئة تصنيفات المنتجات،
السلة، إعدادات دليفري المحلات، وإعدادات توزيع الروشتات = مقفولة افتراضيًا للموظف، وتُفتح بمنح صريح فقط.
موظف بدون منح → 403 قراءةً وكتابةً. موظف مع منح → 200. المنح لا يتسرّب لتبويب آخر. الأدمن لا يتأثر."""
import os,tempfile,threading,json,time,re,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='sd-'); os.environ['LAQINO_WA_VERIFY']='0'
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
def ok(n,c): print(('PASS ' if c else 'FAIL ')+n); c or exit(1)
def user(ph):
    call('POST','/register',{'phone':ph,'name':'u'+ph[-2:],'password':'password1'}); return call('POST','/login',{'phone':ph,'password':'password1'})[1]['token']
at=call('POST','/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
st=user('01012345691'); sid=call('GET','/me',None,st)[1]['id']
ok('make staff', call('POST','/admin/users/%d/role'%sid,{'role':'staff'},at)[0]==200)
CLOSED_READ=['/admin/verifications','/admin/cart','/admin/cart/rx','/admin/shops-settings','/admin/shop-delivery','/admin/rx/auto-forward','/admin/rx/manual-review','/admin/rx/distribution-mode']
CLOSED_WRITE=[('/admin/verifications/confirm',{'phone':'01099990001','purpose':'register','code':'123456'}),('/admin/products/seed-categories',{}),('/admin/cart',{'enabled':True}),('/admin/shops-settings',{'enabled':True}),('/admin/shop-delivery',{'enabled':True}),('/admin/rx/auto-forward',{'enabled':True}),('/admin/rx/manual-review',{'enabled':True}),('/admin/rx/distribution-mode',{'claim_timeout_minutes':15})]
ok('staff without grants: all of them closed for read', all(call('GET',p,None,st)[0]==403 for p in CLOSED_READ))
ok('staff without grants: all of them closed for write', all(call('POST',p,b,st)[0]==403 for p,b in CLOSED_WRITE))
ok('the refused writes changed nothing', call('GET','/admin/cart',None,at)[1]['enabled'] is False and call('GET','/admin/shop-delivery',None,at)[1]['enabled'] is False and call('GET','/admin/rx/auto-forward',None,at)[1]['enabled'] is False and call('GET','/admin/rx/manual-review',None,at)[1]['enabled'] is False and call('GET','/admin/rx/distribution-mode',None,at)[1]['claim_timeout_minutes']==10)
pm=call('GET','/me/perms',None,st)[1]['perms']
ok('me/perms: the five keys default closed', all(pm[k]['read'] is False and pm[k]['write'] is False and pm[k]['read_src']=='default' and pm[k]['write_src']=='default' for k in ('wa','cart','shopsdelivery','seedcats','dispatch')))
ok('admin is not affected', all(call('GET',p,None,at)[0]==200 for p in CLOSED_READ))
def grant(k,mode,val=True): return call('POST','/admin/staff-perms/%d'%sid,{'key':k,'mode':mode,'allowed':val},at)[0]==200
ok('grant wa read', grant('wa','read'))
ok('wa read opens the list only', call('GET','/admin/verifications',None,st)[0]==200 and call('POST','/admin/verifications/confirm',{'phone':'01099990001','purpose':'register','code':'123456'},st)[0]==403)
c=server.db(); code='246810'; salt=server.secrets.token_hex(16); now=int(time.time())
c.execute("INSERT INTO phone_verifications(phone,purpose,code,salt,expires,attempts,verified_at,created_at) VALUES(?,?,?,?,?,0,NULL,?)",('01099990001','register',server._wa_stored(code,salt),salt,now+600,now)); c.commit()
ok('grant wa write', grant('wa','write'))
ok('wa write confirms a real pending code', call('POST','/admin/verifications/confirm',{'phone':'01099990001','purpose':'register','code':code},st)[0]==200 and c.execute("SELECT verified_at FROM phone_verifications WHERE phone='01099990001'").fetchone()[0] is not None)
ok('grant seedcats write', grant('seedcats','write'))
s,b=call('POST','/admin/products/seed-categories',{},st); ok('seedcats write creates the categories', s==200 and b['created']>=1)
ok('grant cart read', grant('cart','read'))
ok('cart read opens GET, POST still closed', call('GET','/admin/cart',None,st)[0]==200 and call('POST','/admin/cart',{'max_stops':4},st)[0]==403)
ok('grant cart write', grant('cart','write'))
ok('cart write works and admin sees it', call('POST','/admin/cart',{'max_stops':4},st)[0]==200 and call('GET','/admin/cart',None,at)[1]['max_stops']==4)
ok('grant shopsdelivery read', grant('shopsdelivery','read'))
ok('shopsdelivery read opens both screens, POST closed', call('GET','/admin/shops-settings',None,st)[0]==200 and call('GET','/admin/shop-delivery',None,st)[0]==200 and call('POST','/admin/shop-delivery',{'enabled':True},st)[0]==403)
ok('grant shopsdelivery write', grant('shopsdelivery','write'))
ok('shopsdelivery write works and admin sees it', call('POST','/admin/shop-delivery',{'enabled':True,'commission':2},st)[0]==200 and call('GET','/admin/shop-delivery',None,at)[1]['commission']==2.0 and call('GET','/admin/shop-delivery',None,at)[1]['enabled'] is True)
ok('grant dispatch write', grant('dispatch','write'))
ok('dispatch write sets rx timeouts and admin sees them', call('POST','/admin/rx/distribution-mode',{'claim_timeout_minutes':15},st)[0]==200 and call('GET','/admin/rx/distribution-mode',None,at)[1]['claim_timeout_minutes']==15)
st2=user('01012345692'); sid2=call('GET','/me',None,st2)[1]['id']; ok('make second staff', call('POST','/admin/users/%d/role'%sid2,{'role':'staff'},at)[0]==200)
ok('grant cart read to the second staff only', call('POST','/admin/staff-perms/%d'%sid2,{'key':'cart','mode':'read','allowed':True},at)[0]==200)
ok('no leak: second staff gets cart only', call('GET','/admin/cart',None,st2)[0]==200 and all(call('GET',p,None,st2)[0]==403 for p in ('/admin/verifications','/admin/shops-settings','/admin/shop-delivery','/admin/rx/distribution-mode')))
ok('staff still cannot touch staff-perms', call('GET','/admin/staff-perms',None,st)[0]==403 and call('POST','/admin/staff-perms/%d'%sid2,{'key':'cart','mode':'read','allowed':False},st)[0]==403)
ok('staff still cannot change roles', call('POST','/admin/users/%d/role'%sid2,{'role':'customer'},st)[0]==403)
ad=open('static/js/admin.js',encoding='utf8').read()
ok('admin.js hides the wa tab for staff by default', re.search(r"STAFF_DENY=new Set\([^)]*'wa'",ad) is not None)
print('ALL PASS')
