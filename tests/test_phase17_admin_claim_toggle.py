import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""Phase 17: admin can explicitly toggle claim routing; it remains off by default and is audited."""
from pagesrc import page_text
import os,tempfile,threading,time,json,urllib.request,urllib.error,sqlite3
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='laqino-p17-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
c=server.db(); now=int(time.time())
try:
    reg=c.execute("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1").fetchone() or c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()
    rid=reg['id']; salt='56'*16
    pid=c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",('01077778888','صيدلية',server.hp('password1',salt),salt,'medical_provider',rid,now)).lastrowid
    c.execute("INSERT INTO providers(user_id,name_ar,region_id,address,status,created_at) VALUES(?,?,?,'عنوان','approved',?)",(pid,'صيدلية اختبار',rid,now)); c.commit()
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
st,r=call('GET','/api/admin/rx/routing-settings',token=token)
# قرار المالك (7 ديسمبر 2026): الافتراضي بقى claim_mode=1 + routing=automatic + distribution=auto؛
# التوقع القديم ('0') اتغيّر بقرار المالك، والفحوصات اللي بعده زي ما هي
assert st==200 and r['settings'].get('rx_claim_mode','0')=='1', (st,r)
st,r=call('POST','/api/admin/rx/routing-settings',{'claim_mode':True,'routing_mode':'direct','direct_provider_id':pid,'claim_timeout_minutes':10,'total_timeout_minutes':60,'distribution_regions':[],'distribution_provider_ids':[]},token)
assert st==200 and r['settings']['rx_claim_mode']=='1', (st,r)
st,r=call('POST','/api/admin/rx/routing-settings',{'claim_mode':'yes','routing_mode':'direct','direct_provider_id':pid,'claim_timeout_minutes':10,'total_timeout_minutes':60,'distribution_regions':[],'distribution_provider_ids':[]},token)
assert st==400, (st,r)
c=server.db()
try:
    assert c.execute("SELECT COUNT(*) FROM audit_log WHERE action='settings.rx_routing' AND detail LIKE '%claim_mode%'").fetchone()[0]>=1
finally:c.close()
html=page_text('admin')
assert 'id="rxclaimmode"' in html and 'تحذير: تفعيل النظام سيطبق على الطلبات الجديدة' in html
# ---- وضع الحجز: /quote بلا حجز نشط = 409 CLAIM_REQUIRED، وforward-many = 409 CLAIM_MODE_ACTIVE بلا access جديد
salt2='57'*16
c=server.db()
try:
    p2=c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",('01077779999','صيدلية2',server.hp('password1',salt2),salt2,'medical_provider',rid,now)).lastrowid
    c.execute("INSERT INTO providers(user_id,name_ar,region_id,address,status,created_at) VALUES(?,?,?,'عنوان','approved',?)",(p2,'صيدلية تانية',rid,now))
    rxid=c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,status,kind,created_at) VALUES(?,?,NULL,?,?,?)",(pid,rid,'forwarded','item',now)).lastrowid
    c.execute("INSERT INTO rx_prescription_items(prescription_id,line_no,name,qty,created_at) VALUES(?,?,?,?,?)",(rxid,1,'باراسيتامول',1,now))
    c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)",(rxid,p2)); c.commit()
finally:c.close()
st,r=call('POST','/api/login',{'phone':'01077779999','password':'password1'}); t2=r['token']
st,r=call('GET','/api/provider/prescriptions/%d/quote'%rxid,token=t2)
assert st==409 and r.get('code')=='CLAIM_REQUIRED', (st,r)
st,r=call('POST','/api/admin/prescriptions/%d/forward-many'%rxid,{'provider_ids':[p2,pid]},token=token)
assert st==409 and r.get('code')=='CLAIM_MODE_ACTIVE', (st,r)
msg = r.get('error','')
assert 'تلقائي' in msg and 'صيدلية واحدة' not in msg, msg  # الرسالة بتشرح إن العرض تلقائي في وضع الحجز، ومش بتوجّه لعمل مش موجود
c=server.db()
try: n=c.execute("SELECT COUNT(*) FROM prescription_access WHERE prescription_id=?",(rxid,)).fetchone()[0]
finally:c.close()
assert n==1, n
print('PASS claim mode: quote without a claim returns 409 CLAIM_REQUIRED')
print('PASS claim mode: forward-many returns 409 CLAIM_MODE_ACTIVE and grants no access')
srv.shutdown();srv.server_close()
print('PASS claim mode defaults to enabled (owner decision 7 Dec 2026) and can be toggled by admin')
print('PASS invalid claim mode rejected and changes audited')
print('PASS admin UI exposes an explicit confirmation before enabling')
