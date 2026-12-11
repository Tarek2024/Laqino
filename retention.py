"""تنظيف البيانات القديمة حسب مدد الاحتفاظ المنشورة في سياسة الخصوصية. **مقفول افتراضيًا.**

المدد (نفس اللي في static/privacy.html):
  - صور الروشتات: ١٢ شهرًا من آخر نشاط عليها، وبطاقات المناديب: ١٢ شهرًا بعد توقف المندوب (365 يومًا)
  - المحادثات: ١٢ شهرًا من آخر رسالة (365 يومًا)
  - سجلات الطلبات المنتهية والمعاملات المالية: ٥ سنوات (1826 يومًا)
  - سجل الأمان: ٢٤ شهرًا (730 يومًا)

التشغيل:
  python3 retention.py                              # تجربة جافة (الافتراضي): بيقول هيمسح إيه، ما بيمسحش
  python3 retention.py --apply                      # برضه تجربة جافة: التنفيذ محتاج الفلاج كمان
  LAQINO_RETENTION=1 python3 retention.py --apply   # تنفيذ فعلي
  python3 retention.py --scheduled                  # التشغيل المجدول (قفل + تسجيل كل تشغيل)
  LAQINO_RETENTION=1 python3 retention.py --scheduled   # نفس الأمر لكن بينفّذ فعلًا

الفكرة: الخطة (plan) بتتحسب قبل أي مسح، والتجربة الجافة بتطبعها. التنفيذ الفعلي محتاج شرطين مع بعض:
متغير البيئة LAQINO_RETENTION=1 و`--apply`. أي واحد ناقص = مفيش أي مسح.
"""
import fcntl, json, os, sqlite3, sys, tempfile, time

DAY = 86400
IMAGES_DAYS = 365          # صور الروشتات وبطاقات المناديب: ١٢ شهرًا
CHATS_DAYS = 365           # المحادثات: ١٢ شهرًا من آخر رسالة
ORDERS_DAYS = 1826         # الطلبات المنتهية: ٥ سنوات
WALLET_DAYS = 1826         # المعاملات المالية: ٥ سنوات
AUDIT_DAYS = 730           # سجل الأمان: ٢٤ شهرًا
MAX_ROWS_PER_CATEGORY = 5000  # سقف أمان لكل تشغيل عشان أي غلط ما يمسحش الدنيا مرة واحدة


def _cut(now, days):
    return int(now) - days * DAY


def _marks(n):
    return ",".join("?" * n)


def _ids(c, sql, args):
    return [r[0] for r in c.execute(sql, args)]


def _has_table(c, name):
    return c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)).fetchone() is not None


def _has_col(c, table, col):
    return any(r[1] == col for r in c.execute("PRAGMA table_info(%s)" % table))


# آخر نشاط على الروشتة: أي صف مرتبط بيها بتاريخ أحدث من الحد = الروشتة «مستخدمة» وصورتها بتفضل.
_RX_TOUCH = (("prescription_responses", "updated_at"), ("rx_prescription_items", "created_at"), ("rx_claim_items", "created_at"),
             ("rx_seen", "seen_at"), ("rx_claims", "claimed_at"), ("rx_claim_attempts", "attempted_at"),
             ("rx_offers", "offered_at"), ("rx_partial_accepts", "accepted_at"), ("rx_completed", "completed_at"))


def _rx_touched(c, cut):
    """الروشتات اللي فيها نشاط في آخر المدة (رد صيدلية، صنف، حجز، عرض، طلب توصيل مرتبط...) — مش بنمسح صورتها."""
    ids = set()
    for t, col in _RX_TOUCH:
        if _has_table(c, t):
            ids.update(_ids(c, "SELECT DISTINCT prescription_id FROM %s WHERE %s>=?" % (t, col), (cut,)))
    if _has_table(c, "rx_search_links"):
        ids.update(_ids(c, "SELECT parent_prescription_id FROM rx_search_links WHERE created_at>=?", (cut,)))
        ids.update(_ids(c, "SELECT child_prescription_id FROM rx_search_links WHERE created_at>=?", (cut,)))
    if _has_table(c, "medical_delivery_links"):
        ids.update(_ids(c, "SELECT source_id FROM medical_delivery_links WHERE source_type='prescription' AND created_at>=?", (cut,)))
    return ids


