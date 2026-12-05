# لاقينو — منع تكرار مسارات الإنشاء (idempotency) لمسارات الطلبات/الفلوس.
# وحدة مستقلة: لا تستورد server.py. تُستدعى من داخل المسار قبل الإنشاء وبعده:
#
#   d = self.body()
#   ik, src = idem.key_of(self, d)                     # هيدر Idempotency-Key أو حقل client_token (اختياري)
#   if ik and len(ik) < idem.MIN_KEY: raise E(400, ...) # الحد الأدنى على الأسطح الجديدة فقط
#   bh = idem.body_hash(d)
#   kind, saved = idem.begin(c, u, "/api/xxx", ik, bh)
#   if kind == "replay":   return self.send(saved[0], saved[1])   # نفس الرد المحفوظ، بلا صف جديد
#   if kind == "busy":     raise E(409, "الطلب ده بيتنفذ، استنى لحظة")
#   if kind == "mismatch": raise E(422, "نفس المفتاح بجسم مختلف")
#   try:
#       ... إنشاء الصف كالمعتاد ...
#       idem.finish(c, u, "/api/xxx", ik, 201, body)
#   except Exception:
#       idem.release(c, u, "/api/xxx", ik)   # أي رفض بعد begin يحرر الحجز فورًا (مش يستنى 60 ثانية)
#       raise
#
# غياب المفتاح = السلوك القديم بالظبط (لا فحص ولا صفوف جديدة) — إضافة فقط، صفر تغيير للعملاء الحاليين.
# المفتاح محصور على (المستخدم، المسار، المفتاح) فمفتاح عميل ما يقفلش مفتاح عميل تاني.
# نفس المفتاح بجسم مختلف = 422 (المفتاح مربوط ببصمة الجسم)، فالرد القديم ما يتقالش لطلب تاني.
import hashlib, json, sqlite3, sys, time

RESERVE_SECS = 60
MIN_KEY = 8                 # الحد الأدنى على هيدر Idempotency-Key وحقل client_token (الأسطح الجديدة)
KEEP_SECS = 7 * 24 * 3600   # تنظيف اختياري للمفاتيح القديمة

TABLE = """
CREATE TABLE IF NOT EXISTS idempotency_keys(
  user_id INTEGER NOT NULL,
  path TEXT NOT NULL,
  key TEXT NOT NULL,
  status INTEGER NOT NULL DEFAULT 0,
  body TEXT NOT NULL DEFAULT '',
  body_hash TEXT,
  created_at INTEGER NOT NULL,
  PRIMARY KEY(user_id, path, key));
CREATE INDEX IF NOT EXISTS ix_idem_created ON idempotency_keys(created_at);
"""


def install(c):
    c.executescript(TABLE)
    # ترقية قاعدة قديمة: CREATE TABLE IF NOT EXISTS ما بيضيفش عمود لجدول موجود، فلازم ALTER صريح (idempotent).
    if "body_hash" not in {r[1] for r in c.execute("PRAGMA table_info(idempotency_keys)")}:
        c.execute("ALTER TABLE idempotency_keys ADD COLUMN body_hash TEXT")
    c.commit()


def body_hash(d):
    """بصمة محتوى الطلب: نفس المفتاح بجسم مختلف يترفض بدل ما يرجّع رد طلب تاني."""
    try:
        raw = json.dumps(d if isinstance(d, (dict, list)) else {}, sort_keys=True, ensure_ascii=False, default=str)
    except Exception:
        raw = str(d)
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def key_of(h, d, field="client_token"):
    """يرجع (key, source): source = 'header' أو 'body' أو None. الهيدر له الأولوية."""
    k = ""
    try:
        k = (h.headers.get("Idempotency-Key") or "").strip()
    except Exception:
        k = ""
    if k:
        return k[:96], "header"
    if isinstance(d, dict):
        k = str(d.get(field) or "").strip()
        if k:
            return k[:96], "body"
    return "", None


def begin(c, u, path, key, bh=None):
    """يرجع ("new", None) أو ("replay", (status, body)) أو ("busy", None) أو ("mismatch", None). لا يرمي."""
    if not key:
        return "new", None
    uid = int(u["id"]) if u else 0
    now = int(time.time())
    try:
        cur = c.execute("INSERT OR IGNORE INTO idempotency_keys(user_id,path,key,status,body,body_hash,created_at) VALUES(?,?,?,0,'',?,?)",
                        (uid, path, key, bh, now))
        c.commit()
        if cur.rowcount:
            return "new", None
        row = c.execute("SELECT status, body, body_hash, created_at FROM idempotency_keys WHERE user_id=? AND path=? AND key=?",
                        (uid, path, key)).fetchone()
        if not row:
            return "new", None
        if int(row["status"] or 0) == 0:
            if now - int(row["created_at"] or 0) < RESERVE_SECS:
                return "busy", None
            # حجز قديم من طلب فشل قبل الحفظ (أو من نسخة قبل release): يتحرر ويتاخد من جديد
            c.execute("DELETE FROM idempotency_keys WHERE user_id=? AND path=? AND key=?", (uid, path, key))
            c.execute("INSERT OR IGNORE INTO idempotency_keys(user_id,path,key,status,body,body_hash,created_at) VALUES(?,?,?,0,'',?,?)",
                      (uid, path, key, bh, now))
            c.commit()
            return "new", None
        stored = row["body_hash"]
        if stored and bh and stored != bh:
            return "mismatch", None   # نفس المفتاح بجسم مختلف: مش هنرجع رد طلب تاني
        try:
            return "replay", (int(row["status"]), json.loads(row["body"]))
        except Exception:
            return "new", None
    except sqlite3.Error as e:
        print("idempotency begin failed:", e, file=sys.stderr)
        return "new", None


def finish(c, u, path, key, status, body):
    """يحفظ الرد بعد الإنشاء. فشل الحفظ ما يكسرش الرد أبدًا."""
    if not key:
        return
    uid = int(u["id"]) if u else 0
    try:
        c.execute("UPDATE idempotency_keys SET status=?, body=?, created_at=? WHERE user_id=? AND path=? AND key=?",
                  (int(status), json.dumps(body, ensure_ascii=False), int(time.time()), uid, path, key))
        if not c.total_changes:
            c.execute("INSERT OR REPLACE INTO idempotency_keys(user_id,path,key,status,body,body_hash,created_at) VALUES(?,?,?,?,?,?,?)",
                      (uid, path, key, int(status), json.dumps(body, ensure_ascii=False), None, int(time.time())))
        c.commit()
    except sqlite3.Error as e:
        print("idempotency finish failed:", e, file=sys.stderr)


def release(c, u, path, key):
    """تحرير الحجز عند أي رفض بعد begin (فالمندوب يصحح ويعيد فورًا بدل ما يشوف 409 مضللة)."""
    if not key:
        return
    try:
        c.rollback()   # معاملة فاشلة/مفتوحة ما تمنعش الحذف
    except Exception:
        pass
    try:
        c.execute("DELETE FROM idempotency_keys WHERE user_id=? AND path=? AND key=? AND status=0",
                  (int(u["id"]) if u else 0, path, key))
        c.commit()
    except sqlite3.Error as e:
        print("idempotency release failed:", e, file=sys.stderr)
