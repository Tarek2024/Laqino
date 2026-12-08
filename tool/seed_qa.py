#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""بذرة QA محلية لقاعدة لاكينو الفاضية.

بتبني كل حاجة من الصفر — ممنوع أي نسخ من قاعدة إنتاج أو staging.
بتحتاج ملفات الريبو (server.py وcore/) عشان تستخدم نفس الـschema ونفس دوال
الهاش اللي السيرفر بيستخدمها، فالبيانات اللي بتتزرع بتقرا زي اللي جاية من الـAPI.

التشغيل:
    LAQINO_DB=/tmp/laqino-qa.db LAQINO_UPLOADS=/tmp/laqino-qa-uploads \\
        python3 tool/seed_qa.py

ثم:
    LAQINO_DB=/tmp/laqino-qa.db LAQINO_UPLOADS=/tmp/laqino-qa-uploads \\
        PORT=8123 python3 server.py

والتطبيق:
    flutter run --dart-define=API_BASE=http://127.0.0.1:8123

الحسابات (كلمة السر للكل: QaPass#2026 — المدير لوحده QaAdmin#2026):
    01000000000  مدير النظام
    01000000001  عميل تجريبي — منطقة 13، طلب مفتوح + مكتمل، سلة فيها صنف
                 محل + رد روشتة، إشعارين
    01000000002  عميل تاني — منطقة 13، إعلانين في السوق، إشعار واحد
                 (لعزل الإشعارات بين الحسابين)
    01000000011  مالك «zzqa shop» (مفتوح)
    01000000012  مالك «سوبر ماركت قلين» (مقفول)
    01000000013  مالك «حلويات النور» (مفتوح)
    01000000021  «صيدلية الشفاء» — صيدلية معتمدة في منطقة 13

البيانات:
    منطقة 13 «مركز قلين» مفعّلة (فرع كفر الشيخ) + عنوان توصيل
    3 محلات معتمدة بصور وأصناف وأسعار (واحد مقفول)
    صيدلية معتمدة + مخزون 3 أدوية
    إعلانين في السوق معتمدين
    طلب مفتوح + طلب مكتمل للعميل الأول
    إشعارات للعميل الأول، وإشعار للعميل التاني
"""
import os
import sys
import time
import zlib
import struct
import sqlite3
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("LAQINO_REPO") or os.path.dirname(HERE)

DB = os.environ.get("LAQINO_DB") or os.path.join(tempfile.gettempdir(), "laqino-qa.db")
UP = os.environ.get("LAQINO_UPLOADS") or os.path.join(tempfile.gettempdir(), "laqino-qa-uploads")


def _under_tmp(path):
    """هل المسار جوه مجلد الملفات المؤقتة (/tmp)؟ — حارس ضد التشغيل على قاعدة إنتاج بالغلط."""
    p = os.path.abspath(str(path or ""))
    t = os.path.abspath(tempfile.gettempdir())
    return p == t or p.startswith(t + os.sep)


# حارس أمان: السكربت بيمسح ويبني قاعدة من الصفر، فممنوع يشتغل على أي مسار برّا /tmp
# (يعني LAQINO_DB بتاع الإنتاج) إلا لو صاحبه مرّر --force صريح.
if not (_under_tmp(DB) and _under_tmp(UP)) and "--force" not in sys.argv[1:]:
    sys.stderr.write(
        "رفض: بذرة QA بتمسح وتبني قاعدة من الصفر، فممنوع تشتغل على مسار برّا /tmp.\n"
        "  LAQINO_DB=%s\n  LAQINO_UPLOADS=%s\n"
        "شغّلها على مسار جوه /tmp، أو مرّر --force لو انت متأكد إن المسار مش إنتاج.\n" % (DB, UP))
    raise SystemExit(2)
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = UP
sys.path.insert(0, REPO)

import server as srv                      # noqa: E402  (الـschema ونفس الـinit بتاع السيرفر)
from core.helpers import hp, norm_ar      # noqa: E402

PW = "QaPass#2026"
ADMIN_PHONE, ADMIN_PW = "01000000000", "QaAdmin#2026"
REGION_ID = 13
NOW = int(time.time())


# ---------------------------------------------------------------- صور صغيرة
def _png(path, w, h, rgb):
    """PNG صلب اللون من غير أي مكتبة خارجية (zlib + struct بس)."""
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9))
           + chunk(b"IEND", b""))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)
    return len(png)


def file_row(c, owner_id, name, rgb):
    rel = "qa/%s.png" % name
    size = _png(os.path.join(UP, rel), 96, 96, rgb)
    cur = c.execute(
        "INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
        (owner_id, rel, "image/png", size, NOW))
    return cur.lastrowid


def user(c, phone, name, role="customer", region_id=REGION_ID, password=PW):
    s = os.urandom(8).hex()
    cur = c.execute(
        "INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at,status)"
        " VALUES(?,?,?,?,?,?,?, 'active')",
        (phone, name, hp(password, s), s, role, region_id, NOW))
    return cur.lastrowid


def main():
    for p in (DB, DB + "-wal", DB + "-shm"):
        if os.path.exists(p):
            os.remove(p)
    os.makedirs(UP, exist_ok=True)
    print("قاعدة جديدة:", DB)

    srv.init(ADMIN_PHONE, ADMIN_PW)   # schema + شجرة كفر الشيخ + الإعدادات + المدير
    c = srv.db()

    # ---------------------------------------------------------- المنطقة 13
    c.execute(
        "INSERT OR REPLACE INTO regions(id,parent_id,level,slug,name_ar,is_active,sort,lat,lng,name_en)"
        " VALUES(?,?,?,?,?,1,99,?,?,?)",
        (REGION_ID, 2, "markaz", "eg-kfs-qalin", "مركز قلين", 31.0465, 30.8497, "Qallin"))

    # ------------------------------------------------------------- الحسابات
    c1 = user(c, "01000000001", "عميل تجريبي")
    c2 = user(c, "01000000002", "عميل تاني")
    o1 = user(c, "01000000011", "مالك zzqa shop")
    o2 = user(c, "01000000012", "مالك سوبر ماركت قلين")
    o3 = user(c, "01000000013", "مالك حلويات النور")
    ph = user(c, "01000000021", "صيدلية الشفاء")

    # -------------------------------------------------------------- المحلات
    def shop(owner, type_id, name, address, is_open, color):
        logo = file_row(c, owner, "logo-" + norm_ar(name).replace(" ", "-")[:20], color)
        cover = file_row(c, owner, "cover-" + norm_ar(name).replace(" ", "-")[:20], tuple(min(255, x + 40) for x in color))
        cur = c.execute(
            "INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,lat,lng,"
            "status,is_open,created_at,updated_at,logo_file_id,cover_file_id,delivery_enabled)"
            " VALUES(?,?,?,?,?,?,?,?,?,'approved',?,?,?,?,?,1)",
            (owner, type_id, name, norm_ar(name), address, "01000000011", REGION_ID,
             31.0465, 30.8497, is_open, NOW, NOW, logo, cover))
        return cur.lastrowid

    s1 = shop(o1, 1, "zzqa shop", "شارع الجمهورية، قلين", 1, (0xE8, 0x6A, 0x17))
    s2 = shop(o2, 2, "سوبر ماركت قلين", "ميدان الساعة، قلين", 0, (0x1F, 0x3A, 0x5F))
    s3 = shop(o3, 3, "حلويات النور", "شارع المستشفى، قلين", 1, (0x7B, 0x61, 0xC9))

    def cat(shop_id, name, sort=0):
        cur = c.execute(
            "INSERT INTO shop_categories(shop_id,name_ar,sort,is_active,created_at,updated_at)"
            " VALUES(?,?,?,1,?,?)", (shop_id, name, sort, NOW, NOW))
        return cur.lastrowid

    def item(shop_id, name, price, cat_id=None, desc=None, img_color=(0x88, 0x88, 0x88)):
        cur = c.execute(
            "INSERT INTO shop_items(shop_id,name_ar,description,price,is_available,sort,is_featured,"
            "status,created_at,updated_at,category_id)"
            " VALUES(?,?,?,?,1,0,0,'active',?,?,?)",
            (shop_id, name, desc, price, NOW, NOW, cat_id))
        iid = cur.lastrowid
        fid = file_row(c, o1, "item-%d" % iid, img_color)
        c.execute("INSERT INTO shop_item_images(item_id,file_id,position,created_at) VALUES(?,?,0,?)",
                  (iid, fid, NOW))
        return iid

    k1 = cat(s1, "وجبات")
    k2 = cat(s1, "مشروبات", 1)
    i_sand = item(s1, "سندوتش فراخ", 35, k1, "عيش بلدي + فراخ مشوية", (0xE8, 0x6A, 0x17))
    item(s1, "بيتزا مارجريتا", 80, k1, "حجم وسط", (0xD9, 0x3B, 0x2B))
    item(s1, "عصير مانجو", 25, k2, "كوباية 400 مل", (0xF2, 0xB0, 0x1E))

    k3 = cat(s2, "بقالة")
    item(s2, "مياه 1.5 لتر", 5, k3, None, (0x3F, 0x7C, 0xAC))
    item(s2, "أرز كيلو", 28, k3, None, (0x9E, 0x9E, 0x9E))
    item(s2, "زيت 1 لتر", 65, k3, None, (0xC8, 0xA2, 0x00))

    k4 = cat(s3, "حلويات شرقية")
    item(s3, "بسبوسة كيلو", 120, k4, None, (0xB5, 0x7A, 0x2B))
    item(s3, "كنافة كيلو", 150, k4, None, (0xD4, 0xA0, 0x17))

    # ------------------------------------------------------- صيدلية معتمدة
    plogo = file_row(c, ph, "pharmacy-logo", (0x00, 0xB8, 0xA9))
    c.execute(
        "INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng,"
        "distribution_enabled,logo_file_id,is_open,delivery_enabled)"
        " VALUES(?,?,'pharmacy',?,?, 'approved',?,?,?,1,?,1,1)",
        (ph, "صيدلية الشفاء", REGION_ID, "شارع الجيش، قلين", NOW, 31.0465, 30.8497, plogo))
    for nm, price, avail in (("بنادول اكسترا", 30, 1), ("اوجمنتين 1جم", 95, 1), ("فيتامين سي 1000", 60, 0)):
        c.execute(
            "INSERT OR REPLACE INTO provider_stock(provider_id,name_norm,medicine_name,available,price,confirmed_at)"
            " VALUES(?,?,?,?,?,?)", (ph, norm_ar(nm), nm, avail, price, NOW))

    # ------------------------------------------------------------- السوق
    c.execute("UPDATE categories SET is_active=1 WHERE slug='souq'")
    souq = c.execute("SELECT id FROM categories WHERE slug='souq'").fetchone()[0]
    for title, price, desc, color in (
            ("عربية للبيع بحالة ممتازة", 15000, "موديل 2018، فابريقة، 90 ألف كم", (0x44, 0x66, 0xAA)),
            ("لابتوب ديل i5", 8500, "استعمال خفيف، شنطة وشاحن", (0x33, 0x99, 0x77))):
        cur = c.execute(
            "INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,"
            "created_at,condition,negotiable,contact_mode)"
            " VALUES(?,?,?,?,?,?,'approved',?,'used',1,'chat')",
            (c2, souq, REGION_ID, title, desc, price, NOW))
        lid = cur.lastrowid
        fid = file_row(c, c2, "listing-%d" % lid, color)
        c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,0,?)",
                  (lid, fid, NOW))

    # ------------------------------------------- سلة العميل الأول + روشتة
    cur = c.execute("INSERT INTO carts(customer_id,region_id,updated_at) VALUES(?,?,?)",
                    (c1, REGION_ID, NOW))
    cart_id = cur.lastrowid
    c.execute("INSERT INTO cart_items(cart_id,kind,source_id,item_id,qty,created_at)"
              " VALUES(?,'shop',?,?,1,?)", (cart_id, s1, i_sand, NOW))

    rx_file = file_row(c, c1, "prescription-1", (0xEE, 0xEE, 0xEE))
    cur = c.execute(
        "INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind)"
        " VALUES(?,?,?,?,'forwarded',?,'rx')",
        (c1, REGION_ID, rx_file, "روشتة برد — صورة تجريبية", NOW))
    rx_id = cur.lastrowid
    c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available)"
              " VALUES(?,?,1,'بنادول اكسترا',2,30,1)", (rx_id, ph))
    c.execute("INSERT INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available)"
              " VALUES(?,?,2,'اوجمنتين 1جم',1,40,1)", (rx_id, ph))
    # رد الصيدلية المعتمد — من غير الصف ده السلة بتقول «رد الصيدلية غير ظاهر أو غير معتمد»
    c.execute("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at)"
              " VALUES(?,?, 'available',100,'رد تجريبي معتمد',?)", (rx_id, ph, NOW))
    # الاعتماد بيتكتب بتحديث منفصل: فيه trigger بيحط review='pending' على الإدخال
    c.execute("UPDATE prescription_responses SET review='approved',reviewed_at=?,reviewed_by=1"
              " WHERE prescription_id=? AND provider_id=?", (NOW, rx_id, ph))
    c.execute("INSERT INTO cart_rx_items(cart_id,prescription_id,provider_id,quoted_total,complete,created_at)"
              " VALUES(?,?,?,100,1,?)", (cart_id, rx_id, ph, NOW))

    # ------------------------------------------------------------- الطلبات
    def order(status, total, code, seq_items, stops_total):
        cur = c.execute(
            "INSERT INTO cart_orders(customer_id,region_id,dropoff_text,dropoff_lat,dropoff_lng,note,"
            "items_total,status,fee,fare_status,commission,comm_type,comm_value,delivery_code,"
            "search_started_at,created_at,updated_at)"
            " VALUES(?,?,?,?,?,?,?,?,15,'none',0,'percent',10,?,?,?,?)",
            (c1, REGION_ID, "شارع الجمهورية، قلين — عمارة 12، الدور 3", 31.0465, 30.8497,
             "من غير بصل", total, status, code, NOW, NOW, NOW))
        oid = cur.lastrowid
        c.execute(
            "INSERT INTO cart_stops(cart_order_id,seq,kind,shop_id,items_json,items_total,stop_status,created_at)"
            " VALUES(?,1,'shop',?,?,?,?,?)",
            (oid, s1, seq_items, stops_total, "picked" if status == "completed" else "accepted", NOW))
        return oid

    import json
    items_json = json.dumps([{"id": i_sand, "name": "سندوتش فراخ", "price": 35, "qty": 1}],
                            ensure_ascii=False)
    o_open = order("searching", 35, "4321", items_json, 35)
    o_done = order("completed", 80, "1234", items_json, 80)

    # ---------------------------------------------------------- الإشعارات
    c.execute("INSERT INTO notifications(user_id,kind,title,body,link,created_at) VALUES(?,?,?,?,?,?)",
              (c1, "order", "طلبك اتأكد", "طلبك #%d في الطريق" % o_open, "orders", NOW))
    c.execute("INSERT INTO notifications(user_id,kind,title,body,link,created_at) VALUES(?,?,?,?,?,?)",
              (c1, "offer", "عرض جديد", "خصم 10% على الحلويات", "market", NOW - 3600))
    c.execute("INSERT INTO notifications(user_id,kind,title,body,link,created_at) VALUES(?,?,?,?,?,?)",
              (c2, "market", "إعلانك اتنشر", "إعلانك «عربية للبيع» بقى ظاهر", "market", NOW))

    # ------------------------------------------------------------ الإعدادات
    for k, v in (("shops_enabled", "1"), ("cart_enabled", "1"), ("cart_rx_enabled", "1"),
                 ("rx_claim_mode", "1"), ("community_enabled", "0")):
        c.execute("INSERT INTO settings(key,value) VALUES(?,?)"
                  " ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, v))

    c.commit()

    # --------------------------------------------------------------- ملخص
    def n(t):
        return c.execute("SELECT COUNT(*) FROM %s" % t).fetchone()[0]

    print("المنطقة 13:", c.execute("SELECT name_ar FROM regions WHERE id=?", (REGION_ID,)).fetchone()[0])
    print("مستخدمين:", n("users"), "| محلات:", n("shops"), "| أصناف:", n("shop_items"),
          "| صيدليات:", n("providers"), "| إعلانات:", n("listings"))
    print("سلة:", n("cart_items"), "صنف +", n("cart_rx_items"), "رد روشتة | طلبات:",
          n("cart_orders"), "| إشعارات:", n("notifications"))
    print("الحساب الأساسي: 01000000001 / %s" % PW)
    print("API_BASE=http://127.0.0.1:8123")


if __name__ == "__main__":
    main()
