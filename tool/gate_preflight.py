#!/usr/bin/env python3
"""فحص أولي لبوابة الاختبارات: لازم playwright + كروم شغالين فعلًا.

السبب (11 ديسمبر 2026): ٥٣ ملف اختبار فيها مسار «SKIP (playwright not installed)» وبيخرجوا
بكود صفر. لو البيئة مفيهاش playwright، البوابة كلها تفضل خضرا وهي متخطية ربع فحوص الواجهة.
الملف ده بيحوّل الصمت ده لفشل واضح قبل أي اختبار.

الاستخدام: python3 tool/gate_preflight.py   (كود 0 = تمام، غير صفر = البوابة تتوقف)
"""
import sys


def main():
    try:
        from playwright.sync_api import sync_playwright
    except Exception as e:  # noqa: BLE001 - أي فشل استيراد = البوابة متوقفة
        print("PREFLIGHT FAIL: playwright مش متاح (%r)" % (e,), file=sys.stderr)
        print("ثبّته: python -m pip install -r requirements-dev.txt && python -m playwright install --with-deps chromium", file=sys.stderr)
        return 1
    try:
        with sync_playwright() as p:
            b = p.chromium.launch(args=["--no-sandbox"])
            b.close()
    except Exception as e:  # noqa: BLE001
        print("PREFLIGHT FAIL: كروم بتاع playwright مش بيشتغل (%r)" % (e,), file=sys.stderr)
        print("ثبّته: python -m playwright install --with-deps chromium", file=sys.stderr)
        return 1
    print("PREFLIGHT OK: playwright + chromium جاهزين — مفيش اختبار متصفح هيتخطى بصمت")
    return 0


if __name__ == "__main__":
    sys.exit(main())
