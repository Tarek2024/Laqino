import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""شاشة «المتابعة» + جرس اللوحة (طلب المالك 6 ديسمبر 2026): مصدر واحد للأحداث من الطلبات والروشتات مباشرة،
عدّاد غير مقروء واحد للجرس والشاشة، فلتر «محتاج تدخل»، حالات الصيدليات لكل روشتة، مرفقات الروشتة،
ورفض الروشتة/حذف المرفق من نفس الشاشة."""
import os,tempfile,threading,json,time,zlib,struct,base64,urllib.request,urllib.error
os.environ['LAQINO_DB']=tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS']=tempfile.mkdtemp(prefix='an-'); os.environ['LAQINO_WA_VERIFY']='0'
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
    call('POST','/register',{'phone':ph,'name':'u'+ph[-3:],'password':'password1'}); t=call('POST','/login',{'phone':ph,'password':'password1'})[1]['token']
    return t, call('GET','/me',None,t)[1]['id']
def png(w=120,h=120):
    import random
    rnd=random.Random(7)
    raw=b''.join(b'\x00'+bytes(rnd.randrange(256) for _ in range(w*3)) for _ in range(h))  # صورة كبيرة نسبيًا (مش هيترفع عليها تحذير حجم)
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    return b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b'')
at=call('POST','/login',{'phone':'01000000000','password':'AdminPass123'})[1]['token']
c=server.db(); now=int(time.time())
rid=c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('مركز','an-r','markaz',1,1)").lastrowid; c.commit()
cust,cid=user('01022220001'); ph1,pid1=user('01022220002'); ph2,pid2=user('01022220003'); stf,sid=user('01022220004')
c.execute("UPDATE users SET region_id=? WHERE id IN (?,?,?,?)",(rid,cid,pid1,pid2,sid))
c.execute("UPDATE users SET role='medical_provider' WHERE id IN (?,?)",(pid1,pid2))
# الصيدليتين هنا مجرد طرف في شاشة المتابعة: مقفولتين عن التوزيع صراحةً عشان إدخال access يدوي في التست ما يتعارضش مع التوزيع التلقائي
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,'صيدلية أ','pharmacy',?,'ش','approved',?,0)",(pid1,rid,now))
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,'صيدلية ب','pharmacy',?,'ش','approved',?,0)",(pid2,rid,now))
c.execute("UPDATE users SET role='staff' WHERE id=?",(sid,)); c.commit()

def feed(t=at): return call('GET','/admin/notifications?limit=100',None,t)[1]
r0=feed(); ok('القايمة بتبدأ فاضية', r0['total']==0 and r0['unread']==0, r0)

oid=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,status,commission,created_at,updated_at) VALUES(?,?,'أ','ب',25,'searching',0,?,?)",(cid,rid,now-1200,now-1200)).lastrowid; c.commit()
r=feed(); ok('طلب جديد → حدث واحد', r['total']==1 and r['items'][0]['kind']=='delivery' and r['items'][0]['id']==oid, r['items'])
ok('العدّاد = 1', r['unread']==1, r['unread'])
r2=feed(); ok('مفيش تكرار للحدث عند القراءة المتكررة', r2['total']==1 and r2['unread']==1, r2['total'])
ok('طلب من غير مندوب 20 دقيقة → «محتاج تدخل»', bool(r['items'][0]['needs']) and r['needs']==1, r['items'][0].get('needs'))

fid=call('POST','/files',{'data':base64.b64encode(png()).decode()},cust)[1]['id']
rx=call('POST','/medical/prescriptions',{'file_id':fid,'note':'روشتة'},cust)[1]['id']
c.execute("INSERT INTO prescription_access(prescription_id,provider_id) VALUES(?,?)",(rx,pid1)); c.execute("INSERT INTO prescription_access(prescription_id,provider_id) VALUES(?,?)",(rx,pid2))
c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,updated_at) VALUES(?,?,'available',40,?)",(rx,pid1,now)); c.commit()
r=feed(); it=[i for i in r['items'] if i['kind']=='rx'][0]
ok('روشتة جديدة → حدث واحد بس', sum(1 for i in r['items'] if i['kind']=='rx')==1 and it['id']==rx)
ok('العدّاد = 2 (طلب + روشتة)', r['unread']==2, r['unread'])
ok('الروشتة فيها الصيدليتين', {p['pharmacy'] for p in it['pharmacies']}=={'صيدلية أ','صيدلية ب'}, it['pharmacies'])
ok('اللي ردّت حالتها «رد» واللي سكتت «سكت»', any(str(p['state']).startswith('رد') for p in it['pharmacies']) and any(p['state']=='سكت' for p in it['pharmacies']), it['pharmacies'])
ok('المرفق ظاهر ومفيش تحذير', bool(it['files']) and it['files'][0]['id']==fid and not it['flag'], (it['files'], it['flag']))

# وقت الإرسال لكل صيدلية (عمود prescription_access.sent_at): موجود، بيتسجل تلقائيًا عند الإرسال، والصفوف القديمة بتاخد created_at بتاع الروشتة
ok('عمود وقت الإرسال موجود', 'sent_at' in {r[1] for r in c.execute("PRAGMA table_info(prescription_access)")})
ok('trigger وقت الإرسال موجود', bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='trigger' AND name='rx_access_sent_at'").fetchone()))
sent={r[0]:r[1] for r in c.execute("SELECT provider_id,sent_at FROM prescription_access WHERE prescription_id=?",(rx,))}
ok('وقت الإرسال اتسجل تلقائيًا لكل صيدلية', len(sent)==2 and all(v for v in sent.values()), sent)
ok('وقت الإرسال ظاهر في سطر كل صيدلية', all(p.get('sent_at') for p in it['pharmacies']), it['pharmacies'])
rx_created=c.execute("SELECT created_at FROM prescriptions WHERE id=?",(rx,)).fetchone()[0]
c.execute("UPDATE prescription_access SET sent_at=NULL WHERE prescription_id=? AND provider_id=?",(rx,pid2)); c.commit()
server.init('01000000000','AdminPass123')  # إعادة الإقلاع: الترقية بتملا الصفوف القديمة من created_at
ok('الصفوف القديمة اتظبطت على created_at بتاع الروشتة',
   c.execute("SELECT sent_at FROM prescription_access WHERE prescription_id=? AND provider_id=?",(rx,pid2)).fetchone()[0]==rx_created)

# «آخر إرسال» مش «أول إرسال»: إعادة الإرسال لنفس الصيدلية بتحدّث الوقت
ok('trigger آخر إرسال موجود', bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='trigger' AND name='rx_access_sent_at_upd'").fetchone()))
before=c.execute("SELECT sent_at FROM prescription_access WHERE prescription_id=? AND provider_id=?",(rx,pid1)).fetchone()[0]
time.sleep(1); c.execute("UPDATE prescription_access SET sent_at=sent_at WHERE prescription_id=? AND provider_id=?",(rx,pid1)); c.commit()
after=c.execute("SELECT sent_at FROM prescription_access WHERE prescription_id=? AND provider_id=?",(rx,pid1)).fetchone()[0]
ok('إعادة الإرسال بتحدّث وقت آخر إرسال', after>before, (before,after))
c.execute("UPDATE prescription_access SET sent_at=123 WHERE prescription_id=? AND provider_id=?",(rx,pid1)); c.commit()
ok('الوقت المكتوب صريحًا مش بيتلمس', c.execute("SELECT sent_at FROM prescription_access WHERE prescription_id=? AND provider_id=?",(rx,pid1)).fetchone()[0]==123)

ok('تعليم كمقروء', call('POST','/admin/notifications',{},at)[0]==200)
ok('العدّاد بقى صفر والقايمة زي ما هي', feed()['unread']==0 and feed()['total']==2, feed()['unread'])

later=int(time.time())+5; oid2=c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,status,commission,created_at,updated_at) VALUES(?,?,'أ','ب',30,'searching',0,?,?)",(cid,rid,later,later)).lastrowid; c.commit()
ok('حدث جديد بعد القراءة → العدّاد 1', feed()['unread']==1, feed()['unread'])

f2=call('POST','/files',{'data':base64.b64encode(b'%PDF-1.4 test').decode(),'name':'x.pdf'},cust)
rx2=c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'ملف','pending',?,'rx')",(cid,rid,f2[1]['id'] if f2[0]==200 else None,now+3)).lastrowid; c.commit()
it2=[i for i in feed()['items'] if i['kind']=='rx' and i['id']==rx2][0]
ok('مرفق مش صورة → مؤشر واضح', bool(it2['flag']), it2['flag'])

ok('موظف بقفل الطلبات والروشتات → مفيش أي حدث', call('POST','/admin/staff-perms/%d'%sid,{'key':'orders','mode':'read','allowed':False},at)[0]==200 and call('POST','/admin/staff-perms/%d'%sid,{'key':'rx','mode':'read','allowed':False},at)[0]==200 and feed(stf)['total']==0, feed(stf)['total'])
call('POST','/admin/staff-perms/%d'%sid,{'key':'rx','mode':'read','allowed':True},at)
r=feed(stf); ok('موظف بمنح الروشتات → روشتات بس', r['total']==sum(1 for i in r['items'] if i['kind']=='rx') and r['total']>0, r['total'])

ok('رفض الروشتة يغلقها', call('POST','/admin/prescriptions/%d/reject'%rx,{'reason':'صورة مش روشتة'},at)[0]==200 and c.execute("SELECT status FROM prescriptions WHERE id=?",(rx,)).fetchone()[0]=='closed')
ok('الرفض مسجّل في السجل', c.execute("SELECT COUNT(*) FROM audit_log WHERE action='prescription.reject' AND target=?",(str(rx),)).fetchone()[0]==1)
ok('حذف المرفق إداريًا', call('POST','/admin/files/%d/delete'%fid,{'reason':'مش صورة طبية'},at)[0]==200)
ok('المرفق اتمسح من التخزين والصف', c.execute("SELECT COUNT(*) FROM files WHERE id=?",(fid,)).fetchone()[0]==0 and c.execute("SELECT COUNT(*) FROM rx_images WHERE file_id=?",(fid,)).fetchone()[0]==0)
ok('الروشتة فضلت موجودة ومفكوكة من المرفق', c.execute("SELECT COUNT(*) FROM prescriptions WHERE id=?",(rx,)).fetchone()[0]==1 and c.execute("SELECT file_id FROM prescriptions WHERE id=?",(rx,)).fetchone()[0] is None)
# السياسة: مرفق روشتة بيتحذف ويتفك (مفيش 409) — لكن ملف مرتبط بإعلان/بطاقة/محادثة لسه محمي بـ409
_lf=c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",(cid,'keep.png','image/png',9000,now)).lastrowid
c.execute("UPDATE providers SET logo_file_id=? WHERE user_id=?",(_lf,pid1)); c.commit()
_st,_b=call('POST','/admin/files/%d/delete'%_lf,{'reason':'x'},at)
ok('ملف مرتبط فعليًا (لوجو صيدلية) لسه بيترفض 409', _st==409 and c.execute("SELECT COUNT(*) FROM files WHERE id=?",(_lf,)).fetchone()[0]==1, (_st,_b))
print('ALL PASS')