def plan(c, now):
    """يحسب كل اللي هيتشال من غير ما يمسح حاجة. بيرجع dict لكل فئة فيها الصفوف والملفات."""
    now = int(now)
    out = {"rx_images": {"prescriptions": [], "files": []},
           "courier_docs": {"docs": [], "files": []},
           "chats": {"threads": [], "files": []},
           "orders": {"ids": []},
           "wallet": {"ids": []},
           "audit": {"ids": []}}

    # 1) صور الروشتات من غير أي نشاط في آخر ١٢ شهرًا (الصف نفسه بيفضل، الصورة بس بتتمسح).
    #    النشاط = إنشاء الروشتة أو أي صف مرتبط بيها أحدث من الحد (رد صيدلية، صنف، حجز، عرض، طلب توصيل).
    cut = _cut(now, IMAGES_DAYS)
    if _has_table(c, "prescriptions"):
        touched = _rx_touched(c, cut)
        rx = [dict(r) for r in c.execute("""SELECT p.id, p.file_id FROM prescriptions p
                                            WHERE p.created_at<? AND (p.file_id IS NOT NULL
                                              OR EXISTS (SELECT 1 FROM rx_images x WHERE x.prescription_id=p.id))""", (cut,))
              if r["id"] not in touched]
        out["rx_images"]["prescriptions"] = [r["id"] for r in rx]
        for r in rx:
            if r["file_id"]: out["rx_images"]["files"].append(r["file_id"])
        if rx and _has_table(c, "rx_images"):
            for r in c.execute("SELECT file_id FROM rx_images WHERE prescription_id IN (%s)" % _marks(len(rx)),
                               [r["id"] for r in rx]):
                out["rx_images"]["files"].append(r[0])

    # 2) بطاقات المناديب: ١٢ شهرًا، وللمندوب غير المعتمد أو اللي ملهوش طلبات في آخر ١٢ شهرًا
    #    (مندوب معتمد وشغال لسه محتاج وثايقه، فمش بنمسحها وهو نشط)
    if _has_table(c, "courier_documents"):
        for r in c.execute("""SELECT d.courier_id, d.kind, d.file_id FROM courier_documents d
                              JOIN couriers co ON co.user_id=d.courier_id
                              WHERE d.created_at<?
                                AND (co.status<>'approved'
                                     OR NOT EXISTS (SELECT 1 FROM delivery_orders o
                                                    WHERE o.courier_id=d.courier_id AND o.updated_at>=?))""",
                           (cut, cut)):
            out["courier_docs"]["docs"].append((r[0], r[1]))
            out["courier_docs"]["files"].append(r[2])

    # 3) محادثات آخر رسالة فيها أقدم من ١٢ شهرًا
    cut = _cut(now, CHATS_DAYS)
    if _has_table(c, "chat_threads"):
        threads = _ids(c, "SELECT id FROM chat_threads WHERE last_message_at>0 AND last_message_at<?", (cut,))
        out["chats"]["threads"] = threads
        if threads and _has_table(c, "chat_messages") and _has_col(c, "chat_messages", "file_id"):
            out["chats"]["files"] = _ids(c, "SELECT file_id FROM chat_messages WHERE thread_id IN (%s) AND file_id IS NOT NULL"
                                         % _marks(len(threads)), threads)

    # 4) طلبات منتهية أقدم من ٥ سنوات (المنتهية بس: completed / cancelled)
    cut = _cut(now, ORDERS_DAYS)
    if _has_table(c, "delivery_orders"):
        out["orders"]["ids"] = _ids(c, "SELECT id FROM delivery_orders WHERE status IN ('completed','cancelled') AND updated_at<?", (cut,))

    # 5) المعاملات المالية: ما بتتمسحش أبدًا.
    # رصيد المندوب نفسه محسوب من صفوف wallet_entries (server.py wallet_free)، فمسح صفوف قديمة
    # بيغيّر الرصيد فعليًا — يعني «تنظيف» بيخصم فلوس. سجل مالي مطلوب للسياسة ٥ سنين على الأقل،
    # وما ينفعش يتقلم من غير صف رصيد مُرحّل يحافظ على نفس الناتج (شغل تصميمي بقرار المالك).
    # فالقايمة بتفضل فاضية دايمًا، ومفتاح التقرير موجود زي ما هو عشان شكل الرد ما يتغيّرش.
    out["wallet"]["ids"] = []

    # 6) سجل أمان أقدم من ٢٤ شهرًا
    if _has_table(c, "audit_log"):
        out["audit"]["ids"] = _ids(c, "SELECT id FROM audit_log WHERE at<?", (_cut(now, AUDIT_DAYS),))

    return out


