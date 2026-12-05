# لاقينو — «إشعار عرض»: بث إشعارات من الإدارة لكل المستخدمين (أدمن فقط، الموظف ممنوع).
# وحدة مستقلة بنمط cart.py/notif.py: لا تستورد server.py، وبتُربط بـbind() من server.init().
#
#   GET  /api/admin/push/broadcast/audience        عدد المستلمين والأجهزة (تأكيد قبل الإرسال)
#   POST /api/admin/push/broadcast                 إنشاء بث (client_token يمنع التكرار، confirm=true إجباري)
#   GET  /api/admin/push/broadcasts?limit=&before_id=   سجل البث (الأحدث أولًا)
#   GET  /api/admin/push/broadcasts/<id>           صف واحد
#   GET  /api/push/broadcast/<id>/image            صورة الإشعار (عام: الجهاز بينزّلها بلا توكن)
#
# التنفيذ: الصف يتسجل ويرجع الرد فورًا، والبث (صندوق إشعارات + FCM + Web Push) يمشي في خيط خلفي على دفعات.
# الصف اللي كان «sending» وقت وقوع السيرفر يتحول partial/failed في install() عند الإقلاع.
import os, sys, threading, time

_H = {}
SYNC = False            # للاختبارات: نفّذ البث في نفس الطلب بدل خيط خلفي (تجنب السباق)
WINDOW_SECS = 600       # بث تاني خلال 10 دقايق ممنوع (ثابت قابل للضبط)
DAILY_MAX = 5           # أقصى 5 بث في أي 24 ساعة (ثابت قابل للضبط)
IMAGE_MAX = 1024 * 1024  # 1 ميجا زي حد الواجهة
BATCH = 200
IMAGE_MIMES = ("image/jpeg", "image/png")

TABLE = """
CREATE TABLE IF NOT EXISTS push_broadcasts(
  id INTEGER PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  image_file_id INTEGER,
  destination_type TEXT NOT NULL DEFAULT 'none',
  destination_value TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'queued',
  recipients INTEGER NOT NULL DEFAULT 0,
  sent INTEGER NOT NULL DEFAULT 0,
  failed INTEGER NOT NULL DEFAULT 0,
  client_token TEXT NOT NULL UNIQUE,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at INTEGER NOT NULL,
  finished_at INTEGER);
CREATE INDEX IF NOT EXISTS ix_push_broadcasts_created ON push_broadcasts(created_at);
"""


def bind(db, audit, fcm_send_custom, push_send, vapid_keys, screens, market, up):
    """يُستدعى من server.init: كل ما تحتاجه الوحدة من server.py يوصلها هنا (بلا import دائري)."""
    _H.update(db=db, audit=audit, fcm_send_custom=fcm_send_custom, push_send=push_send,
              vapid_keys=vapid_keys, screens=screens, market=market, up=up)


def install(c):
    c.executescript(TABLE)
    # صف اتقطع في نص الإرسال (السيرفر وقع أو اتعمله restart): يتحوّل partial/failed عند الإقلاع
    # بدل ما يفضل «sending» للأبد فيمنع كل بث جديد (فحص البث الشغال بيدور على queued/sending).
    c.execute("UPDATE push_broadcasts SET status=CASE WHEN sent>0 THEN 'partial' ELSE 'failed' END, "
              "finished_at=COALESCE(finished_at, CAST(strftime('%s','now') AS INTEGER)) "
              "WHERE status IN ('queued','sending')")
    c.commit()


def _href(dtype, dval):
    if dtype == "screen":
        return (_H["screens"].get(dval) or {}).get("href", "") or ""
    if dtype == "listing":
        try:
            return "/market.html#/l/%d" % int(dval)
        except (TypeError, ValueError):
            return ""
    return ""


def _targets(c):
    """الحسابات المستهدفة: كل المستخدمين غير المحذوفين (users.deleted_at لو العمود موجود)."""
    cols = {r[1] for r in c.execute("PRAGMA table_info(users)")}
    where = "WHERE deleted_at IS NULL" if "deleted_at" in cols else ""
    return [r[0] for r in c.execute("SELECT id FROM users " + where + " ORDER BY id")]


