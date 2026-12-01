# مراجعة بيانات «استقبال الطلبات» قبل النشر (قراءة فقط)

لا يوجد migration بيانات في هذا التحديث. `couriers.is_available` قيمته الافتراضية 1، والقيمة 0 لا تأتي إلا من ضغط المندوب «إيقاف» (`courier.offline` في `audit_log`) أو من إيقاف/حذف الحساب. لذلك لا يُعاد تفعيل أحد.
شغّل الاستعلامات التالية على نسخة قاعدة الإنتاج (قراءة فقط) قبل النشر ووثّق الأرقام:

```sql
-- 1) آخر قرار لكل مندوب معتمد من السجل: courier.online / courier.offline
SELECT c.user_id, c.is_available, c.last_seen,
       (SELECT a.action FROM audit_log a WHERE a.actor_id=c.user_id AND a.action IN('courier.online','courier.offline') ORDER BY a.id DESC LIMIT 1) AS last_choice,
       (SELECT a.at FROM audit_log a WHERE a.actor_id=c.user_id AND a.action IN('courier.online','courier.offline') ORDER BY a.id DESC LIMIT 1) AS last_choice_at
FROM couriers c WHERE c.status='approved';

-- 2) تعارضات تستوجب مراجعة يدوية (لا تُصلَح تلقائيًا): الصف يقول متوقف وآخر سجل online، أو العكس
SELECT c.user_id, c.is_available FROM couriers c
WHERE c.status='approved' AND c.is_available <> COALESCE((SELECT CASE a.action WHEN 'courier.online' THEN 1 ELSE 0 END FROM audit_log a WHERE a.actor_id=c.user_id AND a.action IN('courier.online','courier.offline') ORDER BY a.id DESC LIMIT 1), c.is_available);
```

القاعدة: كل من آخر قرار له `courier.offline` (أو `is_available=0`) يبقى متوقفًا حتى يفعّله بنفسه. من لم يضغط شيئًا قط (`last_choice` فارغ و`is_available=1`) هو المستفيد من الإشعارات الجديدة.
ملاحظة: قبل هذا التحديث كان زر «قطع الاتصال» يُفهم كإيقاف مؤقت لدى بعض المناديب، فقد يكون بعضهم متوقفًا دون قصد دائم. القرار بالتواصل معهم أو تركهم متوقفين للإدارة، لا للكود.

## قبل النشر: حجم الجمهور الجديد للإشعارات

بعد التحديث كل مندوب `is_available=1` وله اشتراك يُنبَّه لكل طلب في منطقته مهما كان قِدم `last_seen`. أول طلب بعد النشر سيصل لكل هؤلاء. عدّهم أولًا:

```sql
SELECT COUNT(*) FROM couriers c WHERE c.status='approved' AND c.is_available=1
  AND c.last_seen < strftime('%s','now') - 12*3600
  AND (EXISTS(SELECT 1 FROM push_subs p WHERE p.user_id=c.user_id) OR EXISTS(SELECT 1 FROM fcm_tokens f WHERE f.user_id=c.user_id));
```

ملاحظات تشغيلية (سلوك موجود قبل التحديث، لكن الجمهور الأكبر يضاعف أثره): الإرسال متسلسل ومهلة كل جهاز 6 ثوانٍ، فالاشتراكات الميتة غير 404/410 تبطّئ الدورة؛ و`wallet_free` استعلام لكل مندوب؛ لا استثناء لمندوب عنده طلب جارٍ.
