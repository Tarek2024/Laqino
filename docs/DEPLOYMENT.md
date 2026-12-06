# النشر والإنتاج
المرجع التفصيلي القديم: `DEPLOY.md` (جذر). هذا الملف يلخّص الحالة الفعلية من الكود.
## ⚠ تنبيه أساسي
`.github/workflows/deploy.yml` يعمل عند **أي push إلى main** (وكذلك يدويًا): يتصل بالسيرفر عبر SSH (أسرار `SSH_KEY` و`SERVER_HOST`) وينفّذ `deploy/server-deploy.sh`. **أي دفع لـmain = نشر على الإنتاج.** قبل أول دفع: نسخة احتياطية قابلة للاستعادة، واختبار على نسخة، وقرار المالك. (لم يُغيَّر الـworkflow في مرحلة التنظيم لأن تغييره قرار للمالك.)
## ما يفعله `deploy/server-deploy.sh`
قفل ضد تشغيلين ← التأكد أن السيرفر على فرع `main` ← `git pull --ff-only` ← `release_check.py` ← تنبيه لو `LAQINO_WA_VERIFY=0` ← تنبيه لو `LAQINO_VAPID_SUBJECT` غير مضبوط/افتراضي ← نسخة احتياطية (`deploy/backup.sh`، فشلها يوقف النشر) ← بناء وتشغيل Docker ← فحص صحة وAPI حقيقي ← رجوع تلقائي للكود والقاعدة عند أي فشل بعد السحب.
## البنية
- Docker: `Dockerfile` (python + cryptography فقط) و`docker-compose.yml` (خدمة app مع volume `laqino-data:/data`، وCaddy على 80/443 لـHTTPS).
- المسارات الثابتة في الإنتاج: قاعدة `/data/laqino.db` ورفع `/data/uploads` (`LAQINO_DB`، `LAQINO_UPLOADS`). **لا تُغيَّر**.
- Dockerfile ينسخ `server.py` وكل وحدات الجذر (بما فيها shims) و`core/` و`domains/` و`static/`. لم تُنسخ `tests/`.
## متغيرات الإنتاج المطلوبة (`deploy/env.example` و`docs/ENVIRONMENT.md`)
`DOMAIN`، `LAQINO_ADMIN_PHONE`، `LAQINO_ADMIN_PASSWORD` (قوية)، `LAQINO_WA_VERIFY=1` مع `LAQINO_WA_NUMBER` وإعداد webhook، **`LAQINO_VAPID_SUBJECT=mailto:<البريد الرسمي>`** (القيمة التي ذكرها المالك: Laqino100@gmail.com، تُكتب في `.env` على السيرفر فقط)، `LAQINO_FCM_SERVICE_ACCOUNT` (مسار ملف خارج المستودع) لإشعارات أندرويد.
## قائمة تحقق قبل أي نشر
1. `sh deploy/backup.sh` وتجربة الاستعادة على نسخة (`python3 backup_restore.py` أو دليل `DEPLOY.md`).
2. اختبار التحديث على نسخة من القاعدة والملفات (`docs/audit/migration-proof/`).
3. `sh deploy/preflight_update.sh` و`bash run_tests.sh`.
4. التأكد من `.env`: WA_VERIFY، VAPID_SUBJECT، كلمة المدير.
5. قرار المالك صريح، ثم نشر مراقَب (لا push تلقائي غير مقصود).
## لم يُتحقق منه
تشغيل `server-deploy.sh` فعليًا (لا وصول لسيرفر)، وإعدادات السيرفر الحالية، ووجود أسرار GitHub (`SSH_KEY`، `SERVER_HOST`).

## تنظيف البيانات القديمة (مدد الاحتفاظ)

`retention.py` بينفّذ المدد اللي في سياسة الخصوصية (صور الروشتات وبطاقات المناديب ١٢ شهرًا، المحادثات ١٢ شهرًا، الطلبات المنتهية والمعاملات المالية ٥ سنوات، سجل الأمان ٢٤ شهرًا).

- **مقفول افتراضيًا.** أي تشغيل من غير `LAQINO_RETENTION=1` و`--apply` مع بعض = تجربة جافة، بيطبع اللي هيتشال وما بيمسحش حاجة.
- أول تشغيل على السيرفر يبقى تجربة جافة، وتراجع الأرقام قبل أي تنفيذ:

```sh
docker compose exec -T app python3 retention.py            # تجربة جافة
docker compose exec -T app env LAQINO_RETENTION=1 python3 retention.py --apply   # تنفيذ (بعد المراجعة)
```

- لو هيتجدول، يبقى بعد نسخة احتياطية ناجحة، مرة كل شهر مثلًا. متفعّلوش قبل ما الأرقام تتراجع.

### تفعيل التنظيف المجدول

`--scheduled` بيشتغل بقفل (مايتشغّلش مرتين في نفس الوقت) وبيسجّل سطر JSON لكل تشغيل في `retention.log`. من غير المتغير بيسجّل تجربة جافة بس، فالتفعيل = المتغير لوحده:

```cron
# كل يوم ٤:١٠ صباحًا بعد النسخة الاحتياطية. شيل -e LAQINO_RETENTION=1 وترجع تجربة جافة.
10 4 * * * cd /srv/laqino && docker compose exec -T -e LAQINO_RETENTION=1 app python3 retention.py --scheduled >> /var/log/laqino-retention.log 2>&1
```

أول تشغيل من غير المتغير، وراجع `retention.log` قبل التفعيل.

صور الروشتات بتتحسب على آخر نشاط على الروشتة (إنشاء، رد صيدلية، صنف، حجز، عرض، أو طلب توصيل مرتبط)، مش على تاريخ إنشائها بس — فلو الروشتة قديمة بس اشتغل عليها حد الشهر اللي فات، صورتها بتفضل.

### تدوير النسخ الاحتياطية

`deploy/backup.sh` بينسخ القاعدة والصور في مجلد النسخ، وبعد نجاح النسخة الجديدة بينادي `backup_rotate.py` اللي بيمسح `laqino-*.tgz` الأقدم من ١٤ يوم (`KEEP_DAYS` بيغيّرها). للتجربة: `DRY_RUN=1 sh deploy/backup.sh /backups` بيطبع اللي هيتمسح من غير مسح.

التدوير ده بيغطي الملفات اللي السكربت بيكتبها في مجلد النسخ بس. أي نسخة بتتحفظ في مكان تاني (سيرفر خارجي أو تخزين سحابي) لازم يكون فيها تدوير ١٤ يوم مفعّل هناك، وإلا مش هتتمسح، وسياسة الخصوصية بتقول ده صريح.
