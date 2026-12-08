"""drop_file ما يمسحش ملف لسه مستخدم في مكان تاني (عيب المراجع 8 ديسمبر 2026).

سيناريو العيب: ملف مربوط بقسمين، أو ملف مربوط كلوجو محل + صورة قسم. حذف القسم أو
تغيير صورته كان بيمسح الصف والملف من القرص، فالقسم التاني يبقى فاضي واللوجو 404.

الفحص هنا على مستوى الدالة نفسها (server.drop_file) بقاعدة مؤقتة: أسرع وأدق من HTTP.
"""
import os
import sqlite3
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, R)
os.chdir(R)
os.environ.setdefault("LAQINO_DB", tempfile.mktemp(suffix=".db"))
os.environ.setdefault("LAQINO_UPLOADS", tempfile.mkdtemp(prefix="refcount-"))
import server  # noqa: E402

fails = []


def chk(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  << %r" % (extra,)))
    if not cond:
        fails.append(name)


def fresh():
    """قاعدة مؤقتة فيها الجداول اللي بتشاور على files(id) بالشكل الحقيقي."""
    d = tempfile.mkdtemp(prefix="refcount-")
    up = os.path.join(d, "uploads")
    os.makedirs(up)
    db = os.path.join(d, "t.db")
    c = sqlite3.connect(db)
    c.row_factory = sqlite3.Row
    c.executescript("""
        CREATE TABLE files(id INTEGER PRIMARY KEY, path TEXT);
        CREATE TABLE categories(id INTEGER PRIMARY KEY, name_ar TEXT, image_file_id INTEGER REFERENCES files(id));
        CREATE TABLE shops(id INTEGER PRIMARY KEY, name_ar TEXT, logo_file_id INTEGER REFERENCES files(id));
        CREATE TABLE listing_images(listing_id INTEGER, file_id INTEGER, position INTEGER);
    """)
    server.UP = up
    return c, up


def add_file(c, up, name):
    p = os.path.join(up, name)
    open(p, "wb").write(b"x")
    cur = c.execute("INSERT INTO files(path) VALUES(?)", (name,))
    return cur.lastrowid, p


# 1) ملف مربوط بقسمين: حذف قسم واحد ما يمسحش الملف، والتاني يتنفض مرجعه
c, up = fresh()
fid, disk = add_file(c, up, "a.png")
c.execute("INSERT INTO categories(name_ar,image_file_id) VALUES('قسم 1',?)", (fid,))
c.execute("INSERT INTO categories(name_ar,image_file_id) VALUES('قسم 2',?)", (fid,))
c.commit()
# المسار الحقيقي: القسم 1 بيتحذف (فمرجعه بيتفك) وبعدها drop_file على صورته.
c.execute("DELETE FROM categories WHERE name_ar='قسم 1'"); c.commit()
server.drop_file(c, fid)
chk("ملف مشترك بين قسمين: الصف لسه موجود", c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is not None)
chk("ملف مشترك بين قسمين: الملف على القرص لسه موجود", os.path.exists(disk))
chk("القسم التاني لسه شايل صورته",
    c.execute("SELECT image_file_id FROM categories WHERE name_ar='قسم 2'").fetchone()[0] == fid)

# 2) ملف مربوط كلوجو محل + صورة قسم: اللوجو يفضل شغال
c, up = fresh()
fid, disk = add_file(c, up, "logo.png")
c.execute("INSERT INTO shops(name_ar,logo_file_id) VALUES('محل',?)", (fid,))
c.execute("INSERT INTO categories(name_ar,image_file_id) VALUES('قسم',?)", (fid,))
c.commit()
c.execute("DELETE FROM categories WHERE name_ar='قسم'"); c.commit()  # القسم اتحذف، اللوجو لسه
server.drop_file(c, fid)
chk("ملف لوجو: الملف على القرص لسه موجود", os.path.exists(disk))
chk("ملف لوجو: صف الملف لسه موجود", c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is not None)
chk("ملف لوجو: اللوجو لسه بيشاور على ملف موجود",
    c.execute("SELECT logo_file_id FROM shops").fetchone()[0] == fid and os.path.exists(disk))

# 3) عمود file_id عادي (صور إعلانات) بيتحسب كمرجع كمان
c, up = fresh()
fid, disk = add_file(c, up, "l.png")
c.execute("INSERT INTO listing_images(listing_id,file_id,position) VALUES(1,?,0)", (fid,))
c.commit()
server.drop_file(c, fid)
chk("عمود file_id عادي بيتحسب مرجع", os.path.exists(disk) and c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is not None)

# 4) ملف من غير أي مرجع تاني: يتمسح من القرص والقاعدة
c, up = fresh()
fid, disk = add_file(c, up, "solo.png")
c.execute("INSERT INTO categories(name_ar,image_file_id) VALUES('قسم وحيد',?)", (fid,))
c.commit()
# المسار الحقيقي: القسم بيتحذف الأول (مرجعه بيتفك) وبعدها drop_file.
c.execute("DELETE FROM categories WHERE name_ar='قسم وحيد'")
c.execute("INSERT INTO categories(name_ar,image_file_id) VALUES('قسم فضل',NULL)")
c.commit()
server.drop_file(c, fid)
chk("ملف من غير مراجع: الصف اتمسح", c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is None)
chk("ملف من غير مراجع: القرص اتنضف", not os.path.exists(disk))
chk("القسم فضل موجود بلا صورة", c.execute("SELECT COUNT(*) FROM categories").fetchone()[0] == 1)

print("FAILED: %r" % (fails,) if fails else "ALL PASSED")
sys.exit(1 if fails else 0)
