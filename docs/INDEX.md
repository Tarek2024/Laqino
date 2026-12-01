# فهرس المستندات

الحالة مأخوذة من قراءة الملفات نفسها (مراجعة 2026-11-30). المرجع الحالي للإصدار: `VERSION` و`static/sw.js`.

## مستندات الجذر (حالية)
| الملف | الغرض |
|---|---|
| `README.md` | نظرة عامة وتشغيل المشروع |
| `STATUS.md` | حالة المشروع الموحدة للإصدار الحالي |
| `PROJECT_STATE.md` | لقطة الحالة والتحقق والتاريخ |
| `HANDOFF.md` | ملف تسليم تراكمي للإصدار الحالي |
| `README_UPDATE.md` | ملاحظات التحديثات التراكمية للإصدارات |
| `CHANGELOG.md` | سجل التغييرات حسب المرحلة |
| `DEPLOY.md` | خطوات النشر (Docker/VPS) وإعدادات البيئة |
| `PLAN_PHARMACY_DELIVERY.md` | خطة دفتر الصيدلية والتوصيل (م1 إلى م4 منفذة) |

`STATUS.md` و`PROJECT_STATE.md` و`HANDOFF.md` تتكرر فيها ترويسة الإصدار؛ `tools`/`check_versions` يفحص اتساقها.

## مجلد docs/
- `docs/HOMEPAGE_*.md`: تشخيص واعتمادية واختبارات الصفحة الرئيسية (حالي).
- `docs/SHOPS_PLAN.md`: خطة المتاجر.
- `docs/phases/` و`docs/steps/` و`docs/implementation/`: توثيق المراحل والخطوات (مرجع تاريخي).
- `docs/archive/`: وثائق مؤرشفة؛ للتاريخ فقط. وفيه `branch-notes/` (ملاحظات مراجعة من فروع قديمة، غير مدمجة كشيفرة).
- `docs/TESTING.md` و`DEPLOYMENT.md` و`ANDROID.md` و`NOTIFICATIONS.md` و`SECURITY.md` و`MIGRATIONS.md` و`REFACTORING_PLAN.md`: أدلة مبنية على الكود الحالي (حالية).
- `docs/DELIVERY-NOTES.md`: محتوى حزمة التسليم وصلاحيات الملفات وطريقة تشغيل الاختبارات (حالي).
- `docs/audit/`: تقرير التوحيد وقرارات المالك وقائمة الفروع.
- `android/README_ANDROID.md`: دليل أندرويد (معرّف الحزمة com.tarekmarket.app).

عند التعارض يُعتمد المستند الحالي على المؤرشف.
