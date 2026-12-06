import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""خيار دور admin في اللوحة: ترقية/تنزيل بتأكيد كلمة مرور الأدمن الحالي، لا تغيير للنفس ولا للمندوب، وتنظيف استثناءات الموظف، وaudit."""
import os,tempfile,threading,json,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='ar-'); os.environ['LAQINO_WA_VERIFY']='0'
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
t1=user('01012345681'); u1=call('GET','/me',None,t1)[1]['id']
R=lambda uid,d,t=at: call('POST','/admin/users/%d/role'%uid,d,t)
ok('no password -> 403, role unchanged', R(u1,{'role':'admin'})[0]==403 and call('GET','/me',None,t1)[1]['role']=='customer')
ok('wrong password -> 403', R(u1,{'role':'admin','password':'nope'})[0]==403)
ok('staff first, give a grant', R(u1,{'role':'staff'})[0]==200 and call('POST','/admin/staff-perms/%d'%u1,{'key':'reports','mode':'read','allowed':True},at)[0]==200)
ok('staff cannot promote anyone', R(u1,{'role':'admin','password':'password1'},t1)[0]==403)
ok('promote with password', R(u1,{'role':'admin','password':'AdminPass123'})[0]==200 and call('GET','/me',None,t1)[1]['role']=='admin')
ok('new admin can use admin routes', call('GET','/admin/audit',None,t1)[0]==200 and call('GET','/admin/users',None,t1)[0]==200)
c=server.db()
ok('staff grants cleared on role change', c.execute('SELECT COUNT(*) FROM staff_grants WHERE user_id=?',(u1,)).fetchone()[0]==0)
ok('audit from/to', 'staff' in c.execute("SELECT detail FROM audit_log WHERE action='user.role' AND target=? ORDER BY id DESC",(str(u1),)).fetchone()[0] and '"admin"' in c.execute("SELECT detail FROM audit_log WHERE action='user.role' AND target=? ORDER BY id DESC",(str(u1),)).fetchone()[0])
ok('cannot change own role', R(1,{'role':'customer','password':'AdminPass123'})[0]==409 and R(u1,{'role':'customer','password':'password1'},t1)[0]==409)
t1=call('POST','/login',{'phone':'01012345681','password':'password1'})[1]['token']
ok('same role -> 409', R(u1,{'role':'admin','password':'AdminPass123'})[0]==409)
ok('community owner cannot be demoted (effective owner = lowest admin id, or the setting)', call('POST','/admin/community/settings',{'community_owner_user_id':u1},at)[0]==200 and R(u1,{'role':'staff','password':'AdminPass123'})[0]==409 and call('GET','/me',None,t1)[1]['role']=='admin')
ok('after owner moved, demotion allowed', call('POST','/admin/community/settings',{'community_owner_user_id':1},t1)[0]==200)
ok('demote admin needs password', R(u1,{'role':'staff'})[0]==403 and R(u1,{'role':'staff','password':'AdminPass123'})[0]==200 and call('GET','/admin/audit',None,t1)[0]==403)
ok('courier role still untouchable and courier not grantable', R(u1,{'role':'courier'})[0]==400)
ok('original admin unaffected', call('GET','/me',None,at)[1]['role']=='admin')
print('ALL OK')
