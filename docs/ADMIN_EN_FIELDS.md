# حقول «بالإنجليزي (اختياري)» في لوحة الإدارة

قاعدة الواجهة: المفتاح الإنجليزي بيتبعت فقط لو الحقل فيه قيمة، أو لو السجل المحمّل من GET فيه المفتاح ده (يعني السيرفر بيرجّعه). كده لو السيرفر لسه ما رجّعش الحقل مش هنمسح قيمة بالغلط. نص فاضي مع وجود المفتاح = مسح القيمة (NULL). كل الحقول dir=ltr، اختيارية، trim في الواجهة.

| النموذج | المسار | حقول جديدة في body | ملاحظة |
|---|---|---|---|
| صيدلية (تعديل بيانات المعتمدة/الموقوفة) | POST /api/admin/providers/<uid>/settings | name_en (موجود)، address_en | GET /admin/providers?status=... لازم يرجّع name_en وaddress_en |
| طبيب (إضافة وتعديل) | POST /api/admin/doctors و /api/admin/doctors/<id> | name_en (موجود)، clinic_name_en، address_en | GET /admin/doctors يرجّع الثلاثة |
| معمل (إضافة وتعديل) | POST /api/admin/labs و /api/admin/labs/<id> | name_en (موجود)، address_en، hours_en | GET /admin/labs يرجّع الثلاثة |
| منتج صيدلية (بطاقة المراجعة) | POST /api/admin/products/<id>/en (جديد) | title_en، description_en | GET /admin/products يرجّع الاتنين. مسار جديد لازم السيرفر يضيفه (أدمن فقط، بدون تغيير status، audit). الحد 160 للعنوان و1000 للوصف |
| إعلان تبادل (بطاقة المراجعة والمنشورة) | POST /api/admin/exchange/<id>/en (جديد) | title_en، details_en | GET /admin/exchange (pending وapproved) يرجّع الاتنين. مسار جديد، أدمن فقط، بدون تغيير status |

ملاحظة: كانت خانة الاسم الإنجليزي للصيدلية معطوبة (select بدل input، وsavePharmacy بيقرا .value مرتين فمكانش بيتبعت). اتصلحت.
الحقول الجديدة بتتحفظ بدون إعادة مراجعة للمنتج/التبادل (النص الإنجليزي ثانوي) ما لم يقرر السيرفر غير كده.
