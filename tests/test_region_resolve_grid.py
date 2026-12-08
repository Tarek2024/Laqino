import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# -*- coding: utf-8 -*-
"""تحديد الموقع بالنقطة — شبكة كاملة على شجرة مطابقة لبرودكشن 8 ديسمبر 2026.

القرارات اللي الاختبار بيحرسها (المالك، 8 ديسمبر 2026):
1) صفر نقطة في الشبكة ترجع منطقة تجربة — ولا أي صف جوه سلسلة تجربة.
2) صفر نقطة ترجع صف الدولة «مصر».
3) مفيش نقطة في محافظة تتحوّل لمركز في محافظة تانية (المنصورة ما تبقاش «مركز بيلا»).
4) النقطة اللي محافظتها مفيهاش مركز مفعّل ترجع 'uncovered' باسم محافظتها، مش 'clear' بمنطقة غلط
   ومش كارت مسدود من غير سبب.
5) نقاط كفر الشيخ لسه بتتحوّل لمراكزها الصح (الإصلاح مش بيكسر التغطية الشغالة).

الشجرة هنا مطابقة للجرد الحقيقي على البرودكشن (20 صف مفعّل: صف دولة، 5 محافظات، 14 مركز).
"""
import os, sys, json, tempfile, sqlite3

os.environ.setdefault("LAQINO_DB", tempfile.mktemp(suffix=".db"))
os.environ.setdefault("LAQINO_UPLOADS", tempfile.mkdtemp())
os.environ["LAQINO_WA_VERIFY"] = "0"
import server  # noqa: E402
from core import region_rules  # noqa: E402

F = []


def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name, flush=True)
    if not cond:
        F.append(name)


# ---- شجرة البرودكشن (أسماء وأرقام ومستويات زي الجرد، إحداثيات المراكز الحقيقية) ----
# (id, parent, level, slug, name_ar, name_en, lat, lng)
ROWS = [
    (1, None, "country", "eg", "مصر", None, None, None),
    (2, 1, "governorate", "eg-kfs", "كفر الشيخ", None, None, None),
    (3, 2, "markaz", "eg-kfs-riyad", "مركز الرياض", None, 31.314810, 30.928087),
    (14, 2, "markaz", "eg-kfs-kafr-el-sheikh", "مركز كفر الشيخ", None, 31.11167, 30.94583),
    (15, 2, "markaz", "eg-kfs-desouk", "مركز دسوق", None, 31.14222, 30.64500),
    (16, 2, "markaz", "eg-kfs-fuwa", "مركز فوه", None, 31.20365, 30.54908),
    (17, 2, "markaz", "eg-kfs-metoubes", "مركز مطوبس", None, 31.29167, 30.52222),
    (18, 2, "markaz", "eg-kfs-burullus", "مركز البرلس (بلطيم)", None, 31.59917, 31.09167),
    (19, 2, "markaz", "eg-kfs-hamool", "مركز الحامول", None, 31.31000, 31.14222),
    (20, 2, "markaz", "eg-kfs-bella", "مركز بيلا", None, 31.17466, 31.22043),
    (21, 2, "markaz", "eg-kfs-qallin", "مركز قلين", None, 31.04639, 30.85458),
    (22, 2, "markaz", "eg-kfs-sidi-salem", "مركز سيدي سالم", None, 31.27133, 30.78617),
    (24, 1, "governorate", "eg-shr-test", "الشرقية - تجربة", "sharqia-test", None, None),
    (25, 24, "markaz", "eg-shr-zagazig-test", "الزقازيق - تجربة", "zagazig-test", 30.5877, 31.5020),
    (26, 1, "governorate", "eg-giz-test", "الجيزة - تجربة", "giza-test", None, None),
    (27, 1, "governorate", "eg-giz-ahram-test", "الهرم - تجربة", "ahram-test", None, None),
    (28, 1, "governorate", "eg-giz-october-test", "6 أكتوبر - تجربة", "october-test", None, None),
    (29, 26, "markaz", "eg-giz-dokki-test", "الدقي - تجربة", "dokki-test", 30.0381, 31.2119),
    (30, 26, "markaz", "eg-giz-faisal-test", "فيصل - تجربة", "faisal-test", 29.9930, 31.1690),
    (31, 26, "markaz", "eg-giz-hosary-test", "الحصري - تجربة", "hosary-test", 29.9560, 31.1830),
]

