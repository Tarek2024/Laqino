import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""إعدادات الدائرة الثلاثة في اللوحة: مدة القبول، حد إعادة توليد الكود، مالك الدائرة (نطاقات + audit + المالك admin فقط)."""
import os,tempfile,threading,json,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='cs-'); os.environ['LAQINO_WA_VERIFY']='0'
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
at=call('POST','/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
P='/admin/community/settings'
ok('accept hours valid', call('POST',P,{'community_accept_hours':48},at)[0]==200)
ok('accept hours out of range rejected', call('POST',P,{'community_accept_hours':1},at)[0]==400 and call('POST',P,{'community_accept_hours':721},at)[0]==400)
ok('code regen max valid + bounds', call('POST',P,{'community_code_regen_max':5},at)[0]==200 and call('POST',P,{'community_code_regen_max':11},at)[0]==400 and call('POST',P,{'community_code_regen_max':-1},at)[0]==400)
s=call('GET',P,None,at)[1]; s=s.get('settings',s)
ok('values persisted', str(s['community_accept_hours'])=='48' and str(s['community_code_regen_max'])=='5')
aid=call('GET','/me',None,at)[1]['id']
ok('owner must be admin', call('POST',P,{'community_owner_user_id':99999},at)[0]==400 and call('POST',P,{'community_owner_user_id':'x'},at)[0]==400)
c=server.db(); n=c.execute("SELECT COUNT(*) FROM audit_log WHERE action='community.settings.update'").fetchone()[0]
ok('audited with before/after', n>=2 and 'before' in c.execute("SELECT detail FROM audit_log WHERE action='community.settings.update' ORDER BY id DESC").fetchone()[0])
print('ALL OK')
