import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""سجل الأخطاء: POST من التطبيق (بلا تسجيل، بحد معدل)، تجميع بنفس البصمة، تنقية البيانات الحساسة، وGET أدمن بفلاتر."""
import os,tempfile,threading,time,json,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='el-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server, errorlog
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(m,p,data=None,tok=None,h=None):
    hd={'Content-Type':'application/json'}; hd.update(h or {})
    if tok: hd['Authorization']='Bearer '+tok
    r=urllib.request.Request(base+p,json.dumps(data).encode() if data is not None else None,hd,method=m)
    try:
        with urllib.request.urlopen(r,timeout=8) as x: return x.status,json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code,json.loads(e.read())
        except Exception: return e.code,None
st,r=call('POST','/api/app/error',{'message':'crash in home','stack':'#0 foo\n#1 bar','screen':'home','kind':'StateError','app_version':'1.0.0+37','region_id':3})
assert st==201 and r['id'], (st,r)
st2,r2=call('POST','/api/app/error',{'message':'crash in home','stack':'#0 foo\n#1 bar','screen':'home','kind':'StateError','app_version':'1.0.0+37','region_id':3})
st3,r3=call('POST','/api/app/error',{'message':'','stack':''})
assert st3==400, (st3,r3)
tok=call('POST','/api/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
for _ in range(40):
    st4,ls=call('GET','/api/admin/errors',tok=tok)
    if ls['total']>=2: break
    time.sleep(0.05)
# السلوك الجديد (7 ديسمبر 2026): الـ400 اللي رجع من /api/app/error نفسه بيتسجل بكوده bad_request،
# فالصفوف بقت اتنين: صف التطبيق (تجميع بنفس البصمة = عدّاد 2) + صف bad_request للسيرفر.
app=[x for x in ls['items'] if x['source']=='app']
bad=[x for x in ls['items'] if x['source']=='server' and x['code']=='bad_request']
assert st4==200 and ls['total']==2 and len(app)==1 and app[0]['count']==2 and app[0]['status']=='new', (st4,ls)
assert bad and bad[0]['http_status']==400 and bad[0]['endpoint']=='/api/app/error' and bad[0]['method']=='POST', bad
assert r['id']==r2['id'], (r,r2)
# server-side record + sanitization
c=server.db()
errorlog.record(c,'server',path='/api/x',kind='ValueError',message='token eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghij phone 01012345678',stack='Traceback\n  ...',user_id=1,region_id=3)
c.commit(); row=c.execute("SELECT message FROM error_log WHERE source='server' AND kind='ValueError'").fetchone()  # الصف ده بس (سجل السيرفر بقى فيه صفوف تانية من الهوك)
assert '[token]' in row['message'] and '[phone]' in row['message'] and '01012345678' not in row['message'], row['message']
c.close()
st5,ls2=call('GET','/api/admin/errors?source=app',tok=tok); assert st5==200 and ls2['total']==1
st6,_=call('GET','/api/admin/errors')
assert st6==401, st6
_id=app[0]['id']
st7,r7=call('POST','/api/admin/errors/%d/status'%_id,{'status':'fixed'},tok=tok)
assert st7==200 and r7['status']=='fixed', (st7,r7)
st8,ls3=call('GET','/api/admin/errors?status=fixed',tok=tok)
assert st8==200 and any(x['id']==_id for x in ls3['items']), ls3
st9,_=call('POST','/api/admin/errors/%d/status'%_id,{'status':'nope'},tok=tok)
assert st9==400, st9
st10,_=call('POST','/api/admin/errors/999999/status',{'status':'seen'},tok=tok)
assert st10==404, st10
st11,_=call('POST','/api/admin/errors/%d/status'%_id,{'status':'seen'})
assert st11==401, st11
print('ALL ERROR LOG TESTS PASSED')
