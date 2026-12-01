import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# تجهيز AAB وفحص الـManifest (المرحلة 36) — فحص بملفات نموذجية (لا بناء حقيقي ولا Android SDK).
import json, os, re, subprocess, sys, tempfile
R = lambda p: open(p, encoding="utf-8").read()
n = 0
def ok(name, c):
    global n; n += 1
    print(("PASS " if c else "FAIL ") + name)
    if not c: sys.exit(1)
PERM = lambda *p: "".join('<uses-permission android:name="android.permission.%s"/>' % x for x in p)
def manifest(perms, app_attrs='android:icon="@mipmap/ic_launcher"', act_exported="true"):
    return ('<?xml version="1.0" encoding="utf-8"?><manifest xmlns:android="http://schemas.android.com/apk/res/android">'
            + PERM(*perms) + '<application android:label="x" ' + app_attrs + '><activity android:name=".MainActivity" android:exported="%s">'
            '<intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>'
            '</activity></application></manifest>' % act_exported)
GOOD = ["INTERNET", "POST_NOTIFICATIONS", "ACCESS_COARSE_LOCATION", "ACCESS_FINE_LOCATION"]
GRADLE = 'android {\n defaultConfig {\n  applicationId "com.tarekmarket.app"\n  versionCode 1\n }\n}\n'
VARS = "ext { minSdkVersion = 24\n compileSdkVersion = 36\n targetSdkVersion = 36 }\n"
def make(mf, gradle=GRADLE, vars_=VARS, gs=True):
    d = tempfile.mkdtemp(); os.makedirs(d + "/app/src/main")
    os.makedirs(d + "/app/src/main/res/mipmap-anydpi-v26")
    open(d + "/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml", "w").write('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/white"/><foreground android:drawable="@mipmap/ic_launcher_foreground"/></adaptive-icon>')
    os.makedirs(d + "/app/src/main/res/mipmap-hdpi")
    open(d + "/app/src/main/res/mipmap-hdpi/ic_launcher.png", "wb").write(b"\x89PNG\r\n\x1a\n")
    # check_manifest also verifies the Gradle release merged manifest (post-processReleaseMainManifest)
    os.makedirs(d + "/app/build/intermediates/merged_manifest/release")
    open(d + "/app/build/intermediates/merged_manifest/release/AndroidManifest.xml", "w").write(mf)
    open(d + "/app/src/main/AndroidManifest.xml", "w").write(mf); open(d + "/app/build.gradle", "w").write(gradle)
    open(d + "/variables.gradle", "w").write(vars_)
    if gs: json.dump({"project_info": {"project_number": "1", "project_id": "laqino-test"},
                      "client": [{"client_info": {"mobilesdk_app_id": "1:1:android:1", "android_client_info": {"package_name": "com.tarekmarket.app"}}}]},
                     open(d + "/app/google-services.json", "w"))
    json.dump({"server": {"url": "https://laqino.tech"}}, open(d + "/capacitor.config.json", "w"))
    return d
def run(*a): return subprocess.run([sys.executable] + list(a), capture_output=True, text=True)
sign = lambda d: run("android/tools/apply_signing.py", d + "/app/build.gradle")
check = lambda d: run("android/tools/check_manifest.py", d)

# apply_signing now validates the real android/keystore.properties (script-relative) before
# touching any build.gradle. Seed a throwaway dummy for this test and clean it up on exit.
import atexit
PROPS = os.path.join("android", "keystore.properties")
DUMMY_KS = tempfile.mktemp(suffix=".jks")
open(DUMMY_KS, "wb").write(b"dummy-test-keystore")
assert not os.path.exists(PROPS), "android/keystore.properties exists unexpectedly - refusing to overwrite"
ok("apply_signing يرفض بوضوح غياب keystore.properties قبل أي تعديل", sign(make(manifest(GOOD))).returncode == 2)
open(PROPS, "w").write("storeFile=%s\nstorePassword=dummy\nkeyAlias=dummy\nkeyPassword=dummy\n" % DUMMY_KS)
atexit.register(lambda: os.path.exists(PROPS) and os.remove(PROPS))
atexit.register(lambda: os.path.exists(DUMMY_KS) and os.remove(DUMMY_KS))