def enabled():
    return os.environ.get("LAQINO_RETENTION", "0") == "1"


def summary(p):
    return {"prescription_images": len(p["rx_images"]["prescriptions"]),
            "prescription_image_files": len(p["rx_images"]["files"]),
            "courier_documents": len(p["courier_docs"]["docs"]),
            "chat_threads": len(p["chats"]["threads"]),
            "finished_orders": len(p["orders"]["ids"]),
            "wallet_entries": len(p["wallet"]["ids"]),
            "audit_rows": len(p["audit"]["ids"])}


def apply(c, p, upload_dir=None, limit=MAX_ROWS_PER_CATEGORY):
    """ينفّذ الخطة. بيرجع (ملخص اللي اتمسح، مسارات الملفات اللي لازم تتشال من القرص بعد الـcommit).
    بيرفض التنفيذ لو الفلاج مش مفتوح."""
    if not enabled():
        raise RuntimeError("retention is disabled: set LAQINO_RETENTION=1 to apply")
    done = {}
    paths = []

    def paths_of(ids):
        if not ids: return []
        return [r[0] for r in c.execute("SELECT path FROM files WHERE id IN (%s)" % _marks(len(ids)), ids)]

    rxp = p["rx_images"]["prescriptions"][:limit]
    if rxp:
        if _has_table(c, "rx_images"):
            c.execute("DELETE FROM rx_images WHERE prescription_id IN (%s)" % _marks(len(rxp)), rxp)
        c.execute("UPDATE prescriptions SET file_id=NULL WHERE id IN (%s)" % _marks(len(rxp)), rxp)
    files = p["rx_images"]["files"][:limit]
    if files:
        paths += paths_of(files)
        c.execute("DELETE FROM files WHERE id IN (%s)" % _marks(len(files)), files)
    done["prescription_images"] = len(rxp)

    docs = p["courier_docs"]["docs"][:limit]
    for courier_id, kind in docs:
        c.execute("DELETE FROM courier_documents WHERE courier_id=? AND kind=?", (courier_id, kind))
    dfiles = p["courier_docs"]["files"][:limit]
    if dfiles:
        paths += paths_of(dfiles)
        c.execute("DELETE FROM files WHERE id IN (%s)" % _marks(len(dfiles)), dfiles)
    done["courier_documents"] = len(docs)

    threads = p["chats"]["threads"][:limit]
    if threads:
        cfiles = p["chats"]["files"][:limit]
        c.execute("DELETE FROM chat_threads WHERE id IN (%s)" % _marks(len(threads)), threads)  # الرسائل والبلاغات بتتشال بالـcascade
        if cfiles:  # بعد ما الرسائل اتشالت، مفيش حاجة بتشاور على الملفات
            paths += paths_of(cfiles)
            c.execute("DELETE FROM files WHERE id IN (%s)" % _marks(len(cfiles)), cfiles)
    done["chat_threads"] = len(threads)

    orders = p["orders"]["ids"][:limit]
    if orders:
        m = _marks(len(orders))
        for t, col in (("ratings", "order_id"), ("medical_delivery_links", "order_id"), ("order_offers", "order_id"),
                       ("shop_delivery_links", "order_id"), ("product_orders", "order_id")):
            if _has_table(c, t) and _has_col(c, t, col):
                c.execute("DELETE FROM %s WHERE %s IN (%s)" % (t, col, m), orders)
        c.execute("DELETE FROM delivery_orders WHERE id IN (%s)" % m, orders)
    done["finished_orders"] = len(orders)

    done["wallet_entries"] = 0  # المعاملات المالية ما بتتمسحش (شوف تعليق plan): الرصيد محسوب منها

    audit = p["audit"]["ids"][:limit]
    if audit:
        c.execute("DELETE FROM audit_log WHERE id IN (%s)" % _marks(len(audit)), audit)
    done["audit_rows"] = len(audit)

    return done, ([os.path.join(upload_dir, x) for x in paths] if upload_dir else [])


