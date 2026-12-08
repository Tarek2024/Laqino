import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""صور الأقسام (قرار المالك 8 ديسمبر 2026): صورة + أيقونة احتياطية، حارس حذف بعدد المنتجات، ومسار صورة عام بعقد فلاتر.
كل التأكيدات بتشتغل من برّه عبر HTTP: API numbers + قراءة الملف نفسه."""
import os, sys, json, base64, zlib, struct, tempfile, threading, time, urllib.request, urllib.error
R = _R; sys.path.insert(0, R); os.chdir(R)
os.environ['LAQINO_DB'] = tempfile.mktemp(suffix='.db'); os.environ['LAQINO_UPLOADS'] = tempfile.mkdtemp(prefix='catimg-'); os.environ['LAQINO_WA_VERIFY'] = '0'
import server
from http.server import ThreadingHTTPServer
server.init('01000000000', 'AdminPass123')
srv = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:%d/api' % srv.server_address[1]
RES = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None, {'Content-Type': 'application/json', **({'Authorization': 'Bearer ' + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, x.read()
    except urllib.error.HTTPError as e: return e.code, e.read()
def J(s, b):
    try: return json.loads(b)
    except Exception: return None
def chk(n, c, extra=''):
    RES.append((n, bool(c))); print(('PASS ' if c else 'FAIL ') + n + ((' :: ' + str(extra)[:300]) if (not c and extra != '') else ''))
def tok(ph, pw='password1'):
    call('POST', '/register', {'phone': ph, 'name': 'u' + ph[-3:], 'password': pw})
    return J(*call('POST', '/login', {'phone': ph, 'password': pw}))['token']
def png(w=8, h=8):
    raw = b''.join(b'\x00' + bytes([200, 10, 10]) * w for _ in range(h))
    def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b'')
PNG = png()
c = server.db(); now = int(time.time())
def q(sql, a=()):
    r = c.execute(sql, a); c.commit(); return r
at = tok('01000000000', 'AdminPass123')
cust = tok('01099990011'); pharm = tok('01099990022')
uid = lambda t: J(*call('GET', '/me', None, t))['id']
cid_cust, cid_pharm = uid(cust), uid(pharm)
g = q("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('محافظة ص','ci-g','governorate',1,1)").lastrowid
q("UPDATE users SET region_id=? WHERE id IN (?,?)", (g, cid_cust, cid_pharm))
q("UPDATE users SET role='medical_provider' WHERE id=?", (cid_pharm,))
q("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,'صيدلية الصور','pharmacy',?,'شارع','approved',?,1)", (cid_pharm, g, now))
q("INSERT OR REPLACE INTO settings(key,value) VALUES('products_enabled','1')")
root = q("SELECT id FROM categories WHERE section='medical' AND parent_id IS NULL ORDER BY id LIMIT 1").fetchone()
if not root:
    root = (q("INSERT INTO categories(section,slug,name_ar,is_active) VALUES('medical','medical','الطبي',1)").lastrowid,)
root = root[0]
cat = q("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,'ci-skin','عناية بالبشرة',5,1)", (root, 'medical')).lastrowid
offer = q("INSERT INTO product_offers(provider_id,category_id,title,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,'كريم',50,1,'approved',?,?,?)", (cid_pharm, cat, now, now, now)).lastrowid

# ── 1) شكل /api/categories: العمود والرابط
s, b = call('GET', '/categories?all=1', None, at)
row = [x for x in (J(s, b) or []) if x.get('id') == cat]
chk('GET /api/categories يرجّع image_file_id و image_url', s == 200 and row and 'image_file_id' in row[0] and 'image_url' in row[0], (s, row))
chk('قسم بلا صورة: image_file_id = null و image_url = null', row and row[0].get('image_file_id') is None and row[0].get('image_url') is None, row)

# ── 2) رفع الصورة وربطها (أدمن فقط)
s, b = call('POST', '/files', {'data': base64.b64encode(PNG).decode()}, at)
chk('رفع صورة PNG كأدمن -> 201', s == 201, (s, b[:120]))
fid = (J(s, b) or {}).get('id')
s2, b2 = call('POST', '/files', {'data': base64.b64encode(PNG).decode()}, cust)
cfid = (J(s2, b2) or {}).get('id')
chk('عميل ما يقدرش يربط صورة بقسم -> 403', call('POST', '/admin/categories/%d' % cat, {'image_file_id': cfid}, cust)[0] == 403)
chk('أدمن يربط صورة القسم -> 200', call('POST', '/admin/categories/%d' % cat, {'image_file_id': fid}, at)[0] == 200)
s, b = call('GET', '/categories?all=1', None, at)
row = [x for x in (J(s, b) or []) if x.get('id') == cat][0]
want = '/api/medical/categories/%d/image/%d' % (cat, fid)
chk('الصورة ظاهرة في /api/categories بالرابط المتفق عليه', row.get('image_file_id') == fid and row.get('image_url') == want, row)

# ── 3) مسار الصورة العام (عقد فلاتر)
s, b = call('GET', '/medical/categories/%d/image/%d' % (cat, fid))
chk('صورة القسم عامة -> 200 وبنفس البايتات', s == 200 and b == PNG, (s, len(b)))
chk('رقم ملف غلط في المسار -> 404', call('GET', '/medical/categories/%d/image/%d' % (cat, fid + 999))[0] == 404)
chk('قسم تاني بنفس الملف -> 404', call('GET', '/medical/categories/%d/image/%d' % (root, fid))[0] == 404)
call('POST', '/admin/categories/%d' % cat, {'is_active': False}, at)
chk('قسم موقوف: الصورة 404 للعامة', call('GET', '/medical/categories/%d/image/%d' % (cat, fid))[0] == 404)
chk('قسم موقوف: الصورة 200 للأدمن (معاينة قبل التفعيل)', call('GET', '/medical/categories/%d/image/%d' % (cat, fid), None, at)[0] == 200)
call('POST', '/admin/categories/%d' % cat, {'is_active': True}, at)

# ── 4) الأيقونة slug من القايمة
chk('أيقونة slug مقبولة (medication)', call('POST', '/admin/categories/%d' % cat, {'icon': 'medication'}, at)[0] == 200)
s, b = call('GET', '/categories?all=1', None, at)
chk('الأيقونة راجعة كما هي', [x for x in (J(s, b) or []) if x.get('id') == cat][0].get('icon') == 'medication')

# ── 5) عدّ المنتجات وحارس الحذف
chk('عميل ما يقدرش يقرأ عدّ الأقسام -> 403', call('GET', '/admin/categories/counts', None, cust)[0] == 403)
s, b = call('GET', '/admin/categories/counts', None, at)
chk('عدّ المنتجات: 1 في القسم', s == 200 and str((J(s, b) or {}).get(str(cat), {}).get('products')) == '1', (s, J(s, b)))
s, b = call('POST', '/admin/categories/%d/delete' % cat, {}, at)
msg = (J(s, b) or {}).get('error', '')
chk('حذف قسم فيه منتج -> 409 والرسالة فيها العدد', s == 409 and '1' in msg, (s, msg))
chk('القسم لسه موجود بعد الرفض', q("SELECT COUNT(*) FROM categories WHERE id=?", (cat,)).fetchone()[0] == 1)
chk('المنتج لسه موجود (مفيش حذف تلقائي)', q("SELECT COUNT(*) FROM product_offers WHERE id=?", (offer,)).fetchone()[0] == 1)

# ── 6) منتج محذوف منطقيًا لسه بيمنع الحذف: صفه موجود وبيشاور على التصنيف، والرسالة بتفرّق بين الكل وغير المحذوف
q("UPDATE product_offers SET status='deleted' WHERE id=?", (offer,))
_ds, _db = call('POST', '/admin/categories/%d/delete' % cat, {}, at)
_dm = (J(_ds, _db) or {}).get('error', '')
chk('قسم فيه منتج محذوف بس -> 409 والرسالة بتقول (0 منها غير محذوف)', _ds == 409 and '0' in _dm, (_ds, _dm))
chk('القسم لسه موجود بعد الرفض التاني', q("SELECT COUNT(*) FROM categories WHERE id=?", (cat,)).fetchone()[0] == 1)

# ── 6ب) قسم جديد بصورة وبلا أي منتجات: الحذف بينجح وصورته بتتشال معه
cat3 = q("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,'ci-empty','قسم فاضي',9,1)", (root, 'medical')).lastrowid
_s, _b = call('POST', '/files', {'data': base64.b64encode(PNG).decode()}, at)
fid3 = (J(_s, _b) or {}).get('id')
call('POST', '/admin/categories/%d' % cat3, {'image_file_id': fid3}, at)
_ds, _db = call('POST', '/admin/categories/%d/delete' % cat3, {}, at)
chk('حذف قسم بلا منتجات -> 200', _ds == 200, (_ds, _db[:300]))
chk('القسم اتحذف', q("SELECT COUNT(*) FROM categories WHERE id=?", (cat3,)).fetchone()[0] == 0)
chk('ملف صورة القسم اتحذف من files', q("SELECT COUNT(*) FROM files WHERE id=?", (fid3,)).fetchone()[0] == 0)

# ── 7) أقسام الصيدلية في عقد فلاتر
try:
    cat2 = q("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active,icon,image_file_id) VALUES(?,?,'ci-vit','فيتامينات',7,1,'vitamins',?)", (root, 'medical', cfid)).lastrowid
except Exception as _e:  # على الكوميت الأب مفيش عمود صورة أصلاً
    print('SKIP insert with image_file_id:', _e); cat2 = q("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active,icon) VALUES(?,?,'ci-vit','فيتامينات',7,1,'vitamins')", (root, 'medical')).lastrowid
q("INSERT INTO product_offers(provider_id,category_id,title,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,'فيتامين سي',40,1,'approved',?,?,?)", (cid_pharm, cat2, now, now, now))
s, b = call('GET', '/medical/product-categories?region_id=%d' % g)
pc = [x for x in (J(s, b) or []) if x.get('id') == cat2]
chk('product-categories يرجّع icon و image_file_id و image_url', s == 200 and pc and pc[0].get('icon') == 'vitamins' and pc[0].get('image_file_id') == cfid and pc[0].get('image_url') == '/api/medical/categories/%d/image/%d' % (cat2, cfid), (s, pc))
s, b = call('GET', '/medical/pharmacies/%d?region_id=%d' % (cid_pharm, g))
d = J(s, b) or {}
cats = d.get('categories') or []
chk('pharmacies/<id> يرجّع categories بالاسم والأيقونة والصورة', s == 200 and any(x.get('id') == cat2 and x.get('icon') == 'vitamins' and x.get('image_file_id') == cfid and x.get('name') for x in cats), (s, cats))
chk('categories مرتبة بحقل sort', [x['id'] for x in cats] == sorted([x['id'] for x in cats], key=lambda i: q("SELECT sort FROM categories WHERE id=?", (i,)).fetchone()[0]), cats)
s, b = call('GET', '/medical/categories/%d/image/%d' % (cat2, cfid))
chk('صورة القسم الجديدة عامة -> 200', s == 200 and b == PNG, s)

ok = all(x[1] for x in RES)
print(('ALL PASSED (%d/%d)' % (sum(1 for x in RES if x[1]), len(RES))) if ok else 'FAILED: ' + str([n for n, v in RES if not v]))
sys.exit(0 if ok else 1)
