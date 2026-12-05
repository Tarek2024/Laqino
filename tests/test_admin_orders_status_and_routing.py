import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""QA fixes: /api/admin/orders?status=all means no filter, and routing settings normalize legacy stored values."""
import os,tempfile,threading,time,json,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='laqino-adminfix-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
c=server.db(); now=int(time.time())
try:
    reg=c.execute("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1").fetchone() or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()
    rid=reg['id']
    admin_id=c.execute("SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1").fetchone()['id']
    # طلبين: واحد searching وواحد cancelled — عشان الفلترة تبان
    for st in ('searching','cancelled'):
        c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,delivery_code,fare_status,status) VALUES(?,?,?,?,?,?,?,?,?,?,'none',?)",
                  (admin_id,rid,'من','إلى',20,0,now,now,now,'0000'+st[:2],st))
    c.commit()
finally:c.close()
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(method,path,data=None,token=None):
    headers={'Content-Type':'application/json'}
    if token: headers['Authorization']='Bearer '+token
    req=urllib.request.Request(base+path,json.dumps(data).encode() if data is not None else None,headers,method=method)
    try:
        with urllib.request.urlopen(req,timeout=5) as r:return r.status,json.loads(r.read())
    except urllib.error.HTTPError as e:return e.code,json.loads(e.read())
_,login=call('POST','/api/login',{'phone':'01000000000','password':'AdminPass123'})
token=login['token']
fails=[]
def ok(label,cond,extra=''):
    print(('PASS ' if cond else 'FAIL ')+label+('' if cond else ' :: '+str(extra)))
    if not cond: fails.append(label)

st,allrows=call('GET','/api/admin/orders?status=all',token=token)
st2,nofilter=call('GET','/api/admin/orders',token=token)
st3,searching=call('GET','/api/admin/orders?status=searching',token=token)
st4,cancelled=call('GET','/api/admin/orders?status=cancelled',token=token)
ok('status=all يرجع كل الطلبات زي بلا فلتر', st==200 and len(allrows)==len(nofilter)==2, (st,len(allrows),len(nofilter)))
ok('status=searching يفلتر صح', st3==200 and [r['status'] for r in searching]==['searching'], (st3,searching))
ok('status=cancelled يفلتر صح', st4==200 and [r['status'] for r in cancelled]==['cancelled'], (st4,cancelled))
st5,empty=call('GET','/api/admin/orders?status=',token=token)
ok('status فاضي = بلا فلتر', st5==200 and len(empty)==2, (st5,len(empty)))

# إعدادات التوجيه: قيمة قديمة 'auto' ومسار مباشر فاضي
c=server.db()
try:
    c.execute("INSERT INTO settings(key,value) VALUES('rx_routing_mode','auto') ON CONFLICT(key) DO UPDATE SET value='auto'")
    c.execute("INSERT INTO settings(key,value) VALUES('rx_direct_provider_id','') ON CONFLICT(key) DO UPDATE SET value=''")
    c.commit()
finally:c.close()
st6,rs=call('GET','/api/admin/rx/routing-settings',token=token)
ok('rx_routing_mode القديم auto يترجع automatic', st6==200 and rs['settings'].get('rx_routing_mode')=='automatic', (st6,rs.get('settings')))
ok('rx_direct_provider_id الفاضي يرجع null', st6==200 and rs['settings'].get('rx_direct_provider_id') is None, rs.get('settings'))
c=server.db()
try:
    c.execute("UPDATE settings SET value='7' WHERE key='rx_direct_provider_id'"); c.commit()
finally:c.close()
st7,rs2=call('GET','/api/admin/rx/routing-settings',token=token)
ok('rx_direct_provider_id الرقمي يرجع int', st7==200 and rs2['settings'].get('rx_direct_provider_id')==7, rs2.get('settings'))

print('FAILS:', fails if fails else 'لا شيء')
raise SystemExit(1 if fails else 0)
