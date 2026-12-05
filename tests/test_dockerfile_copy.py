import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""رجوع عطل 2026-12-05: server.py استورد errorlog.py وDockerfile مكانش بينسخه، فالحاوية وقعت عند التشغيل.
القاعدة: كل موديول .py محلي (في جذر الريبو) بيستورده server.py أو أي موديول بيستورده server.py لازم يكون منسوخ
في Dockerfile وDockerfile.railway. الاختبار ده يفشل لو موديول جديد اتضاف للاستيراد ونسيوه في أي ملف من الاتنين."""
import ast, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCKERFILES = ["Dockerfile", "Dockerfile.railway"]


def local_modules():
    return {f[:-3] for f in os.listdir(ROOT) if f.endswith(".py") and os.path.isfile(os.path.join(ROOT, f))}


def imports_of(module):
    """كل الأسماء المستوردة في الموديول، بما فيها الاستيرادات جوه الدوال (زي import enmissing في server.py)."""
    tree = ast.parse(open(os.path.join(ROOT, module + ".py"), encoding="utf-8").read())
    names = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for a in node.names:
                names.add(a.name.split(".")[0])
        elif isinstance(node, ast.ImportFrom):
            if node.level:  # استيراد نسبي = باكدج (core/domains)، بتتنسخ كمجلد
                continue
            if node.module:
                names.add(node.module.split(".")[0])
    return names


def import_closure(local):
    seen, todo = set(), ["server"]
    while todo:
        m = todo.pop()
        if m in seen:
            continue
        seen.add(m)
        if m not in local:
            continue
        todo.extend(d for d in imports_of(m) if d in local)
    return seen


def copied(dockerfile):
    out = set()
    for line in open(os.path.join(ROOT, dockerfile), encoding="utf-8").read().splitlines():
        s = line.strip()
        if not s.upper().startswith("COPY"):
            continue
        parts = s.split()[1:]
        if len(parts) < 2:
            continue
        for p in parts[:-1]:  # آخر جزء هو الوجهة
            out.add(os.path.basename(p))
    return out


local = local_modules()
closure = import_closure(local)
assert "errorlog" in closure and "enmissing" in closure, ("الاستيراد مش شايف الموديولات الجديدة", sorted(closure))
problems = []
for df in DOCKERFILES:
    assert os.path.exists(os.path.join(ROOT, df)), ("ملف ناقص", df)
    have = copied(df)
    missing = sorted(m for m in closure if (m + ".py") not in have)
    for m in missing:
        problems.append("%s: %s.py مستورد لكنه مش منسوخ" % (df, m))
assert not problems, "موديولات هتوقع الحاوية عند التشغيل:\n" + "\n".join(problems)
# --- سكربتات مستقلة (مش بتستوردها server.py) لكن بتتنفّذ جوه الحاوية ---
# عطل 2026-12-05: docs/DEPLOYMENT.md بتقول `docker compose exec -T app python3 retention.py`
# وretention.py مكانش منسوخ في أي Dockerfile، فالملف مش موجود في الصورة والأمر بيفشل في الإنتاج.
import re

# (أ) كل سكربت بيشغّله توثيق النشر جوه الحاوية لازم يكون منسوخ.
doc = open(os.path.join(ROOT, "docs", "DEPLOYMENT.md"), encoding="utf-8").read()
in_container = set()
for line in doc.splitlines():
    if "docker compose exec" in line:
        in_container.update(re.findall(r"python3?\s+([A-Za-z_][A-Za-z0-9_]*\.py)", line))
assert "retention.py" in in_container, ("توثيق التشغيل جوه الحاوية اتغيّر — الاختبار مش لاقي retention.py", sorted(in_container))
# (ب) سكربتات تشغيل مستقلة لازم تفضل مع بعضها في الصورة (backup_rotate بينده deploy/backup.sh).
OPERATIONAL = {"retention.py", "backup_rotate.py"} | in_container
for df in DOCKERFILES:
    have = copied(df)
    for f in sorted(OPERATIONAL):
        assert os.path.exists(os.path.join(ROOT, f)), ("سكربت مذكور في التوثيق ومش موجود في الريبو", f)
        assert f in have, "%s: %s مذكور في أوامر التشغيل ومش منسوخ في الصورة" % (df, f)
print("OK dockerfile_copy: %d موديول في الاستيراد + %d سكربت تشغيل (%s) منسوخين في %s"
      % (len(closure), len(OPERATIONAL), ", ".join(sorted(OPERATIONAL)), " + ".join(DOCKERFILES)))