def _devices(c, uids):
    """عدد الأجهزة: توكنات FCM (الموديلين بلا تكرار) + اشتراكات Web Push لهؤلاء المستخدمين."""
    if not uids:
        return 0
    q = ",".join("?" * len(uids))
    toks = set()
    for tb in ("fcm_tokens", "fcm_tokens_user"):
        try:
            toks.update(r[0] for r in c.execute("SELECT token FROM %s WHERE user_id IN (%s)" % (tb, q), tuple(uids)))
        except Exception:
            pass
    subs = c.execute("SELECT COUNT(*) FROM push_subs WHERE user_id IN (%s)" % q, tuple(uids)).fetchone()[0]
    return len(toks) + int(subs or 0)


def _item(row):
    return {"id": row["id"], "title": row["title"], "body": row["body"],
            "image_url": ("/api/push/broadcast/%d/image" % row["id"]) if row["image_file_id"] else None,
            "destination_type": row["destination_type"], "destination_value": row["destination_value"],
            "status": row["status"], "created_at": row["created_at"], "finished_at": row["finished_at"],
            "created_by": row["created_by"], "created_by_name": row["created_by_name"] if "created_by_name" in row.keys() else None,
            "recipients": row["recipients"], "sent": row["sent"], "failed": row["failed"]}