# apply_signing
d = make(manifest(GOOD)); r = sign(d); g = R(d + "/app/build.gradle")
ok("apply_signing يضيف العلامة وإعداد release", r.returncode == 0 and "LAQINO-SIGNING" in g and "signingConfigs.laqinoRelease" in g)
ok("apply_signing لا يحوي أي كلمة مرور أو مسار ثابت", not re.search(r"storePassword\s+['\"]\w", g) and "/home/" not in g)
once = g; sign(d)
ok("apply_signing آمن للتكرار (لا يضاعف الكتلة)", R(d + "/app/build.gradle") == once and once.count("LAQINO-SIGNING") == 1)
ok("apply_signing يرفض build.gradle.kts", run("android/tools/apply_signing.py", d + "/app/build.gradle.kts").returncode == 2)
ok("apply_signing يفشل بوضوح إن لم يوجد الملف", run("android/tools/apply_signing.py", "/nonexistent/build.gradle").returncode == 2)

# check_manifest — حالة سليمة
r = (sign(d), check(d))[1]
ok("check_manifest ينجح على manifest سليم", r.returncode == 0 and "RELEASE CHECK: OK" in r.stdout)
# حالات فاشلة
d2 = make(manifest(["INTERNET", "ACCESS_FINE_LOCATION"])); sign(d2); r = check(d2)
ok("ينكشف نقص POST_NOTIFICATIONS", r.returncode == 1 and "FAIL merged manifest includes Internet, notifications and location permissions" in r.stdout)
d3 = make(manifest(GOOD + ["READ_SMS", "ACCESS_BACKGROUND_LOCATION"])); sign(d3); r = check(d3)
ok("ينكشف إذن حساس غير مبرَّر", r.returncode == 1 and "READ_SMS" in r.stdout)
d4 = make(manifest(GOOD, 'android:usesCleartextTraffic="true"')); sign(d4)
ok("ينكشف usesCleartextTraffic=true", check(d4).returncode == 1)
d5 = make(manifest(GOOD, act_exported="false")); sign(d5)
ok("ينكشف launcher بلا exported=true", check(d5).returncode == 1)
d6 = make(manifest(GOOD), vars_=VARS.replace("targetSdkVersion = 36", "targetSdkVersion = 35")); sign(d6)
ok("ينكشف targetSdk غير 36", check(d6).returncode == 1)
d7 = make(manifest(GOOD)); r = check(d7)
ok("ينكشف غياب إعداد التوقيع", r.returncode == 1 and "FAIL Release signing block is configured" in r.stdout)
d8 = make(manifest(GOOD), gs=False); sign(d8)
ok("ينكشف غياب google-services.json", check(d8).returncode == 1)
d9 = make(manifest(GOOD), gradle=GRADLE.replace("com.tarekmarket.app", "com.other.app")); sign(d9)
ok("ينكشف applicationId مختلف", check(d9).returncode == 1)
ok("allowBackup=true تحذير لا فشل", (lambda d: (sign(d), check(d))[1])(make(manifest(GOOD, 'android:icon="@mipmap/ic_launcher" android:allowBackup="true"'))).returncode == 0)
ok("غياب manifest يعطي فشلًا واضحًا", run("android/tools/check_manifest.py", tempfile.mkdtemp()).returncode == 1)

# نظّف مادة التوقيع الوهمية قبل فحص «لا مفاتيح فعلية» (atexit يبقى شبكة أمان)
os.path.exists(PROPS) and os.remove(PROPS)
os.path.exists(DUMMY_KS) and os.remove(DUMMY_KS)

# ملفات التسليم
ok("build_aab.sh موجود ويستدعي التوقيع والفحص ثم bundleRelease",
   all(s in R("android/tools/build_aab.sh") for s in ("apply_signing.py", "check_manifest.py", "bundleRelease")))
ok("keystore.properties.example بلا قيم سرية", not re.search(r"Password=\S", R("android/keystore.properties.example")))
gi = R("android/.gitignore")
ok(".gitignore يحجب المفاتيح و google-services.json", all(s in gi for s in ("keystore.properties", "*.jks", "*.keystore", "google-services.json")))
ok("لا مفاتيح فعلية داخل android/", not [f for _, _, fs in os.walk("android") for f in fs if f.endswith((".jks", ".keystore", ".pem", ".p12")) or f in ("keystore.properties", "google-services.json")])
ok("README_ANDROID يشرح خطوات 7 و8", all(s in R("android/README_ANDROID.md") for s in ("build_aab.sh", "check_manifest.py", "Play App Signing")))
print("ALL %d PASS" % n)
