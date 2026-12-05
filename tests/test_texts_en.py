import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""TEXTS_EN: نصوص الإشعارات بالإنجليزي لما العميل يطلب en (X-Lang أو prefs.lang)، والعربي محفوظ في *_ar، وأي نص مش في القاموس يرجع عربي."""
import os,tempfile,threading,time,json,urllib.request,urllib.error
DB=tempfile.mktemp(suffix='.db'); UP=tempfile.mkdtemp(prefix='tx-')
os.environ['LAQINO_DB']=DB; os.environ['LAQINO_UPLOADS']=UP
import server
from http.server import ThreadingHTTPServer
server.init('01000000000','AdminPass123')
c=server.db(); now=int(time.time())
c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(1,'test','تم قبول طلب التوصيل','الأجرة النهائية 45 ج',NULL,NULL,NULL,?)",(now,)); c.commit(); c.close()
srv=ThreadingHTTPServer(('127.0.0.1',0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start(); base='http://127.0.0.1:%d'%srv.server_address[1]
def call(p,hdrs=None,data=None):
    h={'Content-Type':'application/json'}; h.update(hdrs or {})
    r=urllib.request.Request(base+p,json.dumps(data).encode() if data else None,h,method='POST' if data else 'GET')
    with urllib.request.urlopen(r,timeout=8) as x: return json.loads(x.read())
tok=call('/api/login',data={'phone':'01000000000','password':'AdminPass123'})['token']
ar=call('/api/notifications',{'Authorization':'Bearer '+tok})
en=call('/api/notifications',{'Authorization':'Bearer '+tok,'X-Lang':'en'})
assert ar['items'][0]['title']=='تم قبول طلب التوصيل' and 'title_ar' not in ar['items'][0], ar['items'][0]
assert en['items'][0]['title']=='Your delivery request was accepted', en['items'][0]
assert en['items'][0]['body']=='Final fare: 45 EGP', en['items'][0]
assert en['items'][0]['title_ar']=='تم قبول طلب التوصيل', en['items'][0]
c=server.db(); c.execute("INSERT INTO notifications(user_id,kind,title,body,created_at) VALUES(1,'test','نص غير مترجم',NULL,?)",(now,)); c.commit(); c.close()
en2=call('/api/notifications',{'Authorization':'Bearer '+tok,'X-Lang':'en'})
row=[x for x in en2['items'] if x['title']=='نص غير مترجم']
assert row, en2['items'][:2]
print('ALL TEXTS_EN TESTS PASSED')