CITIES = [
    ("القاهرة", 30.0444, 31.2357, "eg-cai"),
    ("الجيزة", 30.0131, 31.2089, "eg-giz"),
    ("الإسكندرية", 31.2001, 29.9187, "eg-alx"),
    ("المنصورة", 31.0409, 31.3785, "eg-dak"),
    ("طلخا", 31.0553, 31.3765, "eg-dak"),
    ("بلقاس", 31.2167, 31.3667, "eg-dak"),
    ("دكرنس", 31.0833, 31.5833, "eg-dak"),
    ("شربين", 31.1917, 31.4833, "eg-dak"),
    ("أجا", 30.9500, 31.2833, "eg-dak"),
    ("المحلة الكبرى", 30.9706, 31.1669, "eg-gha"),
    ("طنطا", 30.7865, 31.0004, "eg-gha"),
    ("كفر الزيات", 30.8167, 30.8167, "eg-gha"),
    ("الزقازيق", 30.5877, 31.5020, "eg-shr"),
    ("بلبيس", 30.4167, 31.5667, "eg-shr"),
    ("العاشر من رمضان", 30.3060, 31.7440, "eg-shr"),
    ("شبين الكوم", 30.5500, 31.0000, "eg-mnf"),
    ("كفر الدوار", 31.1339, 30.1296, "eg-beh"),
    ("دمنهور", 31.0341, 30.4682, "eg-beh"),
    ("دمياط", 31.4165, 31.8133, "eg-dam"),
    ("بورسعيد", 31.2653, 32.3019, "eg-pts"),
    ("الإسماعيلية", 30.5965, 32.2715, "eg-ism"),
    ("السويس", 29.9668, 32.5498, "eg-suz"),
    ("الفيوم", 29.3084, 30.8428, "eg-fay"),
    ("بني سويف", 29.0661, 31.0994, "eg-bns"),
    ("المنيا", 28.1099, 30.7503, "eg-min"),
    ("أسيوط", 27.1809, 31.1837, "eg-asy"),
    ("سوهاج", 26.5591, 31.6957, "eg-soh"),
    ("قنا", 26.1551, 32.7160, "eg-qen"),
    ("الأقصر", 25.6872, 32.6396, "eg-lux"),
    ("أسوان", 24.0889, 32.8998, "eg-asw"),
    ("الغردقة", 27.2579, 33.8116, "eg-bah"),
    ("مرسى مطروح", 31.3543, 27.2373, "eg-mat"),
    ("العريش", 31.1316, 33.7984, "eg-nsi"),
    ("شرم الشيخ", 27.9158, 34.3300, "eg-ssi"),
    ("كفر الشيخ", 31.1117, 30.9458, "eg-kfs"),
    ("دسوق", 31.1422, 30.6450, "eg-kfs"),
    ("فوه", 31.2036, 30.5491, "eg-kfs"),
    ("مطوبس", 31.2917, 30.5222, "eg-kfs"),
    ("بلطيم", 31.5992, 31.0917, "eg-kfs"),
    ("الحامول", 31.3100, 31.1422, "eg-kfs"),
    ("بيلا", 31.1747, 31.2204, "eg-kfs"),
    ("قلين", 31.0464, 30.8546, "eg-kfs"),
    ("سيدي سالم", 31.2713, 30.7862, "eg-kfs"),
    ("الرياض (كفر الشيخ)", 31.3148, 30.9281, "eg-kfs"),
    ("بنها", 30.4667, 31.1833, "eg-kal"),
    ("شبرا الخيمة", 30.1286, 31.2422, "eg-kal"),
    ("الخارجة", 25.4514, 30.5464, "eg-wad"),
]

# ---- قاعدة الاختبار: نفس أعمدة regions الحقيقية ----
c = sqlite3.connect(":memory:")
c.row_factory = sqlite3.Row
c.execute("CREATE TABLE regions(id INTEGER PRIMARY KEY,parent_id INTEGER,level TEXT,slug TEXT,name_ar TEXT,name_en TEXT,is_active INTEGER,lat REAL,lng REAL,sort INTEGER)")
c.executemany("INSERT INTO regions(id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng,sort) VALUES(?,?,?,?,?,?,1,?,?,0)", ROWS)
c.commit()

TREE = region_rules.load_tree(c)
TEST_IDS = {r["id"] for r in TREE.values() if region_rules.is_test_region(r) or region_rules.is_test_chain(TREE, r["id"])}

# ---- 1) الشبكة: 2700 نقطة على مصر ----
N_LAT, N_LNG = 54, 50
LAT0, LAT1 = 22.0, 31.7
LNG0, LNG1 = 24.7, 36.9
points = 0
hits_test = hits_country = cross_gov = 0
states = {}
for i in range(N_LAT):
    lat = LAT0 + (LAT1 - LAT0) * i / (N_LAT - 1)
    for j in range(N_LNG):
        lng = LNG0 + (LNG1 - LNG0) * j / (N_LNG - 1)
        info = region_rules.resolve(c, lat, lng, tree=TREE)
        points += 1
        states[info["state"]] = states.get(info["state"], 0) + 1
        r = info["region"]
        if r is None:
            continue
        if int(r["id"]) in TEST_IDS or region_rules.is_test_region(r):
            hits_test += 1
        if str(r["level"]) == "country":
            hits_country += 1
        gov = region_rules.governorate_at(lat, lng)
        rgov = region_rules.governorate_slug_of(TREE, int(r["id"]))
        if gov and rgov and gov != rgov:
            cross_gov += 1