def _run(bid):
    """البث الفعلي في خيط خلفي: صندوق إشعارات لكل مستخدم، ثم FCM وWeb Push على دفعات، ثم العدادات والحالة النهائية."""
    c = None
    try:
        c = _H["db"]()
        row = c.execute("SELECT * FROM push_broadcasts WHERE id=?", (bid,)).fetchone()
        if not row:
            return
        c.execute("UPDATE push_broadcasts SET status='sending' WHERE id=?", (bid,))
        c.commit()
        href = _href(row["destination_type"], row["destination_value"])
        image_url = ("/api/push/broadcast/%d/image" % bid) if row["image_file_id"] else None
        uids = _targets(c)
        # 1) صندوق الإشعارات: صف لكل مستخدم مستهدف، بفحص وجود مسبق (notifications ملهاش UNIQUE على (user,ref))
        for i in range(0, len(uids), BATCH):
            for uid in uids[i:i + BATCH]:
                if c.execute("SELECT 1 FROM notifications WHERE user_id=? AND ref_type='broadcast' AND ref_id=?", (uid, bid)).fetchone():
                    continue
                c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                          (uid, "broadcast", row["title"], row["body"], href or None, "broadcast", bid, int(time.time())))
            c.commit()
        # 2) الأجهزة: FCM بالنص والصورة، وWeb Push بلا payload (المتصفح يعرض النص العام)
        sent = failed = 0
        for i in range(0, len(uids), BATCH):
            chunk = uids[i:i + BATCH]
            try:
                s, f = _H["fcm_send_custom"](c, chunk, 86400, row["title"], row["body"], image_url, href or None, bid)
            except Exception as e:
                s, f = 0, 0
                print("broadcast fcm batch failed:", repr(e), file=sys.stderr)
            sent += int(s or 0); failed += int(f or 0)
            try:
                priv, pub = _H["vapid_keys"](c)
                eps = [r[0] for r in c.execute("SELECT endpoint FROM push_subs WHERE user_id IN (%s)" % ",".join("?" * len(chunk)), tuple(chunk))]
                for ep in eps:
                    st = _H["push_send"](ep, priv, pub, 86400)
                    if st in (404, 410):
                        c.execute("DELETE FROM push_subs WHERE endpoint=?", (ep,))  # اشتراك ميت: تنضيف
                        failed += 1
                    elif 200 <= st < 300:
                        sent += 1
                    else:
                        failed += 1
            except Exception as e:
                print("broadcast web push failed:", repr(e), file=sys.stderr)
            c.execute("UPDATE push_broadcasts SET sent=?, failed=? WHERE id=?", (sent, failed, bid))
            c.commit()
        # 3) الحالة النهائية: ولا واحد نجح ومعانا مستهدفين = failed؛ مفيش فشل = sent؛ غير كده partial
        status = "failed" if (sent == 0 and row["recipients"] > 0) else ("sent" if failed == 0 else "partial")
        c.execute("UPDATE push_broadcasts SET status=?, finished_at=? WHERE id=?", (status, int(time.time()), bid))
        c.commit()
    except Exception as e:
        print("broadcast run failed:", repr(e), file=sys.stderr)
        try:
            if c:
                c.execute("UPDATE push_broadcasts SET status='failed', finished_at=? WHERE id=? AND status IN ('queued','sending')",
                          (int(time.time()), bid)); c.commit()
        except Exception:
            pass
    finally:
        try:
            if c: c.close()
        except Exception:
            pass


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if not (path.startswith("/api/admin/push/broadcast") or path.startswith("/api/push/broadcast/")):
        return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]

    # صورة الإشعار: عام بلا توكن (الجهاز بينزّلها من غير Authorization)، وبتخدم صور صفوف البث بس.
    import re as _re
    m = _re.fullmatch(r"/api/push/broadcast/(\d+)/image", path)
    if m:
        if method != "GET":
            return err(404, "غير موجود")
        row = c.execute("SELECT f.path,f.mime FROM push_broadcasts b JOIN files f ON f.id=b.image_file_id WHERE b.id=?", (int(m[1]),)).fetchone()
        if not row:
            return err(404, "غير موجود")
        try:
            raw = open(os.path.join(_H["up"], row["path"]), "rb").read()
        except OSError:
            return err(404, "غير موجود")
        h.send(200, None, row["mime"], raw, {"Cache-Control": "public, max-age=86400"})
        return True

    if path.startswith("/api/push/broadcast"):
        return False  # مسارات غير معروفة تحت /api/push/... تسيبها لبقية السلسلة

    # من هنا: مسارات الأدمن فقط
    if not u:
        return err(401, "سجّل الدخول أولًا")
    if u["role"] != "admin":
        return err(403, "غير مسموح")

    if path == "/api/admin/push/broadcast/audience":
        if method != "GET":
            return err(404, "غير موجود")
        uids = _targets(c)
        h.send(200, {"users": len(uids), "devices": _devices(c, uids)})
        return True

    if path == "/api/admin/push/broadcasts":
        if method != "GET":
            return err(404, "غير موجود")
        try:
            limit = int((q.get("limit", ["30"])[0] or 30))
        except (TypeError, ValueError):
            limit = 30
        limit = max(1, min(limit, 100))
        before = (q.get("before_id", [""])[0] or "").strip()
        args = ()
        where = ""
        if before:
            if not before.isdigit():
                return err(400, "before_id غير صالح")
            where = " WHERE b.id < ?"
            args = (int(before),)
        rows = c.execute("SELECT b.*, u.name AS created_by_name FROM push_broadcasts b LEFT JOIN users u ON u.id=b.created_by"
                         + where + " ORDER BY b.id DESC LIMIT ?", args + (limit + 1,)).fetchall()
        items = [_item(r) for r in rows[:limit]]
        nxt = items[-1]["id"] if len(rows) > limit else None
        h.send(200, {"items": items, "next_before_id": nxt})
        return True

    m = _re.fullmatch(r"/api/admin/push/broadcasts/(\d+)", path)
    if m:
        if method != "GET":
            return err(404, "غير موجود")
        row = c.execute("SELECT b.*, u.name AS created_by_name FROM push_broadcasts b LEFT JOIN users u ON u.id=b.created_by WHERE b.id=?", (int(m[1]),)).fetchone()
        if not row:
            return err(404, "غير موجود")
        h.send(200, _item(row))
        return True

    if path != "/api/admin/push/broadcast":
        return err(404, "غير موجود")
    if method != "POST":
        return err(404, "غير موجود")

    d = h.body()
    title = str(d.get("title") or "").strip()
    body = str(d.get("body") or "").strip()
    if not 2 <= len(title) <= 65:
        return err(400, "العنوان مطلوب من 2 إلى 65 حرفًا")
    if not 2 <= len(body) <= 240:
        return err(400, "النص مطلوب من 2 إلى 240 حرفًا")
    if d.get("confirm") is not True:
        return err(400, "أكّد الإرسال (confirm=true)")
    token = str(d.get("client_token") or "").strip()
    if not 8 <= len(token) <= 64:
        return err(400, "client_token مطلوب من 8 إلى 64 حرفًا")
    dtype = str(d.get("destination_type") or "none").strip()
    dval = str(d.get("destination_value") or "").strip()
    if dtype not in ("none", "screen", "listing"):
        return err(400, "وجهة الفتح غير صالحة")
    if dtype == "none":
        dval = ""
    elif dtype == "screen":
        if dval not in _H["screens"]:
            return err(400, "الشاشة المطلوبة غير متاحة")
    else:
        if not dval.isdigit() or int(dval) < 1:
            return err(400, "رقم إعلان السوق غير صالح")
        dval = str(int(dval))
        lst = c.execute("SELECT id,category_id,status FROM listings WHERE id=?", (int(dval),)).fetchone()
        if not lst or lst["status"] != "approved" or not _H["market"].is_visible_category(c, lst["category_id"]):
            return err(400, "الإعلان غير منشور أو غير متاح في السوق")
    image_id = d.get("image_file_id")
    if image_id in (None, "", 0, "0"):
        image_id = None
    else:
        try:
            image_id = int(image_id)
        except (TypeError, ValueError):
            return err(400, "الصورة غير صالحة")
        f = c.execute("SELECT id,mime,size FROM files WHERE id=? AND owner_id=?", (image_id, u["id"])).fetchone()
        if not f or f["mime"] not in IMAGE_MIMES:
            return err(400, "ارفع صورة JPG أو PNG من حساب الإدارة أولًا")
        if int(f["size"] or 0) > IMAGE_MAX:
            return err(400, "حجم الصورة أكبر من 1 ميجا")

    # نفس التوكن = نفس البث (إعادة إرسال من الواجهة بعد انقطاع الشبكة لا تبعت مرتين)
    dup = c.execute("SELECT * FROM push_broadcasts WHERE client_token=?", (token,)).fetchone()
    if dup:
        h.send(200, {"id": dup["id"], "status": dup["status"], "recipients": dup["recipients"], "duplicate": True})
        return True

    now = int(time.time())
    live = c.execute("SELECT id FROM push_broadcasts WHERE status IN ('queued','sending') LIMIT 1").fetchone()
    if live:
        return err(429, "في بث شغال حاليًا، استنى لما يخلص")
    last = c.execute("SELECT created_at FROM push_broadcasts ORDER BY id DESC LIMIT 1").fetchone()
    if last and now - int(last["created_at"]) < WINDOW_SECS:
        return err(429, "اتبعث بث خلال آخر 10 دقايق، استنى شوية")
    if c.execute("SELECT COUNT(*) FROM push_broadcasts WHERE created_at > ?", (now - 86400,)).fetchone()[0] >= DAILY_MAX:
        return err(429, "وصلت لحد 5 بث في اليوم")

    uids = _targets(c)
    cur = c.execute("INSERT INTO push_broadcasts(title,body,image_file_id,destination_type,destination_value,status,recipients,client_token,created_by,created_at)"
                    " VALUES(?,?,?,?,?,'queued',?,?,?,?)",
                    (title, body, image_id, dtype, dval, len(uids), token, u["id"], now))
    bid = cur.lastrowid
    try:
        _H["audit"](c, u["id"], "push.broadcast", str(bid), {"title": title})
    except Exception:
        pass
    c.commit()
    if SYNC:
        _run(bid)
        row = c.execute("SELECT * FROM push_broadcasts WHERE id=?", (bid,)).fetchone()
        h.send(200, {"id": bid, "status": row["status"], "recipients": row["recipients"], "sent": row["sent"], "failed": row["failed"]})
        return True
    threading.Thread(target=_run, args=(bid,), daemon=True).start()
    h.send(202, {"id": bid, "status": "queued", "recipients": len(uids)})
    return True
