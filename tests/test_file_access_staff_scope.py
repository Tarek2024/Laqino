import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""/api/files/<id>: قراءة الموظف للصور بقت على منح الصلاحيات (staffperms) مش مفتوحة للكل.
قرار المالك 9 ديسمبر: الصلاحيات هي الحاكم — اللي المالك فتحه للموظف يفضل مفتوح (روشتات كل المناطق، بطاقات كل المناديب)،
واللي قافله هو اللي يتقفل. الأدمن/العميل/المندوب/الصيدلية سلوكهم زي ما هو بالحرف. الرفض 404 + صف audit_log بالحركة file.read_denied.
نسخة محلية: سيرفر داخل العملية + قاعدة مؤقتة + نداءات HTTP حقيقية."""
import os,sys,json,tempfile,threading,time,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='fscope-'); os.environ['LAQINO_WA_VERIFY']='0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start()
base='http://127.0.0.1:%d/api'%srv.server_address[1]
def call(m,p,d=None,t=None):
    r=urllib.request.Request(base+p,json.dumps(d).encode() if d is not None else None,{'Content-Type':'application/json',**({'Authorization':'Bearer '+t} if t else {})},method=m)
    try:
        with urllib.request.urlopen(r,timeout=8) as x: return x.status,x.read()
    except urllib.error.HTTPError as e: return e.code,e.read()
    except Exception as e: return 0,str(e).encode()
def J(s,b):
    try: return json.loads(b)
    except Exception: return None
FAILS=[]
def ok(n,c,note=''):
    print(('PASS ' if c else 'FAIL ')+n+(' :: '+str(note) if note and not c else ''),flush=True)
    if not c: FAILS.append(n)
def tok(ph,pw='password1'):
    call('POST','/register',{'phone':ph,'name':'u'+ph[-2:],'password':pw})
    return J(*call('POST','/login',{'phone':ph,'password':pw}))['token']

at=tok('01000000000','AdminPass123')
T={n:tok(ph) for n,ph in (('s_rx0','01055550001'),('s_rx1','01055550002'),('s_c0','01055550003'),('s_c1','01055550004'),
                           ('cA','01055550011'),('cB','01055550012'),('k1','01055550021'),('k2','01055550022'),
                           ('p1','01055550031'),('p2','01055550032'))}
ids={n:J(*call('GET','/me',None,t))['id'] for n,t in T.items()}
for n in ('s_rx0','s_rx1','s_c0','s_c1'):
    st,_=call('POST','/admin/users/%d/role'%ids[n],{'role':'staff'},at); assert st==200,(n,st)
c=server.db(); now=int(time.time())
for n,role in (('k1','courier'),('k2','courier'),('p1','medical_provider'),('p2','medical_provider')):  # المندوب/الصيدلية أدوار بتتحدد من مسارات تانية، هنا مباشرة زي باقي الاختبارات
    c.execute("UPDATE users SET role=? WHERE id=?",(role,ids[n]))
r1=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز الروشتة','qa-rx','markaz',1,1)").lastrowid
r2=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز تاني','qa-other','markaz',1,2)").lastrowid
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?,?,?)",(r2,ids['s_rx0'],ids['s_rx1'],ids['s_c0'],ids['s_c1']))  # الموظفين في منطقة تانية خالص
for n in ('k1','k2'):
    c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?, 'approved', ?, 1, ?)",(ids[n],r1,now))
for n,name in (('p1','صيدلية ١'),('p2','صيدلية ٢')):
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at) VALUES(?,?, 'pharmacy', ?, 'شارع', 'approved', ?)",(ids[n],name,r1,now))
def mkfile(owner,path):
    fid=c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",(owner,path,'image/png',10,now)).lastrowid
    open(os.path.join(server.UP,path),'wb').write(b'\x89PNG\r\n\x1a\nxx'); return fid
fA=mkfile(ids['cA'],'qa-a.png')            # ملف عميل A
fB=mkfile(ids['cB'],'qa-b.png')            # ملف عميل B
fRx=mkfile(ids['cA'],'qa-rx.png')          # صورة روشتة العميل A (prescriptions.file_id)
fRx2=mkfile(ids['cA'],'qa-rx2.png')        # صورة تانية لنفس الروشتة (rx_images)
fDoc=mkfile(ids['k1'],'qa-doc.png')        # بطاقة مندوب k1 (courier_documents)
fChat=mkfile(ids['cA'],'qa-chat.png')      # صورة في محادثة (تبويب «بلاغات المحادثات» مفتوح افتراضيًا)
fRxChat=mkfile(ids['cA'],'qa-rxchat.png')  # صورة روشتة اتحطت كمان في محادثة: مالكها تبويب الروشتات مش المحادثات
fList=mkfile(ids['cB'],'qa-list.png')      # صورة إعلان (تبويب «الإعلانات» مفتوح افتراضيًا)
rx1=c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,?, 'pending', ?, 'rx')",(ids['cA'],r1,fRx,'ملاحظة',now)).lastrowid
c.execute("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(?,?,2)",(rx1,fRx2))
c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)",(rx1,ids['p1']))
c.execute("INSERT INTO courier_documents(courier_id,kind,file_id,created_at) VALUES(?, 'id_front', ?, ?)",(ids['k1'],fDoc,now))
cat=c.execute("SELECT MIN(id) FROM categories").fetchone()[0]
lid=c.execute("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?, 'approved', ?)",(ids['cB'],cat,r1,'إعلان','وصف',100,now)).lastrowid
th=c.execute("INSERT INTO chat_threads(listing_id,buyer_id,seller_id,created_at,last_message_at) VALUES(?,?,?,?,?)",(lid,ids['cA'],ids['cB'],now,now)).lastrowid
c.execute("INSERT INTO chat_messages(thread_id,sender_id,body,file_id,created_at) VALUES(?,?,?,?,?)",(th,ids['cA'],'صورة',fChat,now))
c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,0,?)",(lid,fList,now))
c.execute("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(?,?,3)",(rx1,fRxChat))
c.execute("INSERT INTO chat_messages(thread_id,sender_id,body,file_id,created_at) VALUES(?,?,?,?,?)",(th,ids['cA'],'صورة الروشتة',fRxChat,now))
c.commit()
print('setup: rx=%s files a=%s b=%s rx=%s rx2=%s doc=%s chat=%s list=%s'%(rx1,fA,fB,fRx,fRx2,fDoc,fChat,fList),flush=True)

def perms(uid,key,allowed):
    return call('POST','/admin/staff-perms/%d'%uid,{'key':key,'mode':'read','allowed':allowed},at)[0]
def rd(fid,t): return call('GET','/files/%d'%fid,None,t)[0]

print('--- 1) staff بمنح الروشتات مقفول (rx read=0) ---',flush=True)
ok('lock rx read for s_rx0',perms(ids['s_rx0'],'rx',False)==200)
s=rd(fRx,T['s_rx0']); ok('staff rx read=0: صورة روشتة 403',s==403,s)
s=rd(fRx2,T['s_rx0']); ok('staff rx read=0: صورة تانية في rx_images 403',s==403,s)
s=call('GET','/admin/prescriptions',None,T['s_rx0'])[0]; ok('نفس الحساب: /admin/prescriptions 403',s==403,s)
s=rd(fDoc,T['s_rx0']); ok('staff بلا منح مناديب: بطاقة مندوب 403',s==403,s)
s=rd(fB,T['s_rx0']); ok('staff: رفع لسه ما اتربطش بأي تبويب => 403',s==403,s)
s=rd(fChat,T['s_rx0']); ok('staff: صورة محادثة 200 (تبويب المحادثات مفتوح للمالك، مفيش منع إضافي)',s==200,s)
s=rd(fList,T['s_rx0']); ok('staff: صورة إعلان 200 (تبويب الإعلانات مفتوح للمالك)',s==200,s)
s=rd(fRxChat,T['s_rx0']); ok('تسريب مقفول: صورة روشتة مرفقة كمان في محادثة 403 لموظف الروشتات مقفولة عنده',s==403,s)

print('--- 2) staff بمنح الروشتات مفتوح (rx read=1) ---',flush=True)
ok('grant rx read for s_rx1',perms(ids['s_rx1'],'rx',True)==200)
s=rd(fRx,T['s_rx1']); ok('staff rx read=1: صورة الروشتة 200',s==200,s)
s=rd(fRx2,T['s_rx1']); ok('staff rx read=1: صورة rx_images 200',s==200,s)
s=call('GET','/admin/prescriptions',None,T['s_rx1'])[0]; ok('staff rx read=1: /admin/prescriptions 200',s==200,s)
ok('روشتة من منطقة تانية: الموظف بيشوفها (مفيش فلتر منطقة)',r1!=r2 and rd(fRx,T['s_rx1'])==200)
s=rd(fRxChat,T['s_rx1']); ok('نفس الملف المرفق في محادثة: 200 لموظف عنده منح الروشتات',s==200,s)

print('--- 3) بطاقات المناديب: مقفولة افتراضيًا وتفتح بالمنح ---',flush=True)
s=rd(fDoc,T['s_c0']); ok('staff بلا couriers read: بطاقة مندوب 403',s==403,s)
ok('grant couriers read for s_c0',perms(ids['s_c0'],'couriers',True)==200)
s=rd(fDoc,T['s_c0']); ok('staff مع couriers read: بطاقة مندوب 200',s==200,s)
s=rd(fRx,T['s_c0']); ok('نفس الموظف: روشتة 200 (rx مفتوح افتراضيًا)',s==200,s)
ok('grant couriers read for s_c1',perms(ids['s_c1'],'couriers',True)==200)
ok('lock rx read for s_c1',perms(ids['s_c1'],'rx',False)==200)
s=rd(fDoc,T['s_c1']); ok('s_c1: بطاقة مندوب 200',s==200,s)
s=rd(fRx,T['s_c1']); ok('s_c1: روشتة 403 (rx مقفول له)',s==403,s)

print('--- 4) الأدمن يقرا كل حاجة ---',flush=True)
for nm,fid in (('روشتة',fRx),('صورة rx_images',fRx2),('بطاقة مندوب',fDoc),('ملف عميل',fB),('صورة محادثة',fChat)):
    s=rd(fid,at); ok('admin: %s 200'%nm,s==200,s)

print('--- 5) العميل/المندوب/الصيدلية زي ما هم ---',flush=True)
s=rd(fA,T['cA']); ok('عميل A يقرا ملفه 200',s==200,s)
s=rd(fB,T['cA']); ok('عميل A يقرا ملف عميل B 404',s==404,s)
s=rd(fRx,T['cA']); ok('عميل A يقرا صورة روشتته 200',s==200,s)
s=rd(fDoc,T['k1']); ok('مندوب k1 يقرا بطاقته 200',s==200,s)
s=rd(fRx,T['k2']); ok('مندوب k2 يقرا روشتة مش بتاعته 404',s==404,s)
s=rd(fRx,T['p1']); ok('صيدلية لها access: 200',s==200,s)
s=rd(fRx,T['p2']); ok('صيدلية بدون access: 404',s==404,s)
s=call('GET','/files/%d'%fRx)[0]; ok('من غير توكن: 401',s==401,s)

print('--- 6) المحاولات المرفوضة مسجلة في audit_log ---',flush=True)
def rows(sql,a):
    end=time.time()+3
    while True:
        r=c.execute(sql,a).fetchall()
        if r or time.time()>end: return r
        time.sleep(.05)
r=rows("SELECT detail FROM audit_log WHERE action='file.read_denied' AND actor_id=? AND target=?",(ids['s_rx0'],str(fRx)))
ok('صف file.read_denied مكتوب عند رفض صورة الروشتة',len(r)>=1,r)
ok('التفصيل فيه الدور role=staff',bool(r) and (J(0,r[0][0]) or {}).get('role')=='staff',r)
r2=rows("SELECT COUNT(*) FROM audit_log WHERE action='file.read_denied' AND actor_id=? AND target=?",(ids['s_rx0'],str(fDoc)))
ok('رفض بطاقة المندوب مسجل كمان',bool(r2) and r2[0][0]>=1,r2)
r3=rows("SELECT COUNT(*) FROM audit_log WHERE action='file.read_denied' AND actor_id=?",(ids['s_rx1'],))
ok('مفيش رفض مسجل لموظف عدّى بنجاح',bool(r3) and r3[0][0]==0,r3)
r4=rows("SELECT COUNT(*) FROM audit_log WHERE action='file.read_denied' AND actor_id=?",(ids['cA'],))
ok('رفض العميل مسجل كمان (نفس الحركة)',bool(r4) and r4[0][0]>=1,r4)

print(('FAILED: '+', '.join(FAILS)) if FAILS else 'كل اختبارات صلاحيات قراءة الملفات نجحت',flush=True)
sys.exit(1 if FAILS else 0)
