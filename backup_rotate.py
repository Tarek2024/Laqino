"""تدوير النسخ الاحتياطية: بيمسح ملفات laqino-*.tgz الأقدم من عدد أيام (١٤ يومًا افتراضيًا).

ده اللي بيخلي جملة السياسة «النسخ الاحتياطية بتتدوّر وبتتمسح خلال ١٤ يومًا» حقيقية.

الاستخدام:
  python3 backup_rotate.py --dir /backups              # تجربة جافة (افتراضي): بيطبع هيمسح إيه
  python3 backup_rotate.py --dir /backups --apply      # مسح فعلي
  python3 backup_rotate.py --dir /backups --days 14 --apply --json

ما بيمسش غير الملفات اللي اسمها زي laqino-<وقت>.tgz في نفس المجلد (مش جوه مجلدات فرعية، ومش أي اسم تاني).
"""
import argparse, fnmatch, json, os, sys, time

PATTERN = "laqino-*.tgz"
DEFAULT_DAYS = 14


def scan(path, days=DEFAULT_DAYS, now=None):
    """يرجع (الملفات الأقدم من المدة، الملفات اللي هتفضل)."""
    now = time.time() if now is None else now
    cut = now - days * 86400
    old, keep = [], []
    for name in sorted(os.listdir(path)):
        if not fnmatch.fnmatch(name, PATTERN):
            continue
        full = os.path.join(path, name)
        if not os.path.isfile(full):
            continue
        (old if os.path.getmtime(full) < cut else keep).append(full)
    return old, keep


def rotate(path, days=DEFAULT_DAYS, dry_run=True, now=None):
    old, keep = scan(path, days, now)
    removed, failed = [], []
    if not dry_run:
        for f in old:
            try:
                os.remove(f)
                removed.append(f)
            except OSError as e:
                failed.append({"file": f, "error": str(e)})
    return {"dir": path, "days": days, "dry_run": dry_run,
            "would_remove": old if dry_run else [], "removed": removed,
            "kept": keep, "failed": failed}


def main(argv=None):
    ap = argparse.ArgumentParser(description="تدوير النسخ الاحتياطية (١٤ يومًا افتراضيًا)")
    ap.add_argument("--dir", required=True, help="مجلد النسخ الاحتياطية")
    ap.add_argument("--days", type=int, default=DEFAULT_DAYS, help="عدد الأيام اللي تفضل فيها النسخة")
    ap.add_argument("--apply", action="store_true", help="مسح فعلي (من غيرها = تجربة جافة)")
    ap.add_argument("--json", action="store_true", help="إخراج JSON")
    a = ap.parse_args(argv)
    if not os.path.isdir(a.dir):
        print("المجلد مش موجود: " + a.dir, file=sys.stderr)
        return 2
    r = rotate(a.dir, a.days, dry_run=not a.apply)
    if a.json:
        print(json.dumps(r, ensure_ascii=False))
    else:
        print("مجلد: %s — الأيام: %d — الوضع: %s" % (r["dir"], r["days"], "تجربة جافة" if r["dry_run"] else "تنفيذ"))
        for f in (r["would_remove"] if r["dry_run"] else r["removed"]):
            print(("هيتمسح: " if r["dry_run"] else "اتمسح: ") + f)
        print("هيفضل: %d" % len(r["kept"]))
        for f in r["failed"]:
            print("فشل مسح %s: %s" % (f["file"], f["error"]), file=sys.stderr)
    return 0 if not r["failed"] else 1


if __name__ == "__main__":
    sys.exit(main())