def remove_paths(paths):
    """يشيل ملفات القرص بعد نجاح الـcommit (زي account.remove_files)."""
    n = 0
    for f in paths:
        try: os.remove(f); n += 1
        except OSError: pass
    return n


def scheduled(now=None, log_path=None, lock_path=None):
    """التشغيل المجدول (cron): قفل ضد التراكب + سطر تسجيل لكل تشغيل.

    من غير LAQINO_RETENTION=1 بيعمل تجربة جافة ويسجّلها، فالتفعيل = إضافة المتغير بس.
    لو في تشغيل تاني شغال بيرجع skipped من غير ما يمسك أي حاجة."""
    now = int(time.time() if now is None else now)
    log_path = log_path or os.environ.get("LAQINO_RETENTION_LOG", os.path.join(os.path.dirname(os.path.abspath(__file__)), "retention.log"))
    lock_path = lock_path or os.environ.get("LAQINO_RETENTION_LOCK", os.path.join(tempfile.gettempdir(), "laqino-retention.lock"))
    lk = open(lock_path, "w")
    try:
        fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        lk.close()
        return {"mode": "skipped", "reason": "another retention run is in progress"}
    try:
        import server
        c = server.db()
        p = plan(c, now)
        res = {"at": now, "enabled": enabled(), "plan": summary(p)}
        if enabled():
            done, paths = apply(c, p, server.UP)
            c.commit()
            res.update({"mode": "apply", "deleted": done, "files_removed": remove_paths(paths)})
        else:
            res["mode"] = "dry-run"
        with open(log_path, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(res, ensure_ascii=False) + "\n")
        return res
    finally:
        try:
            fcntl.flock(lk, fcntl.LOCK_UN)
        finally:
            lk.close()


def main(argv):
    if "--scheduled" in argv:
        print(json.dumps(scheduled(), ensure_ascii=False))
        return 0
    do_apply = "--apply" in argv
    now = int(time.time())
    for a in argv:
        if a.startswith("--now="):
            now = int(time.mktime(time.strptime(a.split("=", 1)[1], "%Y-%m-%d")))
    import server
    c = server.db()
    p = plan(c, now)
    s = summary(p)
    print(json.dumps({"mode": "apply" if (do_apply and enabled()) else "dry-run", "enabled": enabled(), "plan": s}, ensure_ascii=False))
    if not do_apply or not enabled():
        if do_apply and not enabled():
            print("الفلاج LAQINO_RETENTION مش مفتوح — مفيش أي مسح. ده تجربة جافة.")
        return 0
    done, paths = apply(c, p, server.UP)
    c.commit()
    removed = remove_paths(paths)
    print(json.dumps({"deleted": done, "files_removed": removed}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
