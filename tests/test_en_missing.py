import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""«ناقص إنجليزي»: GET /api/admin/en-missing (أدمن فقط، قراءة فقط) يجمّع الحقول العربية المكتوبة وإنجليزيها فارغ، والحفظ بالمسارات الموجودة ينقل الصف إلى المكتمل."""
import os,tempfile,threading,json,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='enm-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server, enmissing
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(m,p,data=None,tok=None):
    hd={'Content-Type':'application/json'}
    if tok: hd['Authorization']='Bearer '+tok
    r=urllib.request.Request(base+p,json.dumps(data).encode() if data is not None else None,hd,method=m)
    try:
        with urllib.request.urlopen(r,timeout=8) as x: return x.status,json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code,json.loads(e.read())
        except Exception: return e.code,None
assert call('GET','/api/admin/en-missing')[0] in (401,403)
tok=call('POST','/api/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
st,r=call('GET','/api/admin/en-missing',tok=tok)
assert st==200 and set(r['counts'])==set(enmissing.TYPES) and 'items' in r, (st,r)
c=server.db()
c.execute("UPDATE categories SET name_en=NULL WHERE id=(SELECT MIN(id) FROM categories)"); c.commit()
cid=c.execute("SELECT MIN(id) FROM categories").fetchone()[0]
before=c.execute("SELECT COUNT(*) FROM categories").fetchone()[0]
st,r=call('GET','/api/admin/en-missing?type=categories&status=missing&limit=100',tok=tok)
assert st==200 and any(i['type']=='categories' and i['id']==cid for i in r['items']) and all(i['type']=='categories' for i in r['items']), r
m0=r['counts']['categories']['missing']
it=[i for i in r['items'] if i['id']==cid][0]
assert it['fields'][0]['key']=='name_en' and it['fields'][0]['ar'] and it['fields'][0]['en']=='', it
# q filter
st,rq=call('GET','/api/admin/en-missing?type=categories&q='+urllib.request.quote(it['fields'][0]['ar']),tok=tok)
assert any(i['id']==cid for i in rq['items']), rq
st,rn=call('GET','/api/admin/en-missing?type=categories&q=zzzz-none',tok=tok); assert rn['items']==[], rn
# save via the existing route -> moves to done
st,_=call('POST','/api/admin/categories/%d'%cid,{'name_en':'QA English'},tok=tok); assert st==200,(st,_)
st,r2=call('GET','/api/admin/en-missing?type=categories&status=missing&limit=100',tok=tok)
assert not any(i['id']==cid for i in r2['items']) and r2['counts']['categories']['missing']==m0-1 and r2['counts']['categories']['done']==r['counts']['categories']['done']+1, r2['counts']
st,r3=call('GET','/api/admin/en-missing?type=categories&status=done&limit=100',tok=tok)
assert any(i['id']==cid and i['fields'][0]['en']=='QA English' for i in r3['items']), r3
# whitespace-only English counts as missing; read-only: nothing deleted
c.execute("UPDATE categories SET name_en='   ' WHERE id=?",(cid,)); c.commit()
st,r4=call('GET','/api/admin/en-missing?type=categories&limit=100',tok=tok); assert any(i['id']==cid for i in r4['items'])
assert c.execute("SELECT COUNT(*) FROM categories").fetchone()[0]==before
# limit cap + bad status falls back
st,r5=call('GET','/api/admin/en-missing?limit=100000&status=bogus',tok=tok); assert st==200 and len(r5['items'])<=100
print('ALL OK')
