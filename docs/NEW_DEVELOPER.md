# دليل المبرمج الجديد
1. اقرأ `README.md` ثم `docs/ARCHITECTURE.md` (من يفعل ماذا) و`docs/DATABASE.md` و`docs/ENVIRONMENT.md`.
2. شغّل محليًا (`docs/DEVELOPMENT.md`) ثم `bash run_tests.sh`.
3. سير العمل: `docs/WORKFLOW.md`. استثناء تسليم التوحيد الحالي: التنظيم المحلي على main فقط، المالك يرفع النتيجة بنفسه؛ التطوير اللاحق في فرع منفصل.
4. أين أضيف ماذا: مسار API جديد → وحدة نطاقه وتُسجَّل في سلسلة `handle` داخل `server.py` (الترتيب مهم). جدول/عمود → `SCHEMA` أو `ALTER` إضافي فقط في `init()`. صفحة → `static/*.html` + `static/js/*.js` وأضفها إلى `SHELL` في `static/sw.js`.
5. قواعد: لا تغيير سلوك دون اختبار؛ لا حذف بيانات؛ لا أسرار في الشيفرة؛ لا تلمس مفاتيح التوقيع أو إعدادات Firebase؛ أخطاء الـAPI عبر الاستثناء `E` في `core/helpers.py`.
6. أشياء تبدو ميتة لكنها حيّة (لا تحذفها): `medical_push`, `chat_push`, `rx_claim_worker`, `product_order_push`, `product_customer_push`, `inquiry_push`.
7. الاختبارات القديمة تعكس قرارات منتج سابقة (محافظات الصيدليات، الرئيسية، سوق جديد)؛ إن فشل اختبار فتأكد هل المنتج تغيّر عمدًا قبل تعديل الشيفرة.