ok("الشبكة 2700 نقطة اتنفذت (%d)" % points, points == 2700)
ok("صفر نقطة رجّعت منطقة تجربة أو من سلسلة تجربة (حصل %d)" % hits_test, hits_test == 0)
ok("صفر نقطة رجّعت صف الدولة (حصل %d)" % hits_country, hits_country == 0)
ok("صفر نقطة رجّعت مركز في محافظة تانية (حصل %d)" % cross_gov, cross_gov == 0)
ok("الحالات كلها معروفة: %s" % json.dumps(states, ensure_ascii=False, sort_keys=True),
   set(states) <= {"clear", "ambiguous", "uncovered", "unspecified"})

# ---- 2) المدن الحقيقية: مفيش مدينة تروح لمنطقة تجربة، ومحافظتها صح ----
bad_city, wrong_gov, kfs_uncovered = [], [], []
for name, la, ln, exp in CITIES:
    info = region_rules.resolve(c, la, ln, tree=TREE)
    r = info["region"]
    if r is not None and (int(r["id"]) in TEST_IDS or str(r["level"]) == "country"):
        bad_city.append(name)
        continue
    if r is not None:
        rgov = region_rules.governorate_slug_of(TREE, int(r["id"]))
        if rgov != exp:
            wrong_gov.append("%s: %s != %s" % (name, rgov, exp))
    else:
        gov = info.get("governorate")
        if info["state"] != "uncovered" or not gov or gov["slug"] != exp:
            wrong_gov.append("%s: %s/%s" % (name, info["state"], (gov or {}).get("slug")))
        if exp == "eg-kfs":
            kfs_uncovered.append(name)

ok("صفر مدينة حقيقية رجّعت منطقة تجربة (المدن اللي كده: %s)" % (bad_city or "مفيش"), not bad_city)
ok("كل مدينة رجّعت محافظتها الصح (الأخطاء: %s)" % (wrong_gov or "مفيش"), not wrong_gov)
ok("مدن كفر الشيخ كلها لسه بتتحوّل لمركز مش 'uncovered' (المشكوك فيها: %s)" % (kfs_uncovered or "مفيش"), not kfs_uncovered)

# ---- 3) حالات محددة بالقيمة: القاهرة والجيزة والزقازيق كانت على «الدقي - تجربة» ----
for name, la, ln, exp in (("القاهرة", 30.0444, 31.2357, "eg-cai"), ("الجيزة", 30.0131, 31.2089, "eg-giz"),
                          ("الزقازيق", 30.5877, 31.5020, "eg-shr"), ("المنصورة", 31.0409, 31.3785, "eg-dak")):
    info = region_rules.resolve(c, la, ln, tree=TREE)
    ok("%s: uncovered في محافظة %s ومفيش منطقة" % (name, exp),
       info["region"] is None and info["state"] == "uncovered" and info["governorate"]["slug"] == exp)

# ---- 4) مركز الرياض نفسه لسه clear، ومركز كفر الشيخ بيلقط مدينته ----
info = region_rules.resolve(c, 31.3148, 30.9281, tree=TREE)
ok("مركز الرياض لسه clear على مركزه", info["state"] == "clear" and int(info["region"]["id"]) == 3)
info = region_rules.resolve(c, 31.1117, 30.9458, tree=TREE)
ok("مدينة كفر الشيخ لسه بترجع مركز كفر الشيخ", info["state"] == "clear" and info["region"]["slug"] == "eg-kfs-kafr-el-sheikh")

# ---- 5) منطقة تجربة مفعّلة بالغلط تحت محافظة حقيقية: ما تظهرش برضه ----
c.execute("INSERT INTO regions(id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng,sort) VALUES(90,2,'markaz','qa-wrong-on','منطقة غلط',NULL,1,31.05,30.95,0)")
c.commit()
TREE2 = region_rules.load_tree(c)
info = region_rules.resolve(c, 31.05, 30.95, tree=TREE2)
ok("منطقة تجربة مفعّلة جوه كفر الشيخ مش بترجع (رجّع %s)" % (info["region"]["slug"] if info["region"] else info["state"]),
   info["region"] is None or int(info["region"]["id"]) != 90)

# ---- 6) صف الدولة مستحيل يرجع حتى لو حد حطّه مركز بإحداثيات ----
c.execute("INSERT INTO regions(id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng,sort) VALUES(91,NULL,'country','eg-dup','مصر 2',NULL,1,31.20,30.90,0)")
c.commit()
TREE3 = region_rules.load_tree(c)
info = region_rules.resolve(c, 31.20, 30.90, tree=TREE3)
ok("صف دولة بإحداثيات مش بيرجع من التحديد", info["region"] is None or str(info["region"]["level"]) != "country")

c.close()

print(("FAILED: %s" % F) if F else "ALL PASSED")
sys.exit(1 if F else 0)
