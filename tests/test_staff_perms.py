import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""صلاحيات الموظفين لكل موظف: الافتراضي = الوضع الحالي، فتح/قفل تبويب (read/write) لموظف معيّن، لا يُمنح تغيير الأدوار ولا staff-perms، والتسجيل في audit."""
import os,tempfile,threading,json,time,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='sp-'); os.environ['LAQINO_WA_VERIFY']='0'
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
st1,st2,cust=user('01012345671'),user('01012345672'),user('01012345673')
id1,id2=call('GET','/me',None,st1)[1]['id'],call('GET','/me',None,st2)[1]['id']
for i in (id1,id2): assert call('POST','/admin/users/%d/role'%i,{'role':'staff'},at)[0]==200
cid=server.db().execute('SELECT MIN(id) FROM categories').fetchone()[0]
# الافتراضي كما هو
# العقد بعد إصلاح العيب: المعروض في اللوحة = المفروض على السيرفر. تبويبات STAFF_DENY مقفولة، والباقي مفتوح قراءةً وتعديلًا.
ok('default: staff denied reports/audit, allowed categories-write (matches the panel)', all(call('GET',p,None,st1)[0]==403 for p in ('/admin/reports','/admin/audit')) and call('POST','/admin/categories/%d'%cid,{'name_en':'X'},st1)[0]==200)
ok('default: staff reads errors', call('GET','/admin/errors',None,st1)[0]==200)
pm=call('GET','/me/perms',None,st1)[1]['perms']; ok('me/perms defaults', pm['reports']['read'] is False and pm['errlog']['read'] is True and pm['reports']['read_src']=='default')
ok('admin me/perms null', call('GET','/me/perms',None,at)[1]['perms'] is None)
# staff لا يدير الصلاحيات
ok('staff cannot read/write staff-perms', call('GET','/admin/staff-perms',None,st1)[0]==403 and call('POST','/admin/staff-perms/%d'%id1,{'key':'reports','mode':'read','allowed':True},st1)[0]==403 and call('GET','/admin/staff-perms',None,cust)[0]==403)
# فتح قراءة التقارير لموظف 1 فقط
ok('grant reports read to st1', call('POST','/admin/staff-perms/%d'%id1,{'key':'reports','mode':'read','allowed':True},at)[0]==200)
ok('st1 reads reports, st2 still denied', call('GET','/admin/reports',None,st1)[0]==200 and call('GET','/admin/reports',None,st2)[0]==403)
ok('me/perms reflects grant', call('GET','/me/perms',None,st1)[1]['perms']['reports']['read'] is True and call('GET','/me/perms',None,st1)[1]['perms']['reports']['read_src']=='granted')
# كتابة تصنيفات: تفتح القراءة معها، وتتسجل في audit العام
ok('grant cats write', call('POST','/admin/staff-perms/%d'%id1,{'key':'cats','mode':'write','allowed':True},at)[0]==200)
ok('lock cats write for st2', call('POST','/admin/staff-perms/%d'%id2,{'key':'cats','mode':'write','allowed':False},at)[0]==200)
ok('st1 writes category, st2 denied after the explicit lock', call('POST','/admin/categories/%d'%cid,{'name_en':'Staff Edit'},st1)[0]==200 and call('POST','/admin/categories/%d'%cid,{'name_en':'Nope'},st2)[0]==403)
def wait_rows(sql,args,pred,timeout=3.0,step=0.1):
    """السجل العام admin.http بيتكتب بعد ما الرد يتبعت للعميل (server.py:1008-1016 → staffperms.log_action)،
    فالقراءة الفورية بعد الـcall بتسبق الـINSERT على runner بطيء. بنستنى لحد 3 ثواني (كل 100ms) بنفس الشرط الصارم."""
    end=time.time()+timeout
    while True:
        rows=c.execute(sql,args).fetchall()
        if pred(rows) or time.time()>=end: return rows
        time.sleep(step)
c=server.db()
r=wait_rows("SELECT action,target,detail FROM audit_log WHERE actor_id=? AND action='admin.http'",(id1,),lambda rows: len(rows)>=1)
ok('generic audit row for staff write', len(r)>=1 and all(x['target']=='/api/admin/categories/%d'%cid for x in r) and 'Staff Edit' in r[-1]['detail'] and json.loads(r[-1]['detail'])['role']=='staff')
# قفل تبويب مفتوح افتراضيًا
ok('lock errlog read for st1', call('POST','/admin/staff-perms/%d'%id1,{'key':'errlog','mode':'read','allowed':False},at)[0]==200)
ok('st1 locked out of errors, st2 not', call('GET','/admin/errors',None,st1)[0]==403 and call('GET','/admin/errors',None,st2)[0]==200)
# الرجوع للافتراضي
ok('reset reports -> default denied', call('POST','/admin/staff-perms/%d'%id1,{'key':'reports','mode':'read','allowed':None},at)[0]==200 and call('GET','/admin/reports',None,st1)[0]==403)
# لا يُمنح تغيير الأدوار حتى مع كتابة users
call('POST','/admin/staff-perms/%d'%id1,{'key':'users','mode':'write','allowed':True},at)
ok('users write granted but role change still admin-only', call('POST','/admin/users/%d/role'%id2,{'role':'customer'},st1)[0]==403 and call('GET','/me',None,st2)[1]['role']=='staff')
# تحقق من المدخلات
ok('validation', call('POST','/admin/staff-perms/%d'%id1,{'key':'zzz','mode':'read','allowed':True},at)[0]==400 and call('POST','/admin/staff-perms/%d'%id1,{'key':'cats','mode':'x','allowed':True},at)[0]==400 and call('POST','/admin/staff-perms/%d'%id1,{'key':'cats','mode':'read','allowed':'yes'},at)[0]==400 and call('POST','/admin/staff-perms/1',{'key':'cats','mode':'read','allowed':True},at)[0]==409)
# الملخص والنشاط
sm=call('GET','/admin/staff-perms',None,at)[1]
ad={a['id']:a for a in sm['admins']}
ok('summary lists admin + both staff', {a['role'] for a in sm['admins']}=={'admin','staff'} and id1 in ad and id2 in ad and ad[id1]['granted_count']>=3 and ad[id2]['granted_count']==0)
ok('summary shows who/when granted', any(x['actor'] for x in ad[id1]['grants_log']) and ad[id1]['role_set'] and ad[id1]['last_action_at'])
ok('grants log has before/after', any('"from"' in x['detail'] and '"to"' in x['detail'] for x in ad[id1]['grants_log']))
ac=call('GET','/admin/staff-perms/%d/activity'%id1,None,at)[1]
ok('activity lists staff actions', ac['total']>=1 and 'admin.http' in ac['actions'] and all('action' in i for i in ac['items']))
ok('activity filters by action/date', call('GET','/admin/staff-perms/%d/activity?action=nope'%id1,None,at)[1]['total']==0 and call('GET','/admin/staff-perms/%d/activity?from=%d'%(id1,int(time.time())+999),None,at)[1]['total']==0 and call('GET','/admin/staff-perms/%d/activity?action=admin.http'%id1,None,at)[1]['total']>=1)
ok('role change audited with actor', c.execute("SELECT COUNT(*) FROM audit_log WHERE action='user.role' AND target=?",(str(id1),)).fetchone()[0]==1)
ok('staff.perm audited', c.execute("SELECT COUNT(*) FROM audit_log WHERE action='staff.perm' AND target=?",(str(id1),)).fetchone()[0]>=5)
ok('secrets redacted in generic log', json.dumps(__import__('staffperms').redact({'password':'abc','name_en':'x'}))=='{"password": "***", "name_en": "x"}')
print('ALL OK')
