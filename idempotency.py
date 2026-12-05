# لاقينو — منع تكرار مسارات الإنشاء (idempotency) لمسارات الطلبات/الفلوس.
# وحدة مستقلة: لا تستورد server.py. تُستدعى من داخل المسار قبل الإنشاء وبعده:
#
#   d = self.body()
#   ik = idem.key_of(self, d)                    # هيدر Idempotency-Key أو حقل client_token (اختياري)
#   kind, saved = idem.begin(c, u, "/api/xxx", ik)
#   if kind == "replay": return self.send(saved[0], saved[1])   # نفس الرد المحفوظ، بلا صف جديد
#   if kind == "busy":   raise E(409, "الطلب ده بيتنفذ، استنى لحظة")
#   ... إنشاء الصف كالمعتاد ...
#   idem.finish(c, u, "/api/xxx", ik, 201, body)  # حفظ الرد للتكرار الجاي
#
# غياب المفتاح = السلوك القديم بالظبط (لا فحص ولا صفوف جديدة) — إضافة فقط، صفر تغيير للعملاء الحاليين.
# المفتاح محصور على (المستخدم، المسار، المفتاح) فمفتاح عميل ما يقفلش مفتاح عميل تاني.
# الحجز المؤقت (status=0) بيتحرر بعد RESERVE_SECS لو الطلب فشل قبل الحفظ، فالعميل يقدر يعيد المحاولة.
import json, sqlite3, sys, time

RESERVE_SECS = 60
KEEP_SECS = 7 * 24 * 3600   # تنظيف اختياري للمفاتيح القديمة

TABLE = """
CREATE TABLE IF NOT EXISTS idempotency_keys(
  user_id INTEGER NOT NULL,
  path TEXT NOT NULL,
  key TEXT NOT NULL,
  status INTEGER NOT NULL DEFAULT 0,
  body TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  PRIMARY KEY(user_id, path, key));
CREATE INDEX IF NOT EXISTS ix_idem_created ON idempotency_keys(created_at);
"""


def install(c):
    c.executescript(TABLE)


def key_of(h, d, field="client_token"):
    """المفتاح: هيدر `Idempotency-Key` (الأولوية) أو حقل `client_token` في الجسم. فاضي = مفيش حماية مطلوبة."""
    k = ""
    try:
        k = (h.headers.get("Idempotency-Key") or "").strip()
    except Exception:
        k = ""
    if not k and isinstance(d, dict):
        k = str(d.get(field) or "").strip()
    return k[:96]


def begin(c, u, path, key):
    """يرجع ("new", None) أو ("replay", (status, body)) أو ("busy", None). لا يرمي."""
    if not key:
        return "new", None
    uid = int(u["id"]) if u else 0
    now = int(time.time())
    try:
        cur = c.execute("INSERT OR IGNORE INTO idempotency_keys(user_id,path,key,status,body,created_at) VALUES(?,?,?,0,'',?)",
                        (uid, path, key, now))
        c.commit()
        if cur.rowcount:
            return "new", None
        row = c.execute("SELECT status, body, created_at FROM idempotency_keys WHERE user_id=? AND path=? AND key=?",
                        (uid, path, key)).fetchone()
        if not row:
            return "new", None
        if int(row["status"] or 0) == 0:
            if now - int(row["created_at"] or 0) < RESERVE_SECS:
                return "busy", None
            # حجز قديم من طلب فشل قبل الحفظ: يتحرر ويتاخد من جديد
            c.execute("DELETE FROM idempotency_keys WHERE user_id=? AND path=? AND key=?", (uid, path, key))
            c.execute("INSERT OR IGNORE INTO idempotency_keys(user_id,path,key,status,body,created_at) VALUES(?,?,?,0,'',?)",
                      (uid, path, key, now))
            c.commit()
            return "new", None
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
            c.execute("INSERT OR REPLACE INTO idempotency_keys(user_id,path,key,status,body,created_at) VALUES(?,?,?,?,?,?)",
                      (uid, path, key, int(status), json.dumps(body, ensure_ascii=False), int(time.time())))
        c.commit()
    except sqlite3.Error as e:
        print("idempotency finish failed:", e, file=sys.stderr)


def release(c, u, path, key):
    """تحرير الحجز عند فشل الإنشاء (اختياري: الحجز بيتحرر تلقائيًا بعد RESERVE_SECS برضه)."""
    if not key:
        return
    try:
        c.execute("DELETE FROM idempotency_keys WHERE user_id=? AND path=? AND key=? AND status=0",
                  (int(u["id"]) if u else 0, path, key))
        c.commit()
    except sqlite3.Error:
        pass
