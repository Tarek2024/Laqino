import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""الروشتة في إشعار أندرويد: رقم الروشتة (oid) + oid_kind='prescription' في نفس شكل إشعارات الطلبات، عشان الضغط على الإشعار يفتح الروشتة نفسها.
إضافة فقط: بلا oid مفيش مفاتيح جديدة (باقي الإشعارات زي ما هي)، والعملاء القديمة تتجاهل المفاتيح اللي مش بتعرفها."""
import os, tempfile, threading, time, json
DB = tempfile.mktemp(suffix='.db'); UP = tempfile.mkdtemp(prefix='laqino-rxoid-')
os.environ['LAQINO_DB'] = DB; os.environ['LAQINO_UPLOADS'] = UP
import server, rx, fcm
server.init('01000000000', 'AdminPass123')
def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

# ---- 1) شكل الحمولة: رقم الروشتة + نوعه، والنص يفضل عام
msg = fcm.build_message('testtokenabcdefghijklmnopqrstuvwxyz', 'medical', 3600, '/', 124, 'prescription')['message']
ok("medical payload carries oid + oid_kind=prescription", msg['data'] == {'kind': 'medical', 'url': '/', 'oid': '124', 'oid_kind': 'prescription'})
ok("payload body stays generic (no medicine/price/customer)", msg['notification']['body'] == fcm.TEXTS['medical'] and '124' not in msg['notification']['body'])
ok("tag/collapse_key = النوع + رقم الطلب (إشعار طلب ما يستبدلش إشعار طلب تاني)", msg['android']['notification']['tag'] == 'medical124' and msg['android']['collapse_key'] == 'medical124' and msg['android']['notification']['channel_id'] == fcm.CHANNEL)

# ---- 2) بلا oid: مفيش مفاتيح جديدة (كل الإشعارات التانية زي ما هي)
plain = fcm.build_message('testtokenabcdefghijklmnopqrstuvwxyz', 'medical', 3600, '/')['message']['data']
ok("no oid passed: payload unchanged", plain == {'kind': 'medical', 'url': '/'})
ok("non-numeric oid ignored", fcm.build_message('t', 'medical', 3600, '/', 'abc', 'prescription')['message']['data'] == {'kind': 'medical', 'url': '/'})
ok("delivery/cart oid shapes unchanged", fcm.build_message('t', 'order', 60, '/', 7, 'delivery')['message']['data'] == {'kind': 'order', 'url': '/', 'oid': '7', 'oid_kind': 'delivery'}
   and fcm.build_message('t', 'order', 60, '/', 8, 'cart')['message']['data']['oid_kind'] == 'cart')

# ---- 3) rx._notify -> hook: الرقم بيوصل، والhook القديم بمَعاملين يفضل شغّال
c = server.db()
try:
    now = int(time.time()); salt = '35' * 16
    uid = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES(?,?,?,?,?,?)", ('01066668888', 'عميل', server.hp('password1', salt), salt, 'customer', now)).lastrowid
    c.execute("INSERT INTO push_subs(endpoint,user_id,created_at) VALUES(?,?,?)", ('https://fcm.googleapis.com/test-endpoint-oid', uid, now))
    c.commit()
    seen3 = []
    old = rx.push_hook; rx.push_hook = lambda user_id, kind, rx_id: seen3.append((user_id, kind, rx_id))
    try:
        rx._notify(c, uid, 'rx.quote', 'وصلك رد', 'راجع طلبك', 'medical', 124); c.commit()
    finally: rx.push_hook = old
    ok("new hook receives (user, kind, prescription_id)", seen3 == [(uid, 'rx.quote', 124)])
    seen2 = []
    old = rx.push_hook; rx.push_hook = lambda user_id, kind: seen2.append((user_id, kind))
    try:
        rx._notify(c, uid, 'rx.quote', 'وصلك رد', 'راجع طلبك', 'medical', 125); c.commit()
    finally: rx.push_hook = old
    ok("old 2-arg hook still works (backward compatible)", seen2 == [(uid, 'rx.quote')])
finally: c.close()

# ---- 4) السلسلة كاملة: _notify -> medical_push -> _push_to_users(oid=رقم الروشتة, oid_kind='prescription')
calls = []
real = server._push_to_users
server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    c = server.db()
    try: rx._notify(c, uid, 'rx.quote', 'وصلك رد', 'راجع طلبك', 'medical', 124); c.commit()
    finally: c.close()
    time.sleep(0.9)  # medical_push يوقظ في خيط بعد 0.25 ثانية
finally: server._push_to_users = real
ok("medical_push woke the device with the prescription number", calls == [([uid], {'kind': 'medical', 'target': '/', 'oid': 124, 'oid_kind': 'prescription'})])
calls.clear(); server._push_to_users = lambda cc, uids, ttl, **kw: calls.append((list(uids), kw)) or 0
try:
    server.medical_push(uid, 'rx.offer', 77); time.sleep(0.9)  # إشعار صيدلية: نفس الرقم، وجهة لوحة الصيدلية
finally: server._push_to_users = real
ok("pharmacy-side rx push carries the number and the pharmacy deep link", calls == [([uid], {'kind': 'medical', 'target': '/pharmacy.html#rx=77', 'oid': 77, 'oid_kind': 'prescription'})])  # م89: الإشعار يفتح الروشتة نفسها مش الصفحة الرئيسية
print("ALL MEDICAL PUSH OID TESTS PASSED")
