# مساعد الاختبارات: تقديم طلب مندوب مع مستندات (الاعتماد يتطلب صورتي البطاقة).
import os, base64, tempfile, server
if not os.environ.get("LAQINO_UPLOADS"): server.UP = tempfile.mkdtemp()
if not os.environ.get("LAQINO_TEST_PRESENCE"): server.PRESENCE_ENFORCED = False  # legacy tests predate heartbeat; new presence tests set LAQINO_TEST_PRESENCE=1 before importing
from imgutil import png
def apply_docs(call, token, region=3, selfie=False):
    ids = {k: call("POST", "/files", {"data": png()}, token)[1]["id"] for k in (("id_front_file_id", "id_back_file_id") + (("selfie_file_id",) if selfie else ()))}
    return call("POST", "/couriers/apply", {"region_id": region, **ids}, token)

def fare_ok(oid):
    """اختصار للاختبارات القديمة التي لا تختبر الأجرة: يعتبر العميل وافق على أجرة الطلب كي يبدأ التوصيل. مسار الاقتراح/الموافقة/الرفض الحقيقي مغطّى في test_phase25_fare.py."""
    import sqlite3; c = sqlite3.connect(os.environ["LAQINO_DB"]); c.execute("UPDATE delivery_orders SET fare_status='approved' WHERE id=?", (oid,)); c.commit(); c.close()
def server_fee(oid):
    """الأجرة المخزّنة على الطلب (لا تُعرض للعميل قبل اقتراح المندوب)."""
    import sqlite3; c = sqlite3.connect(os.environ["LAQINO_DB"]); r = c.execute("SELECT fee FROM delivery_orders WHERE id=?", (oid,)).fetchone(); c.close(); return r[0]


# مناطق مركز الرياض العشر: كانت seed ثابتًا داخل server.py، واتشالت بقرار المالك (القرى/العزب مش جزء من الكود).
# الاختبارات اللي محتاجة منطقة فرعية تحت مركز الرياض تنادي seed_zones() بنفسها — بيانات اختبار، مش بيانات سيرفر.
RIYAD_ZONES = (("fargh-kobra-koum", "فرج الكبرى / الكوم", 15, 10, 20), ("mothalath-bariya", "المثلث / البرية (عزبة البط)", 25, 20, 30),
               ("hasafa-thabet", "الحصفة / الثابت", 35, 30, 45), ("abu-mostafa", "أبو مصطفى", 40, 30, 50), ("manshaat-salama", "منشأة سلامة", 45, 35, 55),
               ("dabaa-raseef", "الضبعة / الرصيف", 50, 40, 65), ("wazaria", "الوزارية", 60, 50, 75), ("aqoula", "العاقولة", 90, 70, 115),
               ("baqloula-omran", "بقلولة / العمران", 100, 80, 125), ("majd-55", "المجد 55", 120, 95, 150))
def seed_zones():
    """ينشئ مناطق مركز الرياض العشر وأجورتها في قاعدة الاختبار (idempotent). لازم تكون بعد server.init وقبل قراءة /regions?parent_id=3."""
    import sqlite3
    c = sqlite3.connect(os.environ["LAQINO_DB"])
    mk = c.execute("SELECT id FROM regions WHERE slug='eg-kfs-riyad'").fetchone()
    if not mk:
        c.close(); raise RuntimeError("مركز الرياض (eg-kfs-riyad) مش موجود — seed_zones بعد init")
    out = {}
    for i, (slug, name, fee, lo, hi) in enumerate(RIYAD_ZONES):
        r = c.execute("SELECT id FROM regions WHERE slug=? OR (parent_id=? AND name_ar=?)", ("eg-kfs-riyad-" + slug, mk[0], name)).fetchone()
        rid = r[0] if r else c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active,sort) VALUES(?,'zone',?,?,1,?)", (mk[0], "eg-kfs-riyad-" + slug, name, i + 1)).lastrowid
        c.execute("INSERT OR IGNORE INTO region_fees(region_id,fee,min_fee,max_fee) VALUES(?,?,?,?)", (rid, fee, lo, hi))
        out[slug] = rid
    c.commit(); c.close()
    return out  # slug -> region id (الأرقام مش ثابتة: المراكز بتتزرع قبل المناطق في القاعدة الجديدة)

def legacy_zone(parent_id, slug, name, active=1, lat=None, lng=None):
    """صف منطقة قديم بمستوى zone — القرار (6 ديسمبر 2026): zone مبقاش مستوى يتعمل من الـAPI،
    والمركز آخر مستوى. الصفوف القديمة بتفضل في القاعدة وبتشتغل، فبيانات الاختبار بتزرعها مباشرة."""
    import sqlite3
    c = sqlite3.connect(os.environ["LAQINO_DB"])
    cur = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active,lat,lng) VALUES(?,'zone',?,?,?,?,?)",
                    (parent_id, slug, name, active, lat, lng))
    rid = cur.lastrowid; c.commit(); c.close(); return rid
