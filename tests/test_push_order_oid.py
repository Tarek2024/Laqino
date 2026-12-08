import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# إيقاظ مندوب على طلب توصيل (push_new_order) لازم يحمل رقم الطلب ونوعه في بيانات
# الإشعار (oid / oid_kind=delivery). من غيرهم التطبيق بيفتح تاب «متاح» العام بدل
# الطلب نفسه — وده مسار كل إسناد: طلب جديد، طلب متجر/مطعم، توصيل روشتة، إعادة
# إسناد، وتحرير طلب من مندوب.
import os, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
server.init("01000000000", "AdminPass123")
DB = server.DB
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

CALLS = []
COURIER_UID = 4242
# الوحدة اللي بنختبرها هي بيانات الإيقاظ نفسها، فبنثبّت مين بيتبعت له.
# التوقيع بقى push_targets(..., split=True) بيرجّع (كل المؤهلين، اللي عندهم جهاز) —
# الـstub بيرجّع نفس المندوب في القايمتين عشان جولة الإرسال تكمّل زي الإنتاج.
# ملاحظة: COURIER_UID هنا مش مستخدم حقيقي، فإدراج إشعار «طلب متاح» بيطلع
# IntegrityError(FOREIGN KEY) وبيتبلع جوه push_new_order — يعني التست ده **مش**
# بيغطي إدراج الإشعار خالص، وده مقصود: تغطيته في tests/test_order_available_notification.py.
def _push_targets(c, oid, **kw):
    return ([COURIER_UID], [COURIER_UID]) if kw.get("split") else [COURIER_UID]
server.push_targets = _push_targets
server._push_to_users = lambda c, uids, ttl, **kw: (CALLS.append(dict(uids=list(uids), ttl=ttl, **kw)) or 0)

now = int(time.time())
q("INSERT OR IGNORE INTO regions(id,parent_id,level,slug,name_ar,is_active,sort) VALUES(3,NULL,'governorate','giza-test','الجيزة',1,0)")
region_id = q("SELECT id FROM regions ORDER BY id LIMIT 1")[0][0]
admin_id = q("SELECT id FROM users ORDER BY id LIMIT 1")[0][0]
q("INSERT INTO delivery_orders(id,customer_id,region_id,pickup_text,dropoff_text,fee,status,created_at,updated_at,search_started_at) "
  "VALUES(1,?,?,'من المحل','إلى العميل',25,'searching',?,?,?)", admin_id, region_id, now, now, now)
# جولة إرسال واحدة بعد 5 ثواني (أقل قيمة مسموحة) عشان نغطي جولة التكرار كمان.
q("INSERT OR REPLACE INTO settings(key,value) VALUES('push_repeat_secs','5')")

server.push_new_order(1)
deadline = time.time() + 12
while time.time() < deadline and len(CALLS) < 2:
    time.sleep(0.2)
q("UPDATE delivery_orders SET status='assigned' WHERE id=1")  # وقف حلقة التكرار

ok("الطلب الجديد بيوقّظ مندوب واحد على الأقل", len(CALLS) >= 1)
ok("جولة التكرار كمان بتبعت إيقاظ", len(CALLS) >= 2)
ok("الإيقاظ بيروح للمندوب المستهدف", all(c["uids"] == [COURIER_UID] for c in CALLS))
ok("كل إيقاظ بيحمل رقم الطلب (oid)", all(c.get("oid") == 1 for c in CALLS))
ok("وكل إيقاظ بيحمل نوع الطلب (oid_kind=delivery)", all(c.get("oid_kind") == "delivery" for c in CALLS))
ok("نوع الإشعار نفسه لسه order", all(c.get("kind", "order") == "order" for c in CALLS))
print("ALL PUSH OID TESTS PASSED")
