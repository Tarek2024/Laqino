# مقترح: workflow فحص آمن بلا نشر (غير مضاف إلى .github)

الحالة: **مقترح فقط**. بقرار المالك (2026-12-01) لا يُضاف أي workflow ولا يُعدّل أي workflow قائم. هذا الملف للتوثيق، ولا أثر له على CI.

المصدر التاريخي: `.github/workflows/safe-preview-checks.yml` على `origin/test/responsive-seo-ci` (لم يُدمج).

## ما كان في الفرع وما صار

| بند الفرع | الحالة في main | القرار |
|---|---|---|
| `compileall` لكل ملفات Python | مُغطى بـ`deploy.yml` (test gate) وبـ`py_compile` محليًا | لا حاجة |
| `check_versions.py` و`release_check.py` | يعملان محليًا وفي بوابة النشر | لا حاجة |
| `test_phase17_responsive_ui.py` | موجود في `tests/` ويُشغَّل في البوابة | مُغطى |
| `test_deploy.py` | موجود في `tests/` ويُشغَّل في البوابة | مُغطى |
| فحوص SEO/robots/sitemap/noindex (13 فحصًا) | لم تكن مغطاة كاختبار | **نُقلت إلى `tests/test_seo_metadata.py`** |
| تشغيل عند push على فرع اختبار | غير مطلوب | لا حاجة |

## الصيغة لو أراد المالك إضافتها لاحقًا

نفس محتوى الفرع لكن بمسارات `tests/` وبلا trigger على فرع قديم:

```yaml
name: Safe preview checks (no deploy)
on:
  workflow_dispatch:
permissions:
  contents: read
jobs:
  checks:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: {python-version: "3.12"}
      - run: python -m pip install --disable-pip-version-check cryptography==44.0.0
      - run: python3 tests/test_seo_metadata.py
      - run: python3 tests/test_phase17_responsive_ui.py
      - run: python3 tests/test_deploy.py
```

لا يُنشأ أي أثر نشر: لا secrets، لا deploy، لا رفع.
