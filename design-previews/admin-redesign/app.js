/* لاقينو — لوحة الأدمن — بتتوصّل بالـ API الحقيقي مباشرة */
'use strict';

/* ============ أدوات ============ */
const $ = s => document.querySelector(s);
const $$ = s => Array.from(document.querySelectorAll(s));
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const serverBadge = () => '<span class="badge-server">محتاج سيرفر</span>';
let toastTimer = null;
function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.hidden = true; }, 2600);
}

/* ============ الداتا ============ */
const DB = {
  approvals: [
    { id: 'c1', type: 'courier', typeLabel: 'مندوب', title: 'أحمد محمد', sub: 'طلب اعتماد مندوب — 01012345678', time: 'اليوم 11:20 ص',
      meta: [['المنطقة', 'مركز الرياض — كفر الشيخ'], ['وسيلة النقل', 'موتوسيكل'], ['تاريخ الطلب', 'اليوم 10:05 ص']],
      docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }, { label: 'سيلفي' }] },
    { id: 'c2', type: 'courier', typeLabel: 'مندوب', title: 'مصطفى علي حسن', sub: 'طلب اعتماد مندوب — 01098765432', time: 'اليوم 09:40 ص',
      meta: [['المنطقة', 'دسوق — كفر الشيخ'], ['وسيلة النقل', 'موتوسيكل'], ['تاريخ الطلب', 'أمس 7:15 م']],
      docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }, { label: 'سيلفي' }] },
    { id: 'p1', type: 'pharmacy', typeLabel: 'صيدلية', title: 'صيدلية النور', sub: 'طلب اعتماد صيدلية — 01055556666', time: 'اليوم 10:02 ص',
      meta: [['العنوان', 'شارع الجمهورية، مركز الرياض'], ['المنطقة', 'مركز الرياض'], ['تاريخ الطلب', 'أمس 4:30 م']],
      docs: [{ label: 'رخصة الصيدلية' }, { label: 'بطاقة المالك' }] },
    { id: 's1', type: 'shop', typeLabel: 'محل', title: 'بيتزا الأمير', sub: 'طلب اعتماد محل — مطعم — 01011112222', time: 'أمس 8:10 م',
      meta: [['العنوان', 'شارع الجلاء، مركز الرياض'], ['النوع', 'مطعم'], ['تاريخ الطلب', 'أمس 6:00 م']],
      docs: [{ label: 'سجل تجاري' }, { label: 'بطاقة المالك' }] },
    { id: 'l1', type: 'listing', typeLabel: 'إعلان', title: 'هوندا سيتي 2016', sub: 'إعلان سوق — البائع: أحمد س. — 01022223333', time: 'اليوم 08:15 ص',
      meta: [['السعر', '615,000 ج'], ['القسم', 'سيارات'], ['المنطقة', 'مركز الرياض'], ['الحالة', 'مستعمل — جيدة']],
      docs: [{ label: 'صورة الإعلان 1' }, { label: 'صورة الإعلان 2' }] },
    { id: 'l2', type: 'listing', typeLabel: 'إعلان', title: 'عباية بيتي — تطريز', sub: 'إعلان سوق — البائعة: أم مريم — 01033334444', time: 'أمس 5:20 م',
      meta: [['السعر', '1,500 ج'], ['القسم', 'ملابس'], ['المنطقة', 'مركز الرياض'], ['الحالة', 'جديد']],
      docs: [{ label: 'صورة الإعلان 1' }] },
    { id: 'pr1', type: 'product', typeLabel: 'منتج', title: 'كريم مرطب للبشرة 100 مل', sub: 'عرض منتج — صيدلية الشفاء', time: 'اليوم 07:50 ص',
      meta: [['السعر', '85 ج (كان 110 ج)'], ['الماركة', 'نيفيا'], ['القسم', 'عناية شخصية']],
      docs: [{ label: 'صورة المنتج' }] },
    { id: 'x1', type: 'exchange', typeLabel: 'تبادل', title: 'علبة دواء — خصم 20%', sub: 'سوق تبادل بين الصيدليات — صيدلية الحياة', time: 'أمس 3:40 م',
      meta: [['الكمية', '12 علبة'], ['الصلاحية', '2027-03'], ['السعر', '45 ج بدل 60 ج']],
      docs: [{ label: 'صورة العلبة' }] },
    { id: 't1', type: 'topup', typeLabel: 'شحن', title: 'شحن محفظة مندوب — 500 ج', sub: 'أحمد محمد — 01012345678', time: 'اليوم 06:30 ص',
      meta: [['المبلغ', '500 ج'], ['مرجع التحويل', '4821-77'], ['ملاحظة', 'تحويل من محفظة فودافون كاش']],
      docs: [] },
    { id: 'q1', type: 'quote', typeLabel: 'عرض سعر', title: 'عرض سعر — سباكة (تسريب حوض)', sub: 'المقدم: محمد ع. — العميل: «جارة 214»', time: 'أمس 9:05 م',
      meta: [['السعر', '350 ج'], ['المنطقة', 'مركز الرياض'], ['ملاحظة المقدم', 'شامل قطع الغيار']],
      docs: [] },
    { id: 'r1', type: 'rx', typeLabel: 'رد روشتة', title: 'رد روشتة #1042', sub: 'صيدلية النور — العميل: «عميل 88»', time: 'اليوم 11:05 ص',
      meta: [['الإجمالي', '120 ج'], ['الحالة', 'متوفر بالكامل'], ['الرد', 'متوفر — التوصيل خلال ساعة']],
      docs: [{ label: 'صورة الروشتة' }] },
    { id: 'v1', type: 'verification', typeLabel: 'توثيق هوية', title: 'توثيق هوية — «جدع 482»', sub: 'عضو الدايرة — طلب توثيق بالبطاقة', time: 'اليوم 10:45 ص',
      meta: [['الاسم', 'محمود س.'], ['المنطقة', 'مركز الرياض'], ['تاريخ الطلب', 'اليوم 09:00 ص']],
      docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }, { label: 'سيلفي' }] }
  ],
  decided: [],
  activity: [
    { actor: 'المدير', action: 'اعتمد مندوب', target: 'أحمد محمد', detail: 'منطقة مركز الرياض', at: 'اليوم 11:20 ص' },
    { actor: 'المدير', action: 'رفض إعلان', target: 'هوندا سيفيك 2010', detail: 'السبب: صور غير واضحة', at: 'اليوم 10:40 ص' },
    { actor: 'موظف الإدارة', action: 'فعّل منطقة', target: 'قرية تجريبية أ', detail: 'أصبحت مفتوحة للدليفري', at: 'اليوم 09:15 ص' },
    { actor: 'المدير', action: 'وافق على شحن', target: 'مصطفى علي — 300 ج', detail: 'مرجع التحويل 9910-12', at: 'أمس 8:30 م' },
    { actor: 'المدير', action: 'نشر إعلان رئيسية', target: 'خصم 50% — بيتزا الأمير', detail: 'حتى نهاية الأسبوع', at: 'أمس 6:05 م' },
    { actor: 'موظف الإدارة', action: 'أوقف صيدلية', target: 'صيدلية الحياة', detail: 'السبب: شكوى عميل — قيد المراجعة', at: 'أمس 4:50 م' },
    { actor: 'المدير', action: 'عكس عمولة', target: 'طلب #4821', detail: 'أُعيدت 25 ج لمحفظة المندوب', at: 'أمس 2:10 م' },
    { actor: 'المدير', action: 'اعتمد رد روشتة', target: 'روشتة #1038', detail: 'صيدلية الشفاء — 95 ج', at: 'أمس 11:25 ص' },
    { actor: 'المدير', action: 'غيّر دور مستخدم', target: 'أحمد محمد', detail: 'من عميل إلى مندوب — POST /api/admin/users/u3/role', at: 'أمس 10:40 ص' },
    { actor: 'موظف الإدارة', action: 'وافق على شحن', target: 'مصطفى علي — 300 ج', detail: 'مرجع التحويل 9910-12', at: 'أمس 8:30 م' },
    { actor: 'المدير', action: 'فتح التوصيل لمحل', target: 'بيتزا الأمير', detail: 'delivery_enabled = true', at: 'أمس 7:15 م' },
    { actor: 'موظف الإدارة', action: 'حذف إعلان', target: 'غسالة أوتوماتيك', detail: 'السبب: بلاغان — صور مخالفة', at: 'أمس 6:45 م' },
    { actor: 'المدير', action: 'رفع عقوبة', target: '«جارة 88»', detail: 'الاستئناف اتقبل — إنذار', at: 'أمس 5:30 م' },
    { actor: 'موظف الإدارة', action: 'أضاف حملة رئيسية', target: 'عروض الصيدليات على روشتتك', detail: 'حتى نهاية الشهر', at: 'أمس 3:20 م' },
    { actor: 'المدير', action: 'عدّل عمولة الدليفري', target: 'عمولة لاقينو', detail: 'من 5% إلى 5% — بدون تغيير', at: 'أمس 1:00 م' },
    { actor: 'موظف الإدارة', action: 'قفل منطقة', target: 'قرية تجريبية ب', detail: 'مقفولة — مفيش طلبات جديدة', at: 'أمس 11:50 ص' },
    { actor: 'المدير', action: 'اعتمد صيدلية', target: 'صيدلية الحياة', detail: 'منطقة دسوق — مشاركة في التوزيع', at: 'أول أمس 9:10 م' }
  ],
  totals: { users: 1248, couriers: 86, pharmacies: 42, listings: 312, orders24: 57 },
  circle: {
    moderation: [
      { id: 'm1', author: '«جار 117»', text: 'محتاج سباك ضروري النهاردة، اللي يعرف حد كويس يبعتلي رقمه.', reason: 'بلاغ: محتوى غير لائق', time: 'اليوم 10:30 ص' },
      { id: 'm2', author: '«جدعة 233»', text: 'عندي كرسي أطفال مستعمل بحالة كويسة، اللي محتاجه يكلمني.', reason: 'بلاغ: طلب مكرر', time: 'أمس 7:20 م' },
      { id: 'm3', author: '«جار 90»', text: 'خبر: بكرة في حملة نظافة في شارع الجلاء من 9 الصبح.', reason: 'بلاغ: معلومات مضللة', time: 'أمس 5:10 م' }
    ],
    penalties: [
      { id: 'pn1', member: '«جار 117»', reason: 'إزعاج متكرر في الطلبات', dur: 'إيقاف 3 أيام', status: 'سارية', appeal: 'استئناف بانتظار القرار' },
      { id: 'pn2', member: '«جدع 305»', reason: 'معلومات مضللة في إعلان', dur: 'خصم 20 نقطة', status: 'سارية', appeal: 'لا يوجد استئناف' },
      { id: 'pn3', member: '«جارة 88»', reason: 'إلغاء طلب بعد القبول', dur: 'إنذار', status: 'منتهية', appeal: 'الاستئناف اتقبل' }
    ],
    ladder: [
      { title: 'جار', points: 0, invites: 2 }, { title: 'جدع', points: 30, invites: 5 },
      { title: 'ابن بلد', points: 100, invites: 10 }, { title: 'سَنَد', points: 200, invites: 10 }
    ],
    members: [
      { name: '«جدعة 482»', points: 245, title: 'سَنَد', ops: 34 },
      { name: '«جدع 317»', points: 120, title: 'ابن بلد', ops: 18 },
      { name: '«جارة 214»', points: 42, title: 'جدع', ops: 7 },
      { name: '«جار 156»', points: 18, title: 'جار', ops: 3 }
    ],
    verification: [
      { id: 'cv1', member: '«جدع 482»', name: 'محمود س.', region: 'مركز الرياض', time: 'اليوم 09:00 ص', docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }, { label: 'سيلفي' }] },
      { id: 'cv2', member: '«جدعة 233»', name: 'أم مريم', region: 'مركز الرياض', time: 'أمس 6:40 م', docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }, { label: 'سيلفي' }] },
      { id: 'cv3', member: '«جار 90»', name: 'علي ح.', region: 'قرية تجريبية أ', time: 'أمس 4:15 م', docs: [{ label: 'بطاقة — الوجه' }, { label: 'بطاقة — الظهر' }] }
    ],
    invites: { codeLen: 8, expiryDays: 7, maxPerMember: 5, dailyLimit: 1, maxValue: 500 },
    regions: [
      { id: 'rg1', name: 'مركز الرياض', status: 'open' },
      { id: 'rg2', name: 'قرية تجريبية أ', status: 'open' },
      { id: 'rg3', name: 'قرية تجريبية ب', status: 'closed' },
      { id: 'rg4', name: 'دسوق', status: 'open' }
    ]
  },
  settings: {
    delivery: {
      provider: true, shop: false,
      shops: [
        { id: 'sh1', name: 'بيتزا الأمير', enabled: false },
        { id: 'sh2', name: 'كبابجي الرياض', enabled: false },
        { id: 'sh3', name: 'برجر ستيشن', enabled: false },
        { id: 'sh4', name: 'شاورما زمان', enabled: false }
      ],
      pharmacies: [
        { id: 'ph1', name: 'صيدلية النور', distribution: false },
        { id: 'ph2', name: 'صيدلية الشفاء', distribution: false },
        { id: 'ph3', name: 'صيدلية الحياة', distribution: false }
      ]
    },
    commission: { type: 'percent', value: 5 },
    fees: [
      { region: 'مركز الرياض', fee: 10 }, { region: 'دسوق', fee: 15 }, { region: 'قرية تجريبية أ', fee: 12 }
    ],
    fcm: { configured: true, devices: 128 },
    limits: { autoConfirm: 24, stockFresh: 24, offerTimeout: 60, searchTimeout: 120, heartbeat: 90, maxPendingTopups: 3 },
    rx: { mode: 'manual', claim: false, routing: 'direct', claimTimeout: 10, totalTimeout: 60 }
  },
  orders: [
    { id: 'o4821', num: '#4821', shop: 'بيتزا الأمير', kind: 'مطعم', customer: 'عميل 88', courier: 'أحمد محمد', region: 'مركز الرياض', status: 'picked', fare: 25, total: 190, time: 'اليوم 11:20 ص',
      items: [['بيتزا مارجريتا', 110], ['فطيرة ×2', 80]],
      steps: [['جديد', 'اليوم 10:55 ص'], ['مقبول', 'اليوم 11:00 ص'], ['تم التجهيز', 'اليوم 11:15 ص'], ['تم الاستلام', 'اليوم 11:20 ص']] },
    { id: 'o4822', num: '#4822', shop: 'برجر ستيشن', kind: 'مطعم', customer: 'عميلة 214', courier: 'مصطفى علي', region: 'دسوق', status: 'accepted', fare: 30, total: 240, time: 'اليوم 10:45 ص',
      items: [['برجر دبل', 140], ['بطاطس', 40], ['مشروب', 60]],
      steps: [['جديد', 'اليوم 10:30 ص'], ['مقبول', 'اليوم 10:45 ص']] },
    { id: 'o4823', num: '#4823', shop: 'صيدلية النور', kind: 'روشتة', customer: 'عميل 117', courier: 'أحمد محمد', region: 'مركز الرياض', status: 'ready', fare: 15, total: 120, time: 'اليوم 10:20 ص',
      items: [['روشتة #1042', 120]],
      steps: [['جديد', 'اليوم 09:50 ص'], ['مقبول', 'اليوم 10:00 ص'], ['تم التجهيز', 'اليوم 10:20 ص']] },
    { id: 'o4824', num: '#4824', shop: 'كبابجي الرياض', kind: 'مطعم', customer: 'عميل 305', courier: '', region: 'قرية تجريبية أ', status: 'new', fare: 0, total: 175, time: 'اليوم 09:30 ص',
      items: [['كباب مشكل', 175]],
      steps: [['جديد', 'اليوم 09:30 ص']] },
    { id: 'o4825', num: '#4825', shop: 'شاورما زمان', kind: 'مطعم', customer: 'عميلة 90', courier: 'أحمد محمد', region: 'مركز الرياض', status: 'rejected', fare: 20, total: 95, time: 'أمس 8:40 م',
      items: [['شاورما فراخ', 95]],
      steps: [['جديد', 'أمس 8:10 م'], ['مرفوض', 'أمس 8:40 م']] },
    { id: 'o4826', num: '#4826', shop: 'بيتزا الأمير', kind: 'مطعم', customer: 'عميل 156', courier: 'مصطفى علي', region: 'مركز الرياض', status: 'ready', fare: 25, total: 320, time: 'اليوم 11:05 ص',
      items: [['بيتزا خضار', 130], ['بيتزا فراخ', 190]],
      steps: [['جديد', 'اليوم 10:40 ص'], ['مقبول', 'اليوم 10:50 ص'], ['تم التجهيز', 'اليوم 11:05 ص']] }
  ],
  rxOrders: [
    { id: 'rx1042', num: '#1042', pharmacy: 'صيدلية النور', customer: 'عميل 88', total: 120, status: 'approved', note: 'متوفر بالكامل — التوصيل خلال ساعة', time: 'اليوم 11:05 ص' },
    { id: 'rx1043', num: '#1043', pharmacy: 'صيدلية الشفاء', customer: 'عميلة 214', total: 85, status: 'pending', note: 'متوفر جزئي — صنف واحد ناقص', time: 'اليوم 10:30 ص' },
    { id: 'rx1044', num: '#1044', pharmacy: 'صيدلية الحياة', customer: 'عميل 117', total: 0, status: 'forwarded', note: 'غير متوفر — اتحوّلت لصيدلية النور', time: 'أمس 6:20 م' }
  ],
  svcReqs: [
    { id: 'sv1', title: 'سباكة — تسريب حوض', customer: '«جارة 214»', provider: 'محمد ع.', price: 350, status: 'quote', region: 'مركز الرياض', time: 'أمس 9:05 م' },
    { id: 'sv2', title: 'كهرباء — تركيب مروحة', customer: '«جار 117»', provider: 'علي ح.', price: 200, status: 'accepted', region: 'مركز الرياض', time: 'أمس 7:40 م' },
    { id: 'sv3', title: 'نقل أثاث — شقة دور تالت', customer: '«جدع 305»', provider: 'مصطفى ك.', price: 500, status: 'dispute', region: 'دسوق', time: 'أمس 5:15 م' }
  ],
  disputes: [
    { id: 'd1', title: 'نزاع أجرة — طلب #4825', parties: 'عميلة 90 × أحمد محمد', reason: 'العميلة شايفة الأجرة أعلى من المتفق عليه', status: 'open', time: 'أمس 8:50 م' },
    { id: 'd2', title: 'تأخير نقل أثاث — «جدع 305»', parties: '«جدع 305» × مصطفى ك.', reason: 'وصل متأخر ساعتين عن الموعد', status: 'open', time: 'أمس 6:00 م' }
  ],
  quotes: [
    { id: 'q1', title: 'عرض سعر — سباكة (تسريب حوض)', provider: 'محمد ع.', customer: '«جارة 214»', price: 350, status: 'pending', time: 'أمس 9:05 م' },
    { id: 'q2', title: 'عرض سعر — كهرباء (تركيب مروحة)', provider: 'علي ح.', customer: '«جار 117»', price: 200, status: 'approved', time: 'أمس 7:40 م' }
  ],
  partners: {
    doctors: [
      { id: 'dr1', name: 'د. أحمد سامي', spec: 'باطنة', region: 'مركز الرياض', status: 'approved' },
      { id: 'dr2', name: 'د. منى حسن', spec: 'أطفال', region: 'دسوق', status: 'approved' },
      { id: 'dr3', name: 'د. كريم علي', spec: 'أسنان', region: 'مركز الرياض', status: 'pending' }
    ],
    labs: [
      { id: 'lb1', name: 'معمل النور', region: 'مركز الرياض', status: 'approved' },
      { id: 'lb2', name: 'معمل الشفاء', region: 'مركز الرياض', status: 'approved' },
      { id: 'lb3', name: 'معمل الحياة', region: 'دسوق', status: 'pending' }
    ],
    services: [
      { id: 'svc1', name: 'سباكة', providers: 4 }, { id: 'svc2', name: 'كهرباء', providers: 3 },
      { id: 'svc3', name: 'نقل أثاث', providers: 2 }, { id: 'svc4', name: 'تنظيف', providers: 5 }
    ],
    couriers: [
      { id: 'cu1', name: 'أحمد محمد', phone: '01012345678', region: 'مركز الرياض', status: 'approved', wallet: 1250, rating: 4.9, reviews: 86 },
      { id: 'cu2', name: 'مصطفى علي', phone: '01098765432', region: 'دسوق', status: 'approved', wallet: 800, rating: 4.7, reviews: 54 },
      { id: 'cu3', name: 'محمود س.', phone: '01055554444', region: 'مركز الرياض', status: 'pending', wallet: 0, rating: 0, reviews: 0 }
    ]
  },
  marketData: {
    listings: [
      { id: 'ml1', title: 'هوندا سيتي 2016', seller: 'أحمد س.', price: '615,000 ج', cat: 'سيارات', region: 'مركز الرياض', status: 'pending', reports: 0, featured: false, featuredDaysLeft: 0 },
      { id: 'ml2', title: 'عباية بيتي — تطريز', seller: 'أم مريم', price: '1,500 ج', cat: 'ملابس', region: 'مركز الرياض', status: 'approved', reports: 0, featured: true, featuredDaysLeft: 5 },
      { id: 'ml3', title: 'آيفون 13 — 128 جيجا', seller: 'عميل 156', price: '18,000 ج', cat: 'أجهزة', region: 'دسوق', status: 'pending', reports: 1, featured: false, featuredDaysLeft: 0 },
      { id: 'ml4', title: 'غسالة أوتوماتيك', seller: 'عميلة 90', price: '4,500 ج', cat: 'أجهزة', region: 'مركز الرياض', status: 'approved', reports: 2, featured: true, featuredDaysLeft: 12 }
    ],
    offers: [
      { id: 'of1', title: 'كريم مرطب للبشرة 100 مل', pharmacy: 'صيدلية الشفاء', price: '85 ج (كان 110 ج)', status: 'pending' },
      { id: 'of2', title: 'بانادول إكسترا — 24 قرص', pharmacy: 'صيدلية النور', price: '45 ج', status: 'approved' },
      { id: 'of3', title: 'فيتامين سي 1000 — 10 أقراص', pharmacy: 'صيدلية الحياة', price: '60 ج (كان 75 ج)', status: 'pending' }
    ],
    exchange: [
      { id: 'ex1', title: 'علبة دواء — خصم 20%', pharmacy: 'صيدلية الحياة', qty: '12 علبة', price: '45 ج بدل 60 ج', status: 'active', reports: 0 },
      { id: 'ex2', title: 'شرائط قياس سكر — خصم 15%', pharmacy: 'صيدلية النور', qty: '8 علب', price: '120 ج بدل 140 ج', status: 'active', reports: 1 },
      { id: 'ex3', title: 'كريم واقي شمس — خصم 30%', pharmacy: 'صيدلية الشفاء', qty: '5 علب', price: '90 ج بدل 130 ج', status: 'taken', reports: 0 }
    ],
    chatReports: [
      { id: 'cr1', title: 'بلاغ على محادثة — إعلان «آيفون 13»', reporter: 'عميل 156', reason: 'البائع طلب تحويل فلوس قبل المعاينة', status: 'open', time: 'اليوم 09:15 ص' },
      { id: 'cr2', title: 'بلاغ على محادثة — إعلان «غسالة أوتوماتيك»', reporter: 'عميلة 90', reason: 'ألفاظ غير لائقة', status: 'open', time: 'أمس 7:00 م' }
    ],
    homeSections: [
      { id: 'hs1', name: 'المطاعم', on: true }, { id: 'hs2', name: 'السوق', on: true },
      { id: 'hs3', name: 'الصيدلية', on: true }, { id: 'hs4', name: 'التوصيل', on: true },
      { id: 'hs5', name: 'خضار وفواكه', on: true }, { id: 'hs6', name: 'حلويات', on: false }
    ],
    campaigns: [
      { id: 'cp1', title: 'خصم 50% — بيتزا الأمير', dest: 'المطاعم', active: true, until: 'حتى نهاية الأسبوع' },
      { id: 'cp2', title: 'عروض الصيدليات على روشتتك', dest: 'الصيدلية', active: true, until: 'حتى نهاية الشهر' }
    ],
    categories: [
      { name: 'سيارات', count: 48 }, { name: 'ملابس', count: 96 }, { name: 'أجهزة', count: 72 },
      { name: 'موبايلات', count: 54 }, { name: 'أثاث', count: 42 }
    ]
  },
  money: {
    topups: [
      { id: 'tp1', courier: 'أحمد محمد', amount: 500, ref: '4821-77', note: 'تحويل من محفظة فودافون كاش', status: 'pending', time: 'اليوم 06:30 ص' },
      { id: 'tp2', courier: 'مصطفى علي', amount: 300, ref: '9910-12', note: 'تحويل بنكي', status: 'approved', time: 'أمس 8:30 م' },
      { id: 'tp3', courier: 'محمود س.', amount: 200, ref: '7710-55', note: 'تحويل من محفظة فودافون كاش', status: 'rejected', time: 'أمس 4:00 م' }
    ],
    wallets: [
      { id: 'w1', courier: 'أحمد محمد', balance: 1250, txs: [['عمولة طلب #4821', '+25 ج'], ['شحن محفظة', '+500 ج'], ['سحب', '−200 ج']] },
      { id: 'w2', courier: 'مصطفى علي', balance: 800, txs: [['عمولة طلب #4822', '+30 ج'], ['شحن محفظة', '+300 ج']] },
      { id: 'w3', courier: 'محمود س.', balance: 0, txs: [] }
    ]
  },
  regionTree: [
    { id: 'r1', name: 'كفر الشيخ', level: 'محافظة', status: 'open', lat: 31.11, lng: 30.94, children: [
      { id: 'r2', name: 'مركز الرياض', level: 'مركز', status: 'open', lat: 31.10, lng: 30.95, children: [
        { id: 'r3', name: 'قرية تجريبية أ', level: 'قرية', status: 'open', lat: 31.12, lng: 30.96, children: [] },
        { id: 'r4', name: 'قرية تجريبية ب', level: 'قرية', status: 'closed', lat: 31.08, lng: 30.93, children: [] }
      ]},
      { id: 'r5', name: 'دسوق', level: 'مركز', status: 'open', lat: 31.13, lng: 30.65, children: [] }
    ]}
  ],
  usersList: [
    { id: 'u1', name: 'مدير لاقينو', phone: '01000000001', role: 'admin', roleLabel: 'مدير', region: '—', status: 'active' },
    { id: 'u2', name: 'موظف الإدارة', phone: '01000000002', role: 'staff', roleLabel: 'موظف', region: 'مركز الرياض', status: 'active' },
    { id: 'u3', name: 'أحمد محمد', phone: '01012345678', role: 'courier', roleLabel: 'مندوب', region: 'مركز الرياض', status: 'active' },
    { id: 'u4', name: '«جدعة 482»', phone: '01033334444', role: 'customer', roleLabel: 'عميل', region: 'مركز الرياض', status: 'active' },
    { id: 'u5', name: 'صيدلية النور', phone: '01055556666', role: 'medical_provider', roleLabel: 'صيدلية', region: 'مركز الرياض', status: 'active' },
    { id: 'u6', name: 'محمود س.', phone: '01055554444', role: 'courier', roleLabel: 'مندوب', region: 'مركز الرياض', status: 'pending' }
  ]
};

/* ============ التوجيه (hash router) ============ */
const ROUTES = {
  overview: { label: 'نظرة عامة', render: renderOverview },
  approvals: { label: 'الموافقات', render: renderApprovals },
  orders: { label: 'الطلبات والتشغيل', render: renderOrders },
  partners: { label: 'الشركاء', render: renderPartners },
  market: { label: 'السوق والمحتوى', render: renderMarket },
  circle: { label: 'الدايرة', render: renderCircle },
  money: { label: 'المال', render: renderMoney },
  regions: { label: 'المناطق', render: renderRegions },
  users: { label: 'المستخدمون والصلاحيات', render: renderUsers },
  settings: { label: 'الإعدادات', render: renderSettings },
  reports: { label: 'التقارير والسجل', render: renderReports }
};
const APPROVAL_TYPES = [
  ['all', 'الكل'], ['courier', 'مندوب'], ['pharmacy', 'صيدلية'], ['shop', 'محل'],
  ['listing', 'إعلان'], ['product', 'منتج'], ['exchange', 'تبادل'], ['topup', 'شحن'],
  ['quote', 'عرض سعر'], ['rx', 'رد روشتة'], ['verification', 'توثيق هوية']
];
const CIRCLE_TABS = [
  ['moderation', 'إشراف المحتوى'], ['penalties', 'العقوبات'], ['trust', 'نقاط الثقة'],
  ['verification', 'مراجعة التوثيق'], ['invites', 'إعدادات الدعوات والحدود'], ['regions', 'فتح/قفل المناطق']
];

let state = { route: 'overview', demo: '', q: '', filter: 'all', circleTab: 'moderation',
  sub: { orders: 'orders', partners: 'pharmacies', market: 'listings' },
  orderFilter: 'all', orderId: '', usersQ: '', logQ: '', logFilter: 'all', matrixRole: 'admin' };
let renderTimer = null;

function parseHash() {
  const h = location.hash.replace(/^#\/?/, '');
  const [path, qs] = h.split('?');
  const params = new URLSearchParams(qs || '');
  return { route: path || 'overview', params };
}
function go(route) { location.hash = '#/' + route; }
function pendingCount() { return DB.approvals.length; }
function circlePending() { return DB.circle.verification.length + DB.circle.moderation.length; }
function updateCounts() {
  $('#pendingCount').textContent = pendingCount();
  $$('[data-count="approvals"]').forEach(el => { el.textContent = pendingCount() || ''; });
  $$('[data-count="circle"]').forEach(el => { el.textContent = circlePending() || ''; });
}

function loadingHTML(text) {
  return '<div class="card state-card"><div class="spinner" role="progressbar" aria-label="جارٍ التحميل"></div><b>' + esc(text) + '</b><p class="muted small">لحظات…</p></div>';
}
function errorHTML(title) {
  return '<div class="card state-card"><div class="err-ic">!</div><h2>' + esc(title) + '</h2>' +
    '<p class="muted">حصل خطأ في تحميل البيانات. اتأكد من الاتصال وحاول تاني.</p>' +
    '<button class="btn" data-action="retry">إعادة المحاولة</button></div>';
}
function emptyHTML(title, text, action) {
  return '<div class="card state-card"><div class="empty-ic">○</div><h2>' + esc(title) + '</h2>' +
    '<p class="muted">' + esc(text) + '</p>' + (action || '') + '</div>';
}

function render() {
  const { route, params } = parseHash();
  state.route = ROUTES[route] ? route : 'overview';
  state.demo = params.get('demo') || '';
  state.q = params.get('q') || '';
  if (params.get('tab') && CIRCLE_TABS.some(t => t[0] === params.get('tab'))) state.circleTab = params.get('tab');
  $$('.nav-item').forEach(b => b.classList.toggle('on', b.dataset.route === state.route));
  $('#crumb').innerHTML = 'لوحة الأدمن / <b>' + esc(ROUTES[state.route].label) + '</b>';
  $('#app').classList.remove('nav-open');
  const view = $('#view');
  view.innerHTML = loadingHTML('جارٍ تحميل «' + ROUTES[state.route].label + '»…');
  clearTimeout(renderTimer);
  renderTimer = setTimeout(renderContent, 450);
  updateCounts();
}
function renderContent() {
  const view = $('#view');
  if (state.demo === 'error') { view.innerHTML = errorHTML('تعذّر تحميل «' + ROUTES[state.route].label + '»'); return; }
  if (state.demo === 'empty') { view.innerHTML = emptyHTML('مفيش بيانات', 'مفيش بيانات لعرضها في «' + ROUTES[state.route].label + '» دلوقتي.'); return; }
  const r = ROUTES[state.route];
  view.innerHTML = r.render();
}

/* ============ نظرة عامة ============ */
function renderOverview() {
  const byType = {};
  DB.approvals.forEach(a => { byType[a.type] = (byType[a.type] || 0) + 1; });
  const t = DB.totals;
  const cards = [
    { n: pendingCount(), l: 'قرارات معلّقة', s: 'موافقات بانتظارك', cls: 'warn', go: 'approvals' },
    { n: t.orders24, l: 'توصيل آخر 24 ساعة', s: 'طلبات مكتملة وجارية', cls: 'ok', go: 'orders' },
    { n: t.users, l: 'المستخدمون', s: 'حسابات مسجلة', cls: '', go: 'users' },
    { n: t.couriers, l: 'مندوبون معتمدون', s: 'شغالين في المناطق', cls: '', go: 'approvals' },
    { n: t.pharmacies, l: 'صيدليات معتمدة', s: 'مشاركة في التوزيع', cls: '', go: 'approvals' },
    { n: t.listings, l: 'إعلانات منشورة', s: 'في سوق لاقينو', cls: '', go: 'market' },
    { n: byType.rx || 0, l: 'ردود روشتات معلّقة', s: 'بانتظار الاعتماد', cls: 'warn', go: 'approvals' },
    { n: circlePending(), l: 'الدايرة بانتظارك', s: 'توثيق + إشراف محتوى', cls: 'warn', go: 'circle' }
  ];
  const shortcuts = [
    { route: 'approvals', ic: '<path d="M9 11.5 11 14l4.5-5M12 2 4 5.5v5.6c0 5 3.4 8.6 8 10.4 4.6-1.8 8-5.4 8-10.4V5.5Z"/>', t: 'الموافقات', s: pendingCount() + ' بند بانتظار القرار' },
    { route: 'circle', ic: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3.5"/>', t: 'الدايرة', s: 'إشراف، عقوبات، توثيق، دعوات' },
    { route: 'settings', ic: '<circle cx="12" cy="12" r="3.2"/><path d="M19 12a7 7 0 0 0-.14-1.4l2-1.55-2-3.46-2.36.95a7 7 0 0 0-2.42-1.4L13.7 2.6h-3.4l-.38 2.54a7 7 0 0 0-2.42 1.4l-2.36-.95-2 3.46 2 1.55a7 7 0 0 0 0 2.8l-2 1.55 2 3.46 2.36-.95a7 7 0 0 0 2.42 1.4l.38 2.54h3.4l.38-2.54a7 7 0 0 0 2.42-1.4l2.36.95 2-3.46-2-1.55c.1-.45.14-.92.14-1.4Z"/>', t: 'الإعدادات', s: 'دليفري، عمولة، حدود، توجيه روشتات' },
    { route: 'reports', ic: '<path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/>', t: 'التقارير والسجل', s: 'إحصائيات + سجل نشاط (audit_log)' }
  ];
  return '<div class="page-head"><div><h1>نظرة عامة</h1>' +
    '<p>كل اللي مستني قرارك في مكان واحد — الموافقات، الدايرة، والأرقام العامة.</p></div>' +
    '<div class="spacer"></div><button class="btn navy" data-action="goto" data-route="approvals">افتح طابور الموافقات (' + pendingCount() + ')</button></div>' +
    '<div class="stat-grid">' + cards.map(c =>
      '<div class="stat ' + c.cls + '"><div class="num">' + c.n + '</div><div class="lbl">' + esc(c.l) + '</div><div class="sub">' + esc(c.s) + '</div>' +
      '<button class="btn ghost sm go" data-action="goto" data-route="' + c.go + '">افتح</button></div>').join('') + '</div>' +
    '<div class="grid c2">' +
    '<div class="card"><h2>آخر النشاط</h2>' +
    '<p class="small muted">من جدول audit_log (actor, action, target, detail, at) — شاشة السجل الكاملة في «التقارير والسجل».</p>' +
    '<div class="feed">' + DB.activity.map(a =>
      '<div class="feed-item"><span class="feed-dot"></span><div><b>' + esc(a.actor) + '</b> ' + esc(a.action) + ' — <b>' + esc(a.target) + '</b><br><small class="muted">' + esc(a.detail) + '</small><div class="t">' + esc(a.at) + '</div></div></div>').join('') +
    '</div></div>' +
    '<div class="card"><h2>اختصارات</h2>' +
    '<div class="grid c2">' + shortcuts.map(s =>
      '<button class="shortcut" data-action="goto" data-route="' + s.route + '"><span class="ic"><svg viewBox="0 0 24 24">' + s.ic + '</svg></span><span><b>' + esc(s.t) + '</b><small>' + esc(s.s) + '</small></span></button>').join('') +
    '</div><p class="small muted" style="margin-top:12px">تلميح: جرّب <b>#/approvals?demo=error</b> أو <b>#/approvals?demo=empty</b> في شريط العنوان عشان تشوف حالتي الخطأ والفراغ.</p></div>' +
    '</div>';
}

/* ============ الموافقات ============ */
function filteredApprovals() {
  let list = DB.approvals.slice();
  if (state.filter !== 'all') list = list.filter(a => a.type === state.filter);
  if (state.q) {
    const q = state.q.trim();
    list = list.filter(a => (a.title + ' ' + a.sub + ' ' + a.typeLabel).includes(q));
  }
  return list;
}
function docIcon() {
  return '<svg viewBox="0 0 24 24"><path d="M6 2h9l5 5v15H6zM14 2v6h6M9 13h7M9 17h7"/></svg>';
}
function decisionCard(a, ctx) {
  const docs = a.docs && a.docs.length
    ? '<div class="docs">' + a.docs.map(d => '<div class="doc"><div class="thumb">' + docIcon() + '</div><div class="cap">' + esc(d.label) + '</div></div>').join('') + '</div>'
    : '';
  return '<div class="card dec-card" id="card-' + a.id + '">' +
    '<div class="dec-head"><div class="ttl"><b>' + esc(a.title) + '</b> <span class="badge-type">' + esc(a.typeLabel) + '</span> ' +
    '<small>' + esc(a.sub) + ' · ' + esc(a.time) + '</small></div></div>' +
    '<div class="dec-meta">' + a.meta.map(m => '<div><small>' + esc(m[0]) + '</small><b>' + esc(m[1]) + '</b></div>').join('') + '</div>' +
    docs +
    '<div class="dec-actions">' +
    '<button class="btn" data-action="approve" data-id="' + a.id + '" data-ctx="' + ctx + '">اعتماد</button>' +
    '<button class="btn danger" data-action="reject-toggle" data-id="' + a.id + '">رفض</button>' +
    '<div class="reason-box" id="reason-' + a.id + '"><textarea id="reason-text-' + a.id + '" maxlength="300" placeholder="سبب الرفض (إلزامي — 3 حروف على الأقل، هيوصل لصاحب الطلب)"></textarea>' +
    '<div class="row" style="margin-top:8px"><button class="btn danger sm" data-action="reject-confirm" data-id="' + a.id + '" data-ctx="' + ctx + '">تأكيد الرفض</button>' +
    '<button class="btn ghost sm" data-action="reject-cancel" data-id="' + a.id + '">إلغاء</button></div></div>' +
    '</div></div>';
}
function approvalsListHTML() {
  const list = filteredApprovals();
  if (!list.length) {
    return emptyHTML('مفيش موافقات معلّقة',
      state.q ? 'مفيش نتائج مطابقة لـ «' + state.q + '».' : (state.filter === 'all' ? 'كل الطلبات اتراجعت — مفيش حاجة مستنية قرارك.' : 'مفيش طلبات من النوع ده معلّقة دلوقتي.'),
      state.q || state.filter !== 'all' ? '<button class="btn navy" data-action="clear-filter">عرض الكل</button>' : '');
  }
  return list.map(a => decisionCard(a, 'approvals')).join('');
}
function renderApprovals() {
  const chips = APPROVAL_TYPES.map(([k, label]) => {
    const n = k === 'all' ? DB.approvals.length : DB.approvals.filter(a => a.type === k).length;
    return '<button class="chip' + (state.filter === k ? ' on' : '') + '" data-action="filter" data-filter="' + k + '">' + esc(label) + ' <span class="n">(' + n + ')</span></button>';
  }).join('');
  return '<div class="page-head"><div><h1>الموافقات</h1>' +
    '<p>طابور واحد لكل القرارات: مندوب، صيدلية، محل، إعلان، منتج، تبادل، شحن، عرض سعر، رد روشتة، توثيق هوية. الاعتماد أو الرفض بيحدّث العدّاد فوق فورًا.</p></div>' +
    '<div class="spacer"></div><span class="pill">' + pendingCount() + ' معلّق</span></div>' +
    '<div class="filters">' + chips + '</div>' +
    (state.q ? '<p class="small muted">نتائج البحث عن «' + esc(state.q) + '» — <button class="btn ghost sm" data-action="clear-filter">مسح البحث</button></p>' : '') +
    '<div id="apprList">' + approvalsListHTML() + '</div>';
}

/* ============ الدايرة ============ */
function circleTabBar() {
  return '<div class="tabs" role="tablist">' + CIRCLE_TABS.map(([k, label]) => {
    let extra = '';
    if (k === 'verification' && DB.circle.verification.length) extra = ' <span class="badge-unread">' + DB.circle.verification.length + '</span>';
    if (k === 'moderation' && DB.circle.moderation.length) extra = ' <span class="badge-unread">' + DB.circle.moderation.length + '</span>';
    return '<button class="tab' + (state.circleTab === k ? ' on' : '') + '" role="tab" data-action="circle-tab" data-tab="' + k + '">' + esc(label) + extra + '</button>';
  }).join('') + '</div>';
}
function renderCircle() {
  let body = '';
  if (state.circleTab === 'moderation') body = circleModeration();
  else if (state.circleTab === 'penalties') body = circlePenalties();
  else if (state.circleTab === 'trust') body = circleTrust();
  else if (state.circleTab === 'verification') body = circleVerification();
  else if (state.circleTab === 'invites') body = circleInvites();
  else if (state.circleTab === 'regions') body = circleRegions();
  return '<div class="page-head"><div><h1>الدايرة</h1>' +
    '<p>إشراف الدايرة كله في قسم واحد — مبني على community.py الموجود في السيرفر (عقوبات، ألقاب، توثيق، دعوات، بلاغات، استئنافات).</p></div></div>' +
    circleTabBar() + body;
}
function circleModeration() {
  if (!DB.circle.moderation.length) return emptyHTML('مفيش بلاغات', 'مفيش محتوى بانتظار الإشراف دلوقتي.');
  return DB.circle.moderation.map(m =>
    '<div class="card dec-card"><div class="dec-head"><div class="ttl"><b>' + esc(m.author) + '</b> ' +
    '<small>' + esc(m.time) + ' · ' + esc(m.reason) + '</small></div></div>' +
    '<p style="background:var(--bg);border-radius:12px;padding:12px;margin:10px 0">«' + esc(m.text) + '»</p>' +
    '<div class="dec-actions"><button class="btn navy" data-action="mod-keep" data-id="' + m.id + '">إبقاء المحتوى</button>' +
    '<button class="btn danger" data-action="mod-remove" data-id="' + m.id + '">حذف المحتوى</button></div></div>').join('');
}
function circlePenalties() {
  return '<div class="card"><h2>العقوبات</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>العضو</th><th>السبب</th><th>العقوبة</th><th>الحالة</th><th>الاستئناف</th><th></th></tr></thead><tbody>' +
    DB.circle.penalties.map(p => '<tr><td><b>' + esc(p.member) + '</b></td><td>' + esc(p.reason) + '</td><td>' + esc(p.dur) + '</td>' +
      '<td>' + (p.status === 'سارية' ? '<span class="badge-closed">سارية</span>' : '<span class="badge-open">منتهية</span>') + '</td>' +
      '<td>' + esc(p.appeal) + '</td>' +
      '<td><div class="row">' + (p.status === 'سارية' ? '<button class="btn ghost sm" data-action="pen-lift" data-id="' + p.id + '">رفع العقوبة</button>' : '') +
      (p.appeal === 'استئناف بانتظار القرار' ? '<button class="btn navy sm" data-action="pen-appeal" data-id="' + p.id + '">حسم الاستئناف</button>' : '') + '</div></td></tr>').join('') +
    '</tbody></table></div></div>' +
    '<p class="small muted">العقوبات والاستئنافات والترقية/التنزيل من community.py.</p>';
}
function circleTrust() {
  return '<div class="grid c2"><div class="card"><h2>سلّم الألقاب</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>اللقب</th><th>النقاط</th><th>الدعوات</th></tr></thead><tbody>' +
    DB.circle.ladder.map(l => '<tr><td><b>' + esc(l.title) + '</b></td><td>' + l.points + ' نقطة</td><td>' + l.invites + ' دعوات</td></tr>').join('') +
    '</tbody></table></div><p class="small muted">بتترقى لجدع تلقائي عند 30 نقطة.</p></div>' +
    '<div class="card"><h2>أعضاء بارزون</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>العضو</th><th>النقاط</th><th>اللقب</th><th>عمليات</th></tr></thead><tbody>' +
    DB.circle.members.map(m => '<tr><td><b>' + esc(m.name) + '</b></td><td>' + m.points + '</td><td><span class="badge-type">' + esc(m.title) + '</span></td><td>' + m.ops + '</td></tr>').join('') +
    '</tbody></table></div></div></div>' +
    '<p class="small muted">أوزان الثقة وحساب النقاط والترقية/التنزيل موجودة في community.py.</p>';
}
function circleVerification() {
  if (!DB.circle.verification.length) return emptyHTML('مفيش توثيق معلّق', 'كل طلبات التوثيق اتراجعت.');
  return DB.circle.verification.map(v => {
    const a = { id: v.id, type: 'verification', typeLabel: 'توثيق هوية', title: 'توثيق هوية — ' + v.member, sub: v.name + ' — ' + v.region, time: v.time,
      meta: [['العضو', v.member], ['الاسم', v.name], ['المنطقة', v.region]], docs: v.docs };
    return decisionCard(a, 'circle-verification');
  }).join('');
}
function circleInvites() {
  const iv = DB.circle.invites;
  return '<div class="card"><h2>إعدادات الدعوات والحدود</h2>' +
    '<p class="small muted">توليد الدعوات وقايمتها وإعداداتها موجودة في community.py — الإعدادات دي بتتحفظ على السيرفر.</p>' +
    '<div class="grid c2">' +
    '<div class="field"><label class="f" for="iv-len">طول كود الدعوة (حروف)</label><input type="number" id="iv-len" min="4" max="12" value="' + iv.codeLen + '"></div>' +
    '<div class="field"><label class="f" for="iv-exp">صلاحية الكود (أيام)</label><input type="number" id="iv-exp" min="1" max="30" value="' + iv.expiryDays + '"></div>' +
    '<div class="field"><label class="f" for="iv-max">أقصى دعوات لكل عضو</label><input type="number" id="iv-max" min="1" max="20" value="' + iv.maxPerMember + '"></div>' +
    '<div class="field"><label class="f" for="iv-day">طلب واحد في اليوم</label><select id="iv-day"><option value="1"' + (iv.dailyLimit === 1 ? ' selected' : '') + '>مفعّل — طلب واحد بس كل يوم</option><option value="0"' + (iv.dailyLimit !== 1 ? ' selected' : '') + '>مطفي</option></select></div>' +
    '<div class="field"><label class="f" for="iv-val">حد قيمة الطلب (ج)</label><input type="number" id="iv-val" min="100" max="5000" step="50" value="' + iv.maxValue + '"><small>أي طلب فوق الحد ده مش هيتنشر.</small></div>' +
    '</div><button class="btn" data-action="save-invites">حفظ الإعدادات</button></div>';
}
function circleRegions() {
  return '<div class="card"><h2>فتح/قفل المناطق</h2>' +
    '<p class="small muted">المنطقة المقفولة مش بيظهر فيها طلبات جديدة ولا دعوات — والفتح والقفل من community.py.</p>' +
    DB.circle.regions.map(r =>
      '<div class="switch-row"><div class="txt"><b>' + esc(r.name) + '</b><small>' + (r.status === 'open' ? 'مفتوحة — الطلبات والدعوات شغالة' : 'مقفولة — مفيش طلبات جديدة') + '</small></div>' +
      (r.status === 'open' ? '<span class="badge-open">مفتوحة</span>' : '<span class="badge-closed">مقفولة</span>') +
      '<label class="switch"><input type="checkbox" data-action="region-toggle" data-id="' + r.id + '"' + (r.status === 'open' ? ' checked' : '') + '><span class="slider"></span></label></div>').join('') +
    '</div>';
}

/* ============ الإعدادات ============ */
function renderSettings() {
  const d = DB.settings.delivery;
  const shopRows = d.shops.map(s =>
    '<div class="switch-row"><div class="txt"><b>' + esc(s.name) + '</b><small>سويتش الأدمن لكل محل — شغال على السيرفر (عمود delivery_enabled، أدمن بس)</small></div>' +
    (s.enabled ? '<span class="badge-open">التوصيل مفتوح</span>' : '<span class="badge-closed">التوصيل مقفول</span>') +
    '<label class="switch"><input type="checkbox" data-action="shop-delivery" data-id="' + s.id + '"' + (s.enabled ? ' checked' : '') + '><span class="slider"></span></label></div>').join('');
  const pharmRows = d.pharmacies.map(p =>
    '<div class="switch-row"><div class="txt"><b>' + esc(p.name) + '</b><small>مشاركة الصيدلية في التوزيع — بيتحكم فيها الأدمن (distribution_enabled)</small></div>' +
    (p.distribution ? '<span class="badge-open">مشاركة</span>' : '<span class="badge-closed">مش مشاركة</span>') +
    '<label class="switch"><input type="checkbox" data-action="pharm-distribution" data-id="' + p.id + '"' + (p.distribution ? ' checked' : '') + '><span class="slider"></span></label></div>').join('');
  return '<div class="page-head"><div><h1>الإعدادات</h1>' +
    '<p>كل مفاتيح التشغيل في منطقة واحدة: الدليفري، العمولة والرسوم، مفاتيح الخدمات، الحدود والمهل، توجيه الروشتات.</p></div></div>' +

  '<div class="card"><h2>سويتشات الدليفري</h2>' +
  '<div class="switch-row"><div class="txt"><b>دليفري الصيدليات (عام)</b><small>settings.provider_delivery_enabled — سويتش عام لكل الصيدليات المعتمدة</small></div>' +
  '<label class="switch"><input type="checkbox" data-action="delivery-global" data-key="provider"' + (d.provider ? ' checked' : '') + '><span class="slider"></span></label></div>' +
  '<div class="switch-row"><div class="txt"><b>دليفري المحلات (عام)</b><small>settings.shop_delivery_enabled — سويتش عام لكل المحلات المعتمدة</small></div>' +
  '<label class="switch"><input type="checkbox" data-action="delivery-global" data-key="shop"' + (d.shop ? ' checked' : '') + '><span class="slider"></span></label></div>' +
  '<h3 style="margin-top:16px">التوصيل لكل محل</h3>' + shopRows +
  '<h3 style="margin-top:16px">التوزيع لكل صيدلية</h3>' + pharmRows +
  '<div class="note"><b>زرار «اطلب توصيل»</b><br>الزرار ده لطلب الكيان نفسه — بيبعت عنوان المحل/الصيدلية المسجّل أوتوماتيك للتوصيل، من غير كتابة عنوان ولا خريطة. التوصيل لكل محل/صيدلية مقفول افتراضيًا والأدمن بيفتحه لكل كيان.</div>' +
  '<div class="note"><b>سويتش المالك ' + serverBadge() + '</b><br>' +
  '<div class="switch-row" style="border:0;padding-bottom:0"><div class="txt"><b>صاحب المحل/الصيدلية يفتح ويقفل التوصيل بنفسه</b><small>المالك لسه مش بيقدر يفتح/يقفل التوصيل بنفسه — التحكم حاليًا للأدمن بس.</small></div>' +
  '<label class="switch"><input type="checkbox" disabled><span class="slider"></span></label></div></div>' +
  '</div>' +

  '<div class="card"><h2>العمولة والرسوم</h2>' +
  '<div class="grid c2"><div class="field"><label class="f" for="cm-type">عمولة لاقينو على الدليفري</label>' +
  '<select id="cm-type"><option value="percent"' + (DB.settings.commission.type === 'percent' ? ' selected' : '') + '>نسبة % من الأجرة</option><option value="fixed"' + (DB.settings.commission.type === 'fixed' ? ' selected' : '') + '>مبلغ ثابت</option></select></div>' +
  '<div class="field"><label class="f" for="cm-val">القيمة</label><input type="number" id="cm-val" min="0" value="' + DB.settings.commission.value + '"><small>بتتطبق على الطلبات الجديدة بس.</small></div></div>' +
  '<p class="small"><b>إزاي بتظهر للعميل:</b> «المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط» — الكاش عند الاستلام لأجرة التوصيل بس.</p>' +
  '<h3>أجرة التوصيل حسب المنطقة</h3>' +
  '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المنطقة</th><th>الأجرة الافتراضية</th></tr></thead><tbody>' +
  DB.settings.fees.map(f => '<tr><td><b>' + esc(f.region) + '</b></td><td>' + f.fee + ' ج</td></tr>').join('') +
  '</tbody></table></div><small class="muted">الأجرة الافتراضية بس؛ المندوب يعدّلها والعميل يوافق عليها.</small></div>' +

  '<div class="card"><h2>مفاتيح الخدمات (FCM)</h2>' +
  '<p><b>' + (DB.settings.fcm.configured ? 'حساب خدمة Firebase موجود واجتاز الفحص الأولي' : 'حساب خدمة Firebase غير جاهز') + '</b></p>' +
  '<div class="stat-grid" style="grid-template-columns:repeat(2,1fr)"><div class="stat"><div class="num">' + DB.settings.fcm.devices + '</div><div class="lbl">الأجهزة المسجلة</div></div>' +
  '<div class="stat"><div class="num">' + (DB.settings.fcm.configured ? 'جاهز' : 'غير جاهز') + '</div><div class="lbl">حالة الإعداد</div></div></div>' +
  '<p class="small muted">تنبيه: دي نتيجة فحص الإعدادات بس، مش اختبار إرسال إشعار فعلي لجهاز.</p></div>' +

  '<div class="card"><h2>الحدود والمهل</h2>' +
  '<div class="grid c3">' +
  '<div class="field"><label class="f" for="lm-ac">مهلة التأكيد التلقائي (ساعات)</label><input type="number" id="lm-ac" min="1" max="720" value="' + DB.settings.limits.autoConfirm + '"><small>بعد وصول المندوب، ثم يكتمل الطلب وتُحصَّل العمولة.</small></div>' +
  '<div class="field"><label class="f" for="lm-sf">مدة اعتبار توافر الدواء حديثًا (ساعات)</label><input type="number" id="lm-sf" min="1" max="720" value="' + DB.settings.limits.stockFresh + '"></div>' +
  '<div class="field"><label class="f" for="lm-mt">أقصى طلبات شحن معلّقة لكل مندوب</label><input type="number" id="lm-mt" min="1" max="20" value="' + DB.settings.limits.maxPendingTopups + '"></div>' +
  '<div class="field"><label class="f" for="lm-ot">مهلة عرض الطلب على المندوب (ثانية)</label><input type="number" id="lm-ot" min="5" max="600" value="' + DB.settings.limits.offerTimeout + '"></div>' +
  '<div class="field"><label class="f" for="lm-st">مدة البحث قبل اعتبار الطلب بلا مندوب (ثانية)</label><input type="number" id="lm-st" min="5" max="600" value="' + DB.settings.limits.searchTimeout + '"></div>' +
  '<div class="field"><label class="f" for="lm-hb">مهلة انقطاع إشارة المندوب (ثانية)</label><input type="number" id="lm-hb" min="5" max="600" value="' + DB.settings.limits.heartbeat + '"></div>' +
  '</div><button class="btn" data-action="save-limits">حفظ الحدود والمهل</button></div>' +

  '<div class="card"><h2>توجيه الروشتات</h2>' +
  '<div class="field"><label class="f" for="rx-mode">وضع توزيع الروشتات</label>' +
  '<select id="rx-mode"><option value="manual"' + (DB.settings.rx.mode === 'manual' ? ' selected' : '') + '>يدوي — الإدارة تحوّل الروشتة للصيدليات</option><option value="auto"' + (DB.settings.rx.mode === 'auto' ? ' selected' : '') + '>تلقائي — يُعرض الطلب على كل الصيدليات المؤهلة في منطقة العميل</option></select></div>' +
  '<div class="field"><label class="f" for="rx-routing">طريقة التوجيه</label>' +
  '<select id="rx-routing"><option value="direct"' + (DB.settings.rx.routing === 'direct' ? ' selected' : '') + '>صيدلية واحدة محددة</option><option value="automatic"' + (DB.settings.rx.routing === 'automatic' ? ' selected' : '') + '>توزيع تلقائي على الصيدليات المشاركة</option></select></div>' +
  '<div class="grid c2">' +
  '<div class="field"><label class="f" for="rx-claim">مهلة حجز الصيدلية (دقيقة)</label><input type="number" id="rx-claim" min="1" max="60" value="' + DB.settings.rx.claimTimeout + '"></div>' +
  '<div class="field"><label class="f" for="rx-total">مدة البحث الكلية (دقيقة)</label><input type="number" id="rx-total" min="5" max="240" value="' + DB.settings.rx.totalTimeout + '"><small>بعدها يُقفل البحث ويظهر للعميل أعلى رد جزئي.</small></div>' +
  '</div><label class="row" style="margin-bottom:12px"><input type="checkbox" id="rx-claimmode" style="width:auto"' + (DB.settings.rx.claim ? ' checked' : '') + '> <b>تفعيل الحجز والتوزيع التتابعي للروشتات الجديدة</b></label>' +
  '<button class="btn" data-action="save-rx">حفظ إعدادات توجيه الروشتات</button></div>';
}

/* ============ أدوات الشاشات الجديدة ============ */
function subTabs(group, tabs) {
  return '<div class="tabs" role="tablist">' + tabs.map(([k, label, n]) =>
    '<button class="tab' + (state.sub[group] === k ? ' on' : '') + '" role="tab" data-action="subtab" data-group="' + group + '" data-tab="' + k + '">' + esc(label) + (n ? ' <span class="badge-unread">' + n + '</span>' : '') + '</button>'
  ).join('') + '</div>';
}
const ORDER_STATUS = { new: 'جديد', accepted: 'مقبول', ready: 'تم التجهيز', picked: 'تم الاستلام', rejected: 'مرفوض' };
function orderBadge(s) {
  const cls = s === 'rejected' ? 'badge-closed' : (s === 'new' ? 'badge-type' : 'badge-open');
  return '<span class="' + cls + '">' + esc(ORDER_STATUS[s] || s) + '</span>';
}
function shopRegion(id) {
  return { sh1: 'مركز الرياض', sh2: 'مركز الرياض', sh3: 'مصر الجديدة', sh4: 'المعادي', ph1: 'مركز الرياض', ph2: 'مركز الرياض', ph3: 'دسوق' }[id] || 'مركز الرياض';
}

/* ============ الطلبات والتشغيل ============ */
const ORDERS_TABS = [['orders', 'الطلبات'], ['rx', 'الروشتات'], ['svc', 'طلبات الخدمة']];
function renderOrders() {
  if (state.orderId) {
    const o = DB.orders.find(x => x.id === state.orderId);
    if (o) return orderDetail(o);
  }
  let body = '';
  if (state.sub.orders === 'rx') body = ordersRx();
  else if (state.sub.orders === 'svc') body = ordersSvc();
  else body = ordersList();
  return '<div class="page-head"><div><h1>الطلبات والتشغيل</h1>' +
    '<p>كل الطلبات الجارية والمنتهية، الردود على الروشتات، وطلبات الخدمة والنزاعات وعروض الأسعار.</p></div></div>' +
    subTabs('orders', ORDERS_TABS) + body;
}
function ordersList() {
  const chips = [['all', 'الكل'], ['new', 'جديد'], ['accepted', 'مقبول'], ['ready', 'تم التجهيز'], ['picked', 'تم الاستلام'], ['rejected', 'مرفوض']].map(([k, label]) => {
    const n = k === 'all' ? DB.orders.length : DB.orders.filter(o => o.status === k).length;
    return '<button class="chip' + (state.orderFilter === k ? ' on' : '') + '" data-action="order-filter" data-filter="' + k + '">' + esc(label) + ' <span class="n">(' + n + ')</span></button>';
  }).join('');
  const list = state.orderFilter === 'all' ? DB.orders : DB.orders.filter(o => o.status === state.orderFilter);
  if (!list.length) return '<div class="filters">' + chips + '</div>' + emptyHTML('مفيش طلبات', 'مفيش طلبات بالحالة دي دلوقتي.');
  return '<div class="filters">' + chips + '</div>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الطلب</th><th>المحل / الصيدلية</th><th>العميل</th><th>المندوب</th><th>المنطقة</th><th>الأجرة</th><th>الإجمالي</th><th>الحالة</th><th></th></tr></thead><tbody>' +
    list.map(o => '<tr><td><b>' + esc(o.num) + '</b><br><small class="muted">' + esc(o.time) + '</small></td>' +
      '<td><b>' + esc(o.shop) + '</b><br><small class="muted">' + esc(o.kind) + '</small></td>' +
      '<td>' + esc(o.customer) + '</td><td>' + esc(o.courier || '—') + '</td><td>' + esc(o.region) + '</td>' +
      '<td>' + (o.fare ? o.fare + ' ج' : '—') + '</td><td><b>' + o.total + ' ج</b></td><td>' + orderBadge(o.status) + '</td>' +
      '<td><button class="btn ghost sm" data-action="order-open" data-id="' + o.id + '">افتح</button></td></tr>').join('') +
    '</tbody></table></div>';
}
function orderDetail(o) {
  const steps = o.steps.map(s =>
    '<div class="feed-item"><span class="feed-dot"></span><div><b>' + esc(s[0]) + '</b><div class="t">' + esc(s[1]) + '</div></div></div>').join('');
  const items = o.items.map(it => '<tr><td>' + esc(it[0]) + '</td><td>' + it[1] + ' ج</td></tr>').join('');
  const canAct = o.status !== 'rejected' && o.status !== 'picked';
  return '<div class="page-head"><div><h1>طلب ' + esc(o.num) + ' — ' + esc(o.shop) + '</h1>' +
    '<p>' + esc(o.customer) + ' · ' + esc(o.region) + ' · ' + esc(o.time) + '</p></div>' +
    '<div class="spacer"></div><button class="btn ghost" data-action="order-back">← كل الطلبات</button></div>' +
    '<div class="grid c2">' +
    '<div class="card"><h2>مسار الطلب (A3) ' + orderBadge(o.status) + '</h2><div class="feed">' + steps + '</div>' +
    '<div class="dec-actions">' +
    (canAct ? '<button class="btn navy" data-action="order-act" data-op="reassign" data-id="' + o.id + '">إعادة تعيين المندوب</button>' : '') +
    (canAct ? '<button class="btn danger" data-action="order-act" data-op="cancel" data-id="' + o.id + '">إلغاء الطلب</button>' : '') +
    (o.status === 'ready' ? '<button class="btn" data-action="order-act" data-op="complete" data-id="' + o.id + '">إتمام الطلب</button>' : '') +
    (o.status === 'picked' ? '<button class="btn" data-action="order-act" data-op="collect" data-id="' + o.id + '">تحصيل العمولة</button>' : '') +
    (o.status === 'picked' ? '<button class="btn ghost" data-action="order-act" data-op="reverse" data-id="' + o.id + '">عكس العمولة</button>' : '') +
    '</div></div>' +
    '<div class="card"><h2>التفاصيل</h2>' +
    '<div class="dec-meta"><div><small>المندوب</small><b>' + esc(o.courier || 'لسه متعينش') + '</b></div>' +
    '<div><small>أجرة التوصيل</small><b>' + (o.fare ? o.fare + ' ج' : 'بتتحدد بعد قبول المندوب') + '</b></div>' +
    '<div><small>الإجمالي</small><b>' + o.total + ' ج</b></div>' +
    '<div><small>الدفع</small><b>المنتجات للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط</b></div></div>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الصنف</th><th>السعر</th></tr></thead><tbody>' + items + '</tbody></table></div></div>' +
    '</div>';
}
function ordersRx() {
  const rows = DB.rxOrders.map(r =>
    '<tr><td><b>روشتة ' + esc(r.num) + '</b><br><small class="muted">' + esc(r.time) + '</small></td>' +
    '<td><b>' + esc(r.pharmacy) + '</b></td><td>' + esc(r.customer) + '</td>' +
    '<td>' + (r.total ? r.total + ' ج' : '—') + '</td><td>' + esc(r.note) + '</td>' +
    '<td>' + (r.status === 'approved' ? '<span class="badge-open">معتمد</span>' : r.status === 'pending' ? '<span class="badge-type">معلّق</span>' : '<span class="badge-closed">اتحوّلت</span>') + '</td>' +
    '<td><div class="row">' + (r.status === 'pending' ? '<button class="btn sm" data-action="rx-approve" data-id="' + r.id + '">اعتماد الرد</button><button class="btn danger sm" data-action="rx-reject" data-id="' + r.id + '">رفض</button>' : '') +
    (r.status !== 'forwarded' ? '<button class="btn ghost sm" data-action="rx-forward" data-id="' + r.id + '">تحويل</button>' : '') + '</div></td></tr>').join('');
  return '<div class="card"><h2>الردود على الروشتات</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الروشتة</th><th>الصيدلية</th><th>العميل</th><th>الإجمالي</th><th>الرد</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>توجيه الروشتات</h2>' +
    '<div class="grid c2">' +
    '<label class="row"><input type="checkbox" id="rx-auto" style="width:auto"' + (DB.settings.rx.mode === 'auto' ? ' checked' : '') + '> <b>التحويل التلقائي — يُعرض الطلب على كل الصيدليات المؤهلة في منطقة العميل</b></label>' +
    '<label class="row"><input type="checkbox" id="rx-manual" style="width:auto" checked> <b>مراجعة يدوية — الردود الجديدة بتستنى اعتماد الإدارة قبل ما توصل للعميل</b></label>' +
    '</div><button class="btn" data-action="save-rx-mode" style="margin-top:10px">حفظ إعدادات التوجيه</button></div>';
}
function ordersSvc() {
  const reqs = DB.svcReqs.map(s =>
    '<tr><td><b>' + esc(s.title) + '</b><br><small class="muted">' + esc(s.time) + ' · ' + esc(s.region) + '</small></td>' +
    '<td>' + esc(s.customer) + '</td><td>' + esc(s.provider) + '</td><td>' + s.price + ' ج</td>' +
    '<td>' + (s.status === 'quote' ? '<span class="badge-type">عرض سعر</span>' : s.status === 'accepted' ? '<span class="badge-open">مقبول</span>' : '<span class="badge-closed">نزاع</span>') + '</td></tr>').join('');
  const disps = DB.disputes.map(d =>
    '<div class="card dec-card"><div class="dec-head"><div class="ttl"><b>' + esc(d.title) + '</b> <span class="badge-closed">نزاع مفتوح</span>' +
    '<small>' + esc(d.parties) + ' · ' + esc(d.time) + '</small></div></div>' +
    '<p class="muted">' + esc(d.reason) + '</p>' +
    '<div class="dec-actions"><button class="btn navy" data-action="dispute-resolve" data-id="' + d.id + '">حسم النزاع</button>' +
    '<button class="btn ghost" data-action="dispute-refund" data-id="' + d.id + '">تعويض العميل</button></div></div>').join('');
  const qs = DB.quotes.map(q =>
    '<tr><td><b>' + esc(q.title) + '</b><br><small class="muted">' + esc(q.time) + '</small></td>' +
    '<td>' + esc(q.provider) + '</td><td>' + esc(q.customer) + '</td><td>' + q.price + ' ج</td>' +
    '<td>' + (q.status === 'pending' ? '<span class="badge-type">معلّق</span>' : '<span class="badge-open">معتمد</span>') + '</td>' +
    '<td>' + (q.status === 'pending' ? '<div class="row"><button class="btn sm" data-action="quote-approve" data-id="' + q.id + '">اعتماد</button><button class="btn danger sm" data-action="quote-reject" data-id="' + q.id + '">رفض</button></div>' : '') + '</td></tr>').join('');
  return '<div class="card"><h2>طلبات الخدمة</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الطلب</th><th>العميل</th><th>المقدم</th><th>السعر</th><th>الحالة</th></tr></thead><tbody>' + reqs + '</tbody></table></div></div>' +
    '<h2>النزاعات</h2>' + disps +
    '<div class="card"><h2>عروض الأسعار</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>العرض</th><th>المقدم</th><th>العميل</th><th>السعر</th><th>الحالة</th><th></th></tr></thead><tbody>' + qs + '</tbody></table></div></div>';
}

/* ============ الشركاء ============ */
const PARTNERS_TABS = [['pharmacies', 'الصيدليات'], ['doctors', 'الأطباء'], ['labs', 'المعامل'], ['services', 'الخدمات'], ['shops', 'المحلات'], ['couriers', 'المندوبون']];
function renderPartners() {
  let body = '';
  const t = state.sub.partners;
  if (t === 'doctors') body = partnersDoctors();
  else if (t === 'labs') body = partnersLabs();
  else if (t === 'services') body = partnersServices();
  else if (t === 'shops') body = partnersShops();
  else if (t === 'couriers') body = partnersCouriers();
  else body = partnersPharmacies();
  return '<div class="page-head"><div><h1>الشركاء</h1>' +
    '<p>كل مقدمي الخدمة: الصيدليات والأطباء والمعامل والخدمات والمحلات والمندوبون — المراجعة والتفعيل والمحافظ من هنا.</p></div></div>' +
    subTabs('partners', PARTNERS_TABS) + body;
}
function partnersPharmacies() {
  const rows = DB.settings.delivery.pharmacies.map(p =>
    '<tr><td><b>' + esc(p.name) + '</b></td><td>' + esc(shopRegion(p.id)) + '</td>' +
    '<td><span class="badge-open">معتمدة</span></td>' +
    '<td>' + (p.distribution ? '<span class="badge-open">مشاركة في التوزيع</span>' : '<span class="badge-closed">مش مشاركة</span>') + '</td>' +
    '<td><label class="switch"><input type="checkbox" data-action="pharm-distribution" data-id="' + p.id + '"' + (p.distribution ? ' checked' : '') + '><span class="slider"></span></label></td></tr>').join('');
  return '<div class="card"><h2>الصيدليات المعتمدة</h2>' +
    '<p class="small muted">المشاركة في التوزيع بيتحكم فيها الأدمن (distribution_enabled) — السويتش هنا هو نفسه سويتش الإعدادات.</p>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الصيدلية</th><th>المنطقة</th><th>المراجعة</th><th>التوزيع</th><th>تبديل</th></tr></thead><tbody>' + rows + '</tbody></table></div></div>';
}
function partnersDoctors() {
  const rows = DB.partners.doctors.map(d =>
    '<tr><td><b>' + esc(d.name) + '</b></td><td>' + esc(d.spec) + '</td><td>' + esc(d.region) + '</td>' +
    '<td>' + (d.status === 'approved' ? '<span class="badge-open">معتمد</span>' : '<span class="badge-type">بانتظار المراجعة</span>') + '</td>' +
    '<td><div class="row">' + (d.status === 'pending' ? '<button class="btn sm" data-action="doc-approve" data-id="' + d.id + '">اعتماد</button>' : '') +
    '<button class="btn ghost sm" data-action="doc-del" data-id="' + d.id + '">حذف</button></div></td></tr>').join('');
  return '<div class="card"><h2>الأطباء</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الاسم</th><th>التخصص</th><th>المنطقة</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>إضافة طبيب</h2><div class="grid c3">' +
    '<div class="field"><label class="f" for="dr-name">الاسم</label><input type="text" id="dr-name" placeholder="د. …"></div>' +
    '<div class="field"><label class="f" for="dr-spec">التخصص</label><input type="text" id="dr-spec" placeholder="باطنة، أطفال، أسنان…"></div>' +
    '<div class="field"><label class="f" for="dr-region">المنطقة</label><input type="text" id="dr-region" placeholder="مركز الرياض"></div>' +
    '</div><button class="btn" data-action="doc-add">إضافة الطبيب</button> <small class="muted">الصورة بتترفع من /api/files (JPG/PNG حتى 4 ميجا).</small></div>';
}
function partnersLabs() {
  const rows = DB.partners.labs.map(l =>
    '<tr><td><b>' + esc(l.name) + '</b></td><td>' + esc(l.region) + '</td>' +
    '<td>' + (l.status === 'approved' ? '<span class="badge-open">معتمد</span>' : '<span class="badge-type">بانتظار المراجعة</span>') + '</td>' +
    '<td><div class="row">' + (l.status === 'pending' ? '<button class="btn sm" data-action="lab-approve" data-id="' + l.id + '">اعتماد</button>' : '') +
    '<button class="btn ghost sm" data-action="lab-del" data-id="' + l.id + '">حذف</button></div></td></tr>').join('');
  return '<div class="card"><h2>المعامل</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الاسم</th><th>المنطقة</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>إضافة معمل</h2><div class="grid c2">' +
    '<div class="field"><label class="f" for="lb-name">الاسم</label><input type="text" id="lb-name" placeholder="معمل …"></div>' +
    '<div class="field"><label class="f" for="lb-region">المنطقة</label><input type="text" id="lb-region" placeholder="مركز الرياض"></div>' +
    '</div><button class="btn" data-action="lab-add">إضافة المعمل</button></div>';
}
function partnersServices() {
  const rows = DB.partners.services.map(s =>
    '<tr><td><b>' + esc(s.name) + '</b></td><td>' + s.providers + ' مقدم</td>' +
    '<td><button class="btn ghost sm" data-action="svc-del" data-id="' + s.id + '">حذف النوع</button></td></tr>').join('');
  return '<div class="card"><h2>أنواع الخدمات</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>النوع</th><th>المقدمون</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>إضافة نوع خدمة</h2><div class="grid c2">' +
    '<div class="field"><label class="f" for="sv-name">اسم النوع</label><input type="text" id="sv-name" placeholder="سباكة، كهرباء…"></div>' +
    '<div class="field"><label class="f" for="sv-count">عدد المقدمين</label><input type="number" id="sv-count" min="0" value="0"></div>' +
    '</div><button class="btn" data-action="svc-add">إضافة النوع</button></div>';
}
function partnersShops() {
  const rows = DB.settings.delivery.shops.map(s =>
    '<tr><td><b>' + esc(s.name) + '</b></td><td>مطعم</td><td>' + esc(shopRegion(s.id)) + '</td>' +
    '<td><span class="badge-open">معتمد</span></td>' +
    '<td>' + (s.enabled ? '<span class="badge-open">التوصيل مفتوح</span>' : '<span class="badge-closed">التوصيل مقفول</span>') + '</td>' +
    '<td><div class="row"><label class="switch"><input type="checkbox" data-action="shop-delivery" data-id="' + s.id + '"' + (s.enabled ? ' checked' : '') + '><span class="slider"></span></label>' +
    '<button class="btn ghost sm" data-action="shop-stats" data-id="' + s.id + '">إحصائيات</button></div></td></tr>').join('');
  return '<div class="card"><h2>المحلات</h2>' +
    '<p class="small muted">سويتش التوصيل لكل محل هنا هو نفسه سويتش الإعدادات (عمود delivery_enabled، أدمن بس) — مقفول افتراضيًا والأدمن بيفتحه لكل محل.</p>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المحل</th><th>النوع</th><th>المنطقة</th><th>المراجعة</th><th>التوصيل</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div id="shopStats"></div>';
}
function partnersCouriers() {
  const rows = DB.partners.couriers.map(c =>
    '<tr><td><b>' + esc(c.name) + '</b><br><small class="muted">' + esc(c.phone) + '</small></td><td>' + esc(c.region) + '</td>' +
    '<td>' + (c.status === 'approved' ? '<span class="badge-open">معتمد</span>' : c.status === 'pending' ? '<span class="badge-type">بانتظار المستندات</span>' : '<span class="badge-closed">موقوف</span>') + '</td>' +
    '<td>' + (c.rating ? c.rating + ' ★ (' + c.reviews + ' تقييم)' : '—') + '</td>' +
    '<td><b>' + c.wallet + ' ج</b></td>' +
    '<td><div class="row">' + (c.status === 'pending' ? '<button class="btn sm" data-action="courier-approve" data-id="' + c.id + '">اعتماد</button>' : '') +
    '<button class="btn ghost sm" data-action="courier-wallet" data-id="' + c.id + '">المحفظة</button>' +
    (c.status === 'approved' ? '<button class="btn danger sm" data-action="courier-suspend" data-id="' + c.id + '">إيقاف</button>' : '') + '</div></td></tr>').join('');
  return '<div class="card"><h2>المندوبون</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المندوب</th><th>المنطقة</th><th>الحالة</th><th>التقييم</th><th>المحفظة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div id="courierWallet"></div>';
}

/* ============ السوق والمحتوى ============ */
const MARKET_TABS = [['listings', 'الإعلانات'], ['offers', 'عروض المنتجات'], ['exchange', 'التبادل'], ['chat', 'بلاغات الشات'], ['home', 'أقسام الرئيسية'], ['campaigns', 'الحملات'], ['cats', 'التصنيفات']];
function renderMarket() {
  let body = '';
  const t = state.sub.market;
  if (t === 'offers') body = marketOffers();
  else if (t === 'exchange') body = marketExchange();
  else if (t === 'chat') body = marketChat();
  else if (t === 'home') body = marketHome();
  else if (t === 'campaigns') body = marketCampaigns();
  else if (t === 'cats') body = marketCats();
  else body = marketListings();
  return '<div class="page-head"><div><h1>السوق والمحتوى</h1>' +
    '<p>مراجعة إعلانات السوق وعروض الصيدليات والتبادل، بلاغات الشات، وأقسام وحملات وتصنيفات الرئيسية.</p></div></div>' +
    subTabs('market', MARKET_TABS) + body;
}
function daysWord(d) { return d === 1 ? 'يوم واحد' : d === 2 ? 'يومان' : d <= 10 ? d + ' أيام' : d + ' يوم'; }
function marketListings() {
  const rows = DB.marketData.listings.map(l => {
    const f = l.featured && l.featuredDaysLeft > 0;
    return '<tr' + (f ? ' class="featured"' : '') + '><td><b>' + esc(l.title) + '</b>' + (f ? ' <span class="badge-featured">مميز</span>' : '') + '<br><small class="muted">' + esc(l.seller) + ' · ' + esc(l.region) + '</small>' + (f ? '<span class="featured-days">فاضل ' + daysWord(l.featuredDaysLeft) + '</span>' : '') + '</td>' +
    '<td>' + esc(l.cat) + '</td><td><b>' + esc(l.price) + '</b></td>' +
    '<td>' + (l.status === 'approved' ? '<span class="badge-open">منشور</span>' : '<span class="badge-type">بانتظار المراجعة</span>') + '</td>' +
    '<td>' + (l.reports ? '<span class="badge-closed">' + l.reports + ' بلاغ</span>' : '—') + '</td>' +
    '<td><div class="row">' + (l.status === 'pending' ? '<button class="btn sm" data-action="listing-approve" data-id="' + l.id + '">اعتماد</button><button class="btn danger sm" data-action="listing-reject" data-id="' + l.id + '">رفض</button>' : '') +
    '<select data-action="listing-feature" data-id="' + l.id + '" aria-label="تمييز الإعلان" style="width:auto"><option value="">تمييز…</option>' + [3, 7, 14, 30].map(d => '<option value="' + d + '"' + (f && l.featuredDaysLeft === d ? ' selected' : '') + '>' + daysWord(d) + '</option>').join('') + '</select>' +
    (f ? '<button class="btn ghost sm" data-action="listing-unfeature" data-id="' + l.id + '">إلغاء التمييز</button>' : '') + '</div></td></tr>';
  }).join('');
  return '<div class="card"><h2>إعلانات السوق</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الإعلان</th><th>القسم</th><th>السعر</th><th>الحالة</th><th>البلاغات</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>';
}
function marketOffers() {
  const rows = DB.marketData.offers.map(o =>
    '<tr><td><b>' + esc(o.title) + '</b></td><td>' + esc(o.pharmacy) + '</td><td><b>' + esc(o.price) + '</b></td>' +
    '<td>' + (o.status === 'approved' ? '<span class="badge-open">معتمد</span>' : '<span class="badge-type">بانتظار المراجعة</span>') + '</td>' +
    '<td>' + (o.status === 'pending' ? '<div class="row"><button class="btn sm" data-action="offer-approve" data-id="' + o.id + '">اعتماد</button><button class="btn danger sm" data-action="offer-reject" data-id="' + o.id + '">رفض</button></div>' : '') + '</td></tr>').join('');
  return '<div class="card"><h2>عروض منتجات الصيدليات</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المنتج</th><th>الصيدلية</th><th>السعر</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>';
}
function marketExchange() {
  const rows = DB.marketData.exchange.map(x =>
    '<tr><td><b>' + esc(x.title) + '</b><br><small class="muted">' + esc(x.qty) + '</small></td><td>' + esc(x.pharmacy) + '</td><td><b>' + esc(x.price) + '</b></td>' +
    '<td>' + (x.status === 'active' ? '<span class="badge-open">نشط</span>' : '<span class="badge-closed">اتاخد</span>') + '</td>' +
    '<td>' + (x.reports ? '<span class="badge-closed">' + x.reports + ' بلاغ</span>' : '—') + '</td>' +
    '<td>' + (x.status === 'active' ? '<button class="btn danger sm" data-action="exchange-takedown" data-id="' + x.id + '">سحب العرض</button>' : '') + '</td></tr>').join('');
  return '<div class="card"><h2>سوق التبادل بين الصيدليات</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>العرض</th><th>الصيدلية</th><th>السعر</th><th>الحالة</th><th>البلاغات</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>';
}
function marketChat() {
  return DB.marketData.chatReports.map(c =>
    '<div class="card dec-card"><div class="dec-head"><div class="ttl"><b>' + esc(c.title) + '</b> <span class="badge-closed">بلاغ مفتوح</span>' +
    '<small>المُبلِّغ: ' + esc(c.reporter) + ' · ' + esc(c.time) + '</small></div></div>' +
    '<p class="muted">' + esc(c.reason) + '</p>' +
    '<div class="dec-actions"><button class="btn navy" data-action="chat-view" data-id="' + c.id + '">عرض المحادثة</button>' +
    '<button class="btn" data-action="chat-resolve" data-id="' + c.id + '">حسم البلاغ</button></div>' +
    '<div id="thread-' + c.id + '"></div></div>').join('') ||
    emptyHTML('مفيش بلاغات', 'مفيش بلاغات على محادثات دلوقتي.');
}
function marketHome() {
  const rows = DB.marketData.homeSections.map(h =>
    '<div class="switch-row"><div class="txt"><b>' + esc(h.name) + '</b><small>قسم في الرئيسية — ' + (h.on ? 'ظاهر' : 'مخفي') + '</small></div>' +
    (h.on ? '<span class="badge-open">ظاهر</span>' : '<span class="badge-closed">مخفي</span>') +
    '<label class="switch"><input type="checkbox" data-action="home-toggle" data-id="' + h.id + '"' + (h.on ? ' checked' : '') + '><span class="slider"></span></label></div>').join('');
  return '<div class="card"><h2>أقسام الرئيسية</h2>' +
    '<p class="small muted">التحكم في ظهور أقسام الرئيسية ومنتجاتها — التغيير بيظهر في التطبيق فورًا.</p>' + rows + '</div>';
}
function marketCampaigns() {
  const rows = DB.marketData.campaigns.map(c =>
    '<tr><td><b>' + esc(c.title) + '</b><br><small class="muted">' + esc(c.until) + '</small></td><td>' + esc(c.dest) + '</td>' +
    '<td>' + (c.active ? '<span class="badge-open">نشطة</span>' : '<span class="badge-closed">متوقفة</span>') + '</td>' +
    '<td><div class="row"><button class="btn ghost sm" data-action="campaign-toggle" data-id="' + c.id + '">' + (c.active ? 'إيقاف' : 'تفعيل') + '</button>' +
    '<button class="btn danger sm" data-action="campaign-del" data-id="' + c.id + '">حذف</button></div></td></tr>').join('');
  return '<div class="card"><h2>حملات الرئيسية</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الحملة</th><th>الوجهة</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>إضافة حملة</h2><div class="grid c3">' +
    '<div class="field"><label class="f" for="cp-title">عنوان الحملة</label><input type="text" id="cp-title" placeholder="خصم 50% — …"></div>' +
    '<div class="field"><label class="f" for="cp-dest">الوجهة</label><select id="cp-dest"><option>المطاعم</option><option>السوق</option><option>الصيدلية</option><option>التوصيل</option></select></div>' +
    '<div class="field"><label class="f" for="cp-until">المدة</label><input type="text" id="cp-until" placeholder="حتى نهاية الأسبوع"></div>' +
    '</div><button class="btn" data-action="campaign-add">إضافة الحملة</button> <small class="muted">الصورة حتى 4 ميجا (JPG/PNG) — بتترفع من /api/files.</small></div>';
}
function marketCats() {
  const rows = DB.marketData.categories.map(c =>
    '<tr><td><b>' + esc(c.name) + '</b></td><td>' + c.count + ' إعلان</td>' +
    '<td><div class="row"><button class="btn ghost sm" data-action="cat-move-up" data-name="' + esc(c.name) + '">↑</button>' +
    '<button class="btn ghost sm" data-action="cat-move-down" data-name="' + esc(c.name) + '">↓</button></div></td></tr>').join('');
  return '<div class="card"><h2>شجرة التصنيفات — السوق</h2>' +
    '<p class="small muted">4 أقسام رئيسية في الشجرة — الترتيب من هنا، والنقل بين الأقسام من شاشة التصنيفات الكاملة.</p>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>القسم</th><th>الإعلانات</th><th>الترتيب</th></tr></thead><tbody>' + rows + '</tbody></table></div></div>';
}

/* ============ المال ============ */
function renderMoney() {
  const t = DB.totals;
  const topRows = DB.money.topups.map(tp =>
    '<tr><td><b>' + esc(tp.courier) + '</b><br><small class="muted">' + esc(tp.time) + '</small></td>' +
    '<td><b>' + tp.amount + ' ج</b></td><td>مرجع: ' + esc(tp.ref) + '<br><small class="muted">' + esc(tp.note) + '</small></td>' +
    '<td>' + (tp.status === 'pending' ? '<span class="badge-type">معلّق</span>' : tp.status === 'approved' ? '<span class="badge-open">معتمد</span>' : '<span class="badge-closed">مرفوض</span>') + '</td>' +
    '<td>' + (tp.status === 'pending' ? '<div class="row"><button class="btn sm" data-action="topup-approve" data-id="' + tp.id + '">اعتماد</button><button class="btn danger sm" data-action="topup-reject" data-id="' + tp.id + '">رفض</button></div>' : '') + '</td></tr>').join('');
  const wRows = DB.money.wallets.map(w =>
    '<tr><td><b>' + esc(w.courier) + '</b></td><td><b>' + w.balance + ' ج</b></td>' +
    '<td>' + (w.txs.length ? w.txs.map(x => esc(x[0]) + ' — <b>' + esc(x[1]) + '</b>').join('<br>') : '<span class="muted">مفيش حركات</span>') + '</td>' +
    '<td><div class="row"><button class="btn ghost sm" data-action="wallet-add" data-id="' + w.id + '">+100 ج</button>' +
    '<button class="btn ghost sm" data-action="wallet-sub" data-id="' + w.id + '">−100 ج</button></div></td></tr>').join('');
  return '<div class="page-head"><div><h1>المال</h1>' +
    '<p>شحن محافظ المندوبين، عمولة لاقينو ورسوم المناطق، وإحصائيات مالية للقراءة بس.</p></div></div>' +
    '<div class="stat-grid">' +
    '<div class="stat"><div class="num">' + t.orders24 + '</div><div class="lbl">توصيل آخر 24 ساعة</div><div class="sub">عمولة متحصلة: ' + (t.orders24 * 25) + ' ج (تقديري)</div></div>' +
    '<div class="stat"><div class="num">' + DB.money.topups.filter(x => x.status === 'pending').length + '</div><div class="lbl">شحن معلّق</div><div class="sub">أقصى شحن معلّق لكل مندوب: ' + DB.settings.limits.maxPendingTopups + '</div></div>' +
    '<div class="stat"><div class="num">' + DB.settings.commission.value + '%</div><div class="lbl">عمولة الدليفري</div><div class="sub">نسبة من الأجرة — بتتغير من الإعدادات</div></div>' +
    '<div class="stat"><div class="num">' + t.users + '</div><div class="lbl">المستخدمون</div><div class="sub">حسابات مسجلة</div></div>' +
    '</div>' +
    '<div class="card"><h2>شحن محافظ المندوبين</h2>' +
    '<p class="small muted">تعليمات التحويل: فودافون كاش أو تحويل بنكي — المرجع إلزامي، وأقصى شحن معلّق لكل مندوب ' + DB.settings.limits.maxPendingTopups + '.</p>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المندوب</th><th>المبلغ</th><th>التحويل</th><th>الحالة</th><th></th></tr></thead><tbody>' + topRows + '</tbody></table></div></div>' +
    '<div class="card"><h2>عمولة لاقينو ورسوم المناطق</h2>' +
    '<p>العمولة: <b>' + (DB.settings.commission.type === 'percent' ? DB.settings.commission.value + '% من الأجرة' : DB.settings.commission.value + ' ج ثابتة') + '</b> — بتتغير من الإعدادات.</p>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المنطقة</th><th>أجرة التوصيل الافتراضية</th></tr></thead><tbody>' +
    DB.settings.fees.map(f => '<tr><td><b>' + esc(f.region) + '</b></td><td>' + f.fee + ' ج</td></tr>').join('') +
    '</tbody></table></div></div>' +
    '<div class="card"><h2>محافظ المندوبين</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المندوب</th><th>الرصيد</th><th>آخر الحركات</th><th>تعديل</th></tr></thead><tbody>' + wRows + '</tbody></table></div></div>';
}

/* ============ المناطق ============ */
function regionRow(r, depth) {
  const pad = depth * 26;
  const kids = (r.children || []).map(c => regionRow(c, depth + 1)).join('');
  return '<tr><td><div style="padding-inline-start:' + pad + 'px"><b>' + esc(r.name) + '</b> <small class="muted">(' + esc(r.level) + ')</small></div></td>' +
    '<td><small class="muted">' + r.lat + '، ' + r.lng + '</small></td>' +
    '<td>' + (r.status === 'open' ? '<span class="badge-open">مفتوحة</span>' : '<span class="badge-closed">مقفولة</span>') + '</td>' +
    '<td><div class="row"><label class="switch"><input type="checkbox" data-action="region-tree-toggle" data-id="' + r.id + '"' + (r.status === 'open' ? ' checked' : '') + '><span class="slider"></span></label>' +
    '<button class="btn ghost sm" data-action="region-edit" data-id="' + r.id + '">تعديل</button>' +
    '<button class="btn ghost sm" data-action="region-add" data-id="' + r.id + '">+ منطقة فرعية</button></div></td></tr>' + kids;
}
function renderRegions() {
  const rows = DB.regionTree.map(r => regionRow(r, 0)).join('');
  return '<div class="page-head"><div><h1>المناطق</h1>' +
    '<p>شجرة المناطق: التفعيل والتعديل والنقل والإضافة والإحداثيات — والفتح التدريجي منطقة ورا منطقة.</p></div></div>' +
    '<div class="card"><h2>شجرة المناطق</h2>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المنطقة</th><th>الإحداثيات</th><th>الحالة</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div></div>' +
    '<div class="card"><h2>إضافة منطقة جذر</h2><div class="grid c3">' +
    '<div class="field"><label class="f" for="rg-name">اسم المنطقة</label><input type="text" id="rg-name" placeholder="مثال: قرية جديدة"></div>' +
    '<div class="field"><label class="f" for="rg-level">المستوى</label><select id="rg-level"><option>محافظة</option><option>مركز</option><option selected>قرية</option><option>منطقة</option></select></div>' +
    '<div class="field"><label class="f" for="rg-coords">الإحداثيات</label><input type="text" id="rg-coords" placeholder="31.10، 30.95"></div>' +
    '</div><button class="btn" data-action="region-add-root">إضافة المنطقة</button> <small class="muted">المنطقة الجديدة بتبدأ مقفولة — الفتح التدريجي من السويتش.</small></div>' +
    '<div id="regionEdit"></div>';
}

/* ============ المستخدمون والصلاحيات ============ */
const MATRIX_SECTIONS = ['نظرة عامة', 'الموافقات', 'الطلبات والتشغيل', 'الشركاء', 'السوق والمحتوى', 'الدايرة', 'المال', 'المناطق', 'المستخدمون والصلاحيات', 'الإعدادات', 'التقارير والسجل'];
const MATRIX_PERMS = ['عرض', 'إضافة', 'تعديل', 'موافقة', 'حذف'];
const ROLE_LABELS = { customer: 'عميل', seller: 'بائع', medical_provider: 'صيدلية', courier: 'مندوب', staff: 'موظف', admin: 'مدير' };
const MATRIX_PRESETS = {
  admin: { label: 'مالك', rows: () => MATRIX_SECTIONS.map(() => [1, 1, 1, 1, 1]) },
  approver: { label: 'مراجع موافقات', rows: () => MATRIX_SECTIONS.map(s => (s === 'الموافقات' || s === 'السوق والمحتوى' || s === 'الدايرة') ? [1, 0, 0, 1, 0] : [1, 0, 0, 0, 0]) },
  circle: { label: 'مشرف دايرة', rows: () => MATRIX_SECTIONS.map(s => s === 'الدايرة' ? [1, 1, 1, 1, 0] : [1, 0, 0, 0, 0]) },
  accountant: { label: 'محاسب', rows: () => MATRIX_SECTIONS.map(s => s === 'المال' ? [1, 0, 1, 0, 0] : (s === 'الطلبات والتشغيل' || s === 'التقارير والسجل') ? [1, 0, 0, 0, 0] : [0, 0, 0, 0, 0]) },
  readonly: { label: 'قراءة فقط', rows: () => MATRIX_SECTIONS.map(() => [1, 0, 0, 0, 0]) }
};
let matrixState = MATRIX_PRESETS.admin.rows();
function renderUsers() {
  const q = state.usersQ.trim();
  const list = q ? DB.usersList.filter(u => (u.name + ' ' + u.phone + ' ' + u.roleLabel).includes(q)) : DB.usersList;
  const rows = list.map(u =>
    '<tr><td><b>' + esc(u.name) + '</b><br><small class="muted">' + esc(u.phone) + '</small></td>' +
    '<td>' + esc(u.region) + '</td>' +
    '<td>' + (u.status === 'active' ? '<span class="badge-open">مفعّل</span>' : '<span class="badge-type">بانتظار التفعيل</span>') + '</td>' +
    '<td><select data-action="role-change" data-id="' + u.id + '" aria-label="تغيير الدور" style="width:auto">' +
    Object.keys(ROLE_LABELS).map(r => '<option value="' + r + '"' + (u.role === r ? ' selected' : '') + '>' + ROLE_LABELS[r] + '</option>').join('') +
    '</select></td>' +
    '<td><div class="row">' + (u.status === 'pending' ? '<button class="btn sm" data-action="user-activate" data-id="' + u.id + '">تفعيل الحساب</button>' : '') +
    '<button class="btn ghost sm" data-action="user-reset" data-id="' + u.id + '">كود جديد</button></div></td></tr>').join('');
  const matrixRows = MATRIX_SECTIONS.map((sec, i) =>
    '<tr><td><b>' + esc(sec) + '</b></td>' +
    MATRIX_PERMS.map((p, j) => '<td><label class="switch"><input type="checkbox" data-action="matrix-toggle" data-i="' + i + '" data-j="' + j + '"' + (matrixState[i][j] ? ' checked' : '') + '><span class="slider"></span></label></td>').join('') + '</tr>').join('');
  const templates = Object.keys(MATRIX_PRESETS).map(k =>
    '<button class="chip' + (state.matrixRole === k ? ' on' : '') + '" data-action="matrix-template" data-role="' + k + '">' + MATRIX_PRESETS[k].label + '</button>').join('');
  return '<div class="page-head"><div><h1>المستخدمون والصلاحيات</h1>' +
    '<p>تفعيل الحسابات وتغيير الأدوار — ومصفوفة الصلاحيات (قسم × عرض/إضافة/تعديل/موافقة/حذف) مع قوالب الأدوار.</p></div></div>' +
    '<div class="card"><h2>المستخدمون</h2>' +
    '<div class="field"><div class="row"><input type="search" id="usersSearch" placeholder="ابحث بالاسم أو الرقم أو الدور…" value="' + esc(state.usersQ) + '" aria-label="بحث في المستخدمين" style="flex:1"><button class="btn navy" data-action="users-search">بحث</button></div></div>' +
    (list.length ? '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>المستخدم</th><th>المنطقة</th><th>الحالة</th><th>الدور</th><th></th></tr></thead><tbody>' + rows + '</tbody></table></div>'
      : emptyHTML('مفيش نتائج', 'مفيش مستخدم مطابق لـ «' + state.usersQ + '».')) +
    '<p class="small muted">تغيير الدور شغال على السيرفر: POST /api/admin/users/&lt;id&gt;/role — الأدوار: عميل / بائع / صيدلية / مندوب / موظف / مدير. مدير واحد بس من المتغيرات (env).</p></div>' +
    '<div class="card"><h2>مصفوفة الصلاحيات ' + serverBadge() + '</h2>' +
    '<p class="small muted">مفيش جدول صلاحيات لكل قسم على السيرفر — كل endpoint بيفحص مدير أو مدير+موظف. المصفوفة دي جاهزة للتوصيل لما الجدول يتوفر.</p>' +
    '<div class="filters">' + templates + '</div>' +
    '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>القسم</th>' + MATRIX_PERMS.map(p => '<th>' + p + '</th>').join('') + '</tr></thead><tbody>' + matrixRows + '</tbody></table></div>' +
    '<button class="btn" data-action="matrix-save" style="margin-top:10px">حفظ المصفوفة</button></div>';
}

/* ============ التقارير والسجل ============ */
function renderReports() {
  const t = DB.totals;
  const q = state.logQ.trim();
  const f = state.logFilter;
  let log = DB.activity.slice();
  if (f !== 'all') log = log.filter(a => a.actor === f);
  if (q) log = log.filter(a => (a.actor + ' ' + a.action + ' ' + a.target + ' ' + a.detail).includes(q));
  const actors = [...new Set(DB.activity.map(a => a.actor))];
  const chips = ['all'].concat(actors).map(a =>
    '<button class="chip' + (state.logFilter === a ? ' on' : '') + '" data-action="log-filter" data-filter="' + esc(a) + '">' + (a === 'all' ? 'الكل' : esc(a)) + '</button>').join('');
  const rows = log.map(a =>
    '<tr><td><b>' + esc(a.actor) + '</b></td><td>' + esc(a.action) + '</td><td><b>' + esc(a.target) + '</b></td><td>' + esc(a.detail) + '</td><td><small class="muted">' + esc(a.at) + '</small></td></tr>').join('');
  return '<div class="page-head"><div><h1>التقارير والسجل</h1>' +
    '<p>إحصائيات للقراءة بس، وسجل النشاط الكامل من جدول audit_log (actor, action, target, detail, at).</p></div></div>' +
    '<div class="stat-grid">' +
    '<div class="stat"><div class="num">' + t.orders24 + '</div><div class="lbl">توصيل آخر 24 ساعة</div></div>' +
    '<div class="stat"><div class="num">' + t.users + '</div><div class="lbl">المستخدمون</div></div>' +
    '<div class="stat"><div class="num">' + t.couriers + '</div><div class="lbl">مندوبون معتمدون</div></div>' +
    '<div class="stat"><div class="num">' + t.listings + '</div><div class="lbl">إعلانات منشورة</div></div>' +
    '</div>' +
    '<div class="card"><h2>سجل النشاط — audit_log</h2>' +
    '<div class="field"><div class="row"><input type="search" id="logSearch" placeholder="ابحث في السجل (فاعل، فعل، هدف، تفاصيل)…" value="' + esc(state.logQ) + '" aria-label="بحث في السجل" style="flex:1"><button class="btn navy" data-action="log-search">بحث</button></div></div>' +
    '<div class="filters">' + chips + '</div>' +
    (rows ? '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>الفاعل</th><th>الفعل</th><th>الهدف</th><th>التفاصيل</th><th>الوقت</th></tr></thead><tbody>' + rows + '</tbody></table></div>'
      : emptyHTML('مفيش نتائج', 'مفيش سجلات مطابقة للبحث أو الفلتر.')) +
    '</div>' +
    '<div class="card"><h2>حالة الإشعارات (FCM)</h2>' +
    '<p><b>' + (DB.settings.fcm.configured ? 'حساب خدمة Firebase موجود واجتاز الفحص الأولي' : 'حساب خدمة Firebase غير جاهز') + '</b></p>' +
    '<div class="stat-grid" style="grid-template-columns:repeat(2,1fr)"><div class="stat"><div class="num">' + DB.settings.fcm.devices + '</div><div class="lbl">الأجهزة المسجلة</div></div>' +
    '<div class="stat"><div class="num">' + (DB.settings.fcm.configured ? 'جاهز' : 'غير جاهز') + '</div><div class="lbl">حالة الإعداد</div></div></div>' +
    '<p class="small muted">تنبيه: دي نتيجة فحص الإعدادات بس، مش اختبار إرسال إشعار فعلي لجهاز.</p></div>';
}

/* ============ الأحداث (تفويض واحد) ============ */
function decide(id, action, ctx, reason) {
  let item = null;
  if (ctx === 'circle-verification') {
    const i = DB.circle.verification.findIndex(v => v.id === id);
    if (i < 0) return;
    item = DB.circle.verification[i];
    DB.circle.verification.splice(i, 1);
    DB.decided.push({ title: item.member, action });
    toast(action === 'approved' ? 'تم اعتماد توثيق ' + item.member : 'تم رفض توثيق ' + item.member + (reason ? ' — السبب: ' + reason : ''));
  } else {
    const i = DB.approvals.findIndex(a => a.id === id);
    if (i < 0) return;
    item = DB.approvals[i];
    DB.approvals.splice(i, 1);
    DB.decided.push({ title: item.title, action });
    toast(action === 'approved' ? 'تم اعتماد «' + item.title + '»' : 'تم رفض «' + item.title + '»' + (reason ? ' — السبب: ' + reason : ''));
  }
  updateCounts();
  renderContent();
}

document.addEventListener('DOMContentLoaded', () => {
  /* تنقّل الشريط الجانبي */
  $$('.nav-item').forEach(b => b.addEventListener('click', () => go(b.dataset.route)));
  $('#collapseBtn').addEventListener('click', () => $('#app').classList.toggle('collapsed'));
  $('#menuBtn').addEventListener('click', () => $('#app').classList.toggle('nav-open'));
  $('#pendingChip').addEventListener('click', () => go('approvals'));

  /* بحث البار العلوي: في الموافقات بيفلتر فورًا، ومن أي صفحة بينقل للموافقات */
  let searchTimer = null;
  $('#topSearch').addEventListener('input', e => {
    const q = e.target.value.trim();
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      if (state.route === 'approvals') {
        state.q = q;
        const list = $('#apprList');
        if (list) list.innerHTML = approvalsListHTML();
      } else if (q.length >= 2) {
        location.hash = '#/approvals?q=' + encodeURIComponent(q);
      }
    }, 300);
  });
  $('#topSearch').addEventListener('search', e => {
    if (!e.target.value && state.route === 'approvals') { state.q = ''; const list = $('#apprList'); if (list) list.innerHTML = approvalsListHTML(); }
  });

  /* تفويض النقر داخل المحتوى */
  function findRegion(id, list) {
    list = list || DB.regionTree;
    for (const r of list) {
      if (r.id === id) return r;
      if (r.children && r.children.length) { const f = findRegion(id, r.children); if (f) return f; }
    }
    return null;
  }

  $('#view').addEventListener('click', e => {
    const t = e.target.closest('[data-action]');
    if (!t) return;
    const action = t.dataset.action;
    if (action === 'goto') { go(t.dataset.route); return; }
    if (action === 'retry') {
      const h = '#/' + state.route;
      if (location.hash.replace(/^#\/?/, '').split('?')[0] === state.route) { state.demo = ''; renderContent(); }
      else location.hash = h;
      return;
    }
    if (action === 'filter') {
      state.filter = t.dataset.filter;
      $('#view').innerHTML = renderApprovals();
      return;
    }
    if (action === 'clear-filter') {
      state.filter = 'all'; state.q = ''; $('#topSearch').value = '';
      if (state.route === 'approvals') $('#view').innerHTML = renderApprovals();
      return;
    }
    if (action === 'approve') { decide(t.dataset.id, 'approved', t.dataset.ctx); return; }
    if (action === 'reject-toggle') {
      const box = $('#reason-' + t.dataset.id);
      if (box) { box.classList.toggle('open'); const ta = $('#reason-text-' + t.dataset.id); if (ta && box.classList.contains('open')) ta.focus(); }
      return;
    }
    if (action === 'reject-cancel') {
      const box = $('#reason-' + t.dataset.id);
      if (box) box.classList.remove('open');
      return;
    }
    if (action === 'reject-confirm') {
      const ta = $('#reason-text-' + t.dataset.id);
      const reason = ta ? ta.value.trim() : '';
      if (reason.length < 3) { toast('اكتب سبب الرفض (3 حروف على الأقل)'); if (ta) ta.focus(); return; }
      decide(t.dataset.id, 'rejected', t.dataset.ctx, reason);
      return;
    }
    if (action === 'circle-tab') {
      state.circleTab = t.dataset.tab;
      try { history.replaceState(null, '', '#/circle?tab=' + state.circleTab); } catch (_) {}
      $('#view').innerHTML = renderCircle();
      return;
    }
    if (action === 'mod-keep' || action === 'mod-remove') {
      const i = DB.circle.moderation.findIndex(m => m.id === t.dataset.id);
      if (i >= 0) {
        const m = DB.circle.moderation[i];
        DB.circle.moderation.splice(i, 1);
        toast(action === 'mod-keep' ? 'تم الإبقاء على محتوى ' + m.author : 'تم حذف محتوى ' + m.author);
        updateCounts();
        $('#view').innerHTML = renderCircle();
      }
      return;
    }
    if (action === 'pen-lift') {
      const p = DB.circle.penalties.find(x => x.id === t.dataset.id);
      if (p) { p.status = 'منتهية'; toast('تم رفع العقوبة عن ' + p.member); $('#view').innerHTML = renderCircle(); }
      return;
    }
    if (action === 'pen-appeal') {
      const p = DB.circle.penalties.find(x => x.id === t.dataset.id);
      if (p) { p.appeal = 'الاستئناف اترفض — العقوبة سارية'; toast('تم حسم الاستئناف لـ ' + p.member); $('#view').innerHTML = renderCircle(); }
      return;
    }
    /* ——— a14b: الطلبات والتشغيل ——— */
    if (action === 'subtab') {
      state.sub[t.dataset.group] = t.dataset.tab;
      state.orderId = '';
      $('#view').innerHTML = ROUTES[state.route].render();
      return;
    }
    if (action === 'order-filter') { state.orderFilter = t.dataset.filter; state.orderId = ''; $('#view').innerHTML = renderOrders(); return; }
    if (action === 'order-open') { state.orderId = t.dataset.id; $('#view').innerHTML = renderOrders(); return; }
    if (action === 'order-back') { state.orderId = ''; $('#view').innerHTML = renderOrders(); return; }
    if (action === 'order-act') {
      const o = DB.orders.find(x => x.id === t.dataset.id);
      if (!o) return;
      const op = t.dataset.op;
      if (op === 'reassign') {
        const couriers = ['أحمد محمد', 'مصطفى علي'];
        o.courier = couriers[(couriers.indexOf(o.courier) + 1) % couriers.length] || couriers[0];
        if (o.status === 'new') { o.status = 'accepted'; o.steps.push(['مقبول', 'الآن']); }
        toast('تم تعيين ' + o.courier + ' على طلب ' + o.num);
      }
      if (op === 'cancel') { o.status = 'rejected'; o.steps.push(['مرفوض', 'الآن']); toast('تم إلغاء طلب ' + o.num); }
      if (op === 'complete') { o.status = 'picked'; o.steps.push(['تم الاستلام', 'الآن']); toast('تم إتمام طلب ' + o.num); }
      if (op === 'collect') toast('تم تحصيل عمولة ' + (o.fare || 25) + ' ج من طلب ' + o.num);
      if (op === 'reverse') toast('تم عكس عمولة ' + (o.fare || 25) + ' ج لطلب ' + o.num);
      $('#view').innerHTML = renderOrders();
      return;
    }
    if (action === 'rx-approve' || action === 'rx-reject') {
      const r = DB.rxOrders.find(x => x.id === t.dataset.id);
      if (r) { r.status = action === 'rx-approve' ? 'approved' : 'forwarded'; toast(action === 'rx-approve' ? 'تم اعتماد رد روشتة ' + r.num : 'تم رفض الرد وتحويله'); $('#view').innerHTML = renderOrders(); }
      return;
    }
    if (action === 'rx-forward') {
      const r = DB.rxOrders.find(x => x.id === t.dataset.id);
      if (r) { r.status = 'forwarded'; r.note = 'اتحوّلت لصيدلية أخرى'; toast('تم تحويل روشتة ' + r.num); $('#view').innerHTML = renderOrders(); }
      return;
    }
    if (action === 'save-rx-mode') {
      const auto = $('#rx-auto');
      if (auto) DB.settings.rx.mode = auto.checked ? 'auto' : 'manual';
      toast('تم حفظ إعدادات توجيه الروشتات');
      return;
    }
    if (action === 'dispute-resolve' || action === 'dispute-refund') {
      const d = DB.disputes.find(x => x.id === t.dataset.id);
      if (d) { DB.disputes = DB.disputes.filter(x => x.id !== d.id); toast(action === 'dispute-resolve' ? 'تم حسم النزاع: ' + d.title : 'تم تعويض العميل في: ' + d.title); $('#view').innerHTML = renderOrders(); }
      return;
    }
    if (action === 'quote-approve' || action === 'quote-reject') {
      const q = DB.quotes.find(x => x.id === t.dataset.id);
      if (q) { q.status = action === 'quote-approve' ? 'approved' : 'rejected'; toast(action === 'quote-approve' ? 'تم اعتماد عرض السعر' : 'تم رفض عرض السعر'); $('#view').innerHTML = renderOrders(); }
      return;
    }
    /* ——— a14b: الشركاء ——— */
    if (action === 'doc-approve') { const d = DB.partners.doctors.find(x => x.id === t.dataset.id); if (d) { d.status = 'approved'; toast('تم اعتماد ' + d.name); $('#view').innerHTML = renderPartners(); } return; }
    if (action === 'doc-del') { DB.partners.doctors = DB.partners.doctors.filter(x => x.id !== t.dataset.id); toast('تم حذف الطبيب'); $('#view').innerHTML = renderPartners(); return; }
    if (action === 'doc-add') {
      const n = ($('#dr-name') || {}).value || '', sp = ($('#dr-spec') || {}).value || '', rg = ($('#dr-region') || {}).value || '';
      if (n.trim().length < 3) { toast('اكتب اسم الطبيب (3 حروف على الأقل)'); return; }
      DB.partners.doctors.push({ id: 'dr' + Date.now(), name: n.trim(), spec: sp.trim() || 'عام', region: rg.trim() || 'مركز الرياض', status: 'pending' });
      toast('تمت إضافة ' + n.trim() + ' — بانتظار المراجعة'); $('#view').innerHTML = renderPartners(); return;
    }
    if (action === 'lab-approve') { const l = DB.partners.labs.find(x => x.id === t.dataset.id); if (l) { l.status = 'approved'; toast('تم اعتماد ' + l.name); $('#view').innerHTML = renderPartners(); } return; }
    if (action === 'lab-del') { DB.partners.labs = DB.partners.labs.filter(x => x.id !== t.dataset.id); toast('تم حذف المعمل'); $('#view').innerHTML = renderPartners(); return; }
    if (action === 'lab-add') {
      const n = ($('#lb-name') || {}).value || '', rg = ($('#lb-region') || {}).value || '';
      if (n.trim().length < 3) { toast('اكتب اسم المعمل (3 حروف على الأقل)'); return; }
      DB.partners.labs.push({ id: 'lb' + Date.now(), name: n.trim(), region: rg.trim() || 'مركز الرياض', status: 'pending' });
      toast('تمت إضافة ' + n.trim() + ' — بانتظار المراجعة'); $('#view').innerHTML = renderPartners(); return;
    }
    if (action === 'svc-del') { DB.partners.services = DB.partners.services.filter(x => x.id !== t.dataset.id); toast('تم حذف نوع الخدمة'); $('#view').innerHTML = renderPartners(); return; }
    if (action === 'svc-add') {
      const n = ($('#sv-name') || {}).value || '', c = parseInt((($('#sv-count') || {}).value || '0'), 10) || 0;
      if (n.trim().length < 2) { toast('اكتب اسم نوع الخدمة'); return; }
      DB.partners.services.push({ id: 'svc' + Date.now(), name: n.trim(), providers: c });
      toast('تمت إضافة نوع الخدمة: ' + n.trim()); $('#view').innerHTML = renderPartners(); return;
    }
    if (action === 'shop-stats') {
      const s = DB.settings.delivery.shops.find(x => x.id === t.dataset.id);
      const el = $('#shopStats');
      if (s && el) el.innerHTML = '<div class="card"><h2>إحصائيات — ' + esc(s.name) + '</h2><div class="stat-grid" style="grid-template-columns:repeat(3,1fr)"><div class="stat"><div class="num">24</div><div class="lbl">طلب هذا الأسبوع</div></div><div class="stat"><div class="num">1,850 ج</div><div class="lbl">مبيعات الأسبوع</div></div><div class="stat"><div class="num">' + (s.enabled ? 'مفتوح' : 'مقفول') + '</div><div class="lbl">التوصيل</div></div></div></div>';
      return;
    }
    if (action === 'courier-approve') { const c = DB.partners.couriers.find(x => x.id === t.dataset.id); if (c) { c.status = 'approved'; toast('تم اعتماد ' + c.name); $('#view').innerHTML = renderPartners(); } return; }
    if (action === 'courier-suspend') { const c = DB.partners.couriers.find(x => x.id === t.dataset.id); if (c) { c.status = 'suspended'; toast('تم إيقاف ' + c.name); $('#view').innerHTML = renderPartners(); } return; }
    if (action === 'courier-wallet') {
      const c = DB.partners.couriers.find(x => x.id === t.dataset.id);
      const el = $('#courierWallet');
      if (c && el) {
        const w = DB.money.wallets.find(v => v.courier === c.name);
        el.innerHTML = '<div class="card"><h2>محفظة — ' + esc(c.name) + '</h2><p>الرصيد: <b>' + (w ? w.balance : 0) + ' ج</b></p>' +
          (w && w.txs.length ? '<div class="tbl-wrap"><table class="tbl"><tbody>' + w.txs.map(x => '<tr><td>' + esc(x[0]) + '</td><td><b>' + esc(x[1]) + '</b></td></tr>').join('') + '</tbody></table></div>' : '<p class="muted">مفيش حركات.</p>') + '</div>';
      }
      return;
    }
    /* ——— a14b: السوق والمحتوى ——— */
    if (action === 'listing-approve' || action === 'listing-reject') {
      const l = DB.marketData.listings.find(x => x.id === t.dataset.id);
      if (l) { l.status = action === 'listing-approve' ? 'approved' : 'rejected'; if (action === 'listing-reject') DB.marketData.listings = DB.marketData.listings.filter(x => x.id !== l.id); toast(action === 'listing-approve' ? 'تم اعتماد إعلان «' + l.title + '»' : 'تم رفض إعلان «' + l.title + '»'); $('#view').innerHTML = renderMarket(); }
      return;
    }
    if (action === 'listing-unfeature') {
      const l = DB.marketData.listings.find(x => x.id === t.dataset.id);
      if (l) { l.featured = false; l.featuredDaysLeft = 0; toast('تم إلغاء تمييز إعلان «' + l.title + '»'); $('#view').innerHTML = renderMarket(); }
      return;
    }
    if (action === 'offer-approve' || action === 'offer-reject') {
      const o = DB.marketData.offers.find(x => x.id === t.dataset.id);
      if (o) { o.status = action === 'offer-approve' ? 'approved' : 'rejected'; toast(action === 'offer-approve' ? 'تم اعتماد العرض' : 'تم رفض العرض'); $('#view').innerHTML = renderMarket(); }
      return;
    }
    if (action === 'exchange-takedown') {
      const x = DB.marketData.exchange.find(v => v.id === t.dataset.id);
      if (x) { x.status = 'taken'; toast('تم سحب عرض التبادل'); $('#view').innerHTML = renderMarket(); }
      return;
    }
    if (action === 'chat-view') {
      const el = $('#thread-' + t.dataset.id);
      if (el) el.innerHTML = '<div class="card" style="background:var(--bg)"><h3>المحادثة</h3>' +
        '<p><b>البائع:</b> السعر نهائي يا فندم، والمعاينة قبل الدفع.</p>' +
        '<p><b>المشتري:</b> ممكن تحوّل عربون الأول؟</p>' +
        '<p class="muted small">الرسالة دي هي موضوع البلاغ — طلب تحويل قبل المعاينة مخالف لقواعد السوق.</p></div>';
      return;
    }
    if (action === 'chat-resolve') {
      DB.marketData.chatReports = DB.marketData.chatReports.filter(x => x.id !== t.dataset.id);
      toast('تم حسم البلاغ'); $('#view').innerHTML = renderMarket();
      return;
    }
    if (action === 'campaign-toggle') { const c = DB.marketData.campaigns.find(x => x.id === t.dataset.id); if (c) { c.active = !c.active; toast(c.active ? 'تم تفعيل الحملة' : 'تم إيقاف الحملة'); $('#view').innerHTML = renderMarket(); } return; }
    if (action === 'campaign-del') { DB.marketData.campaigns = DB.marketData.campaigns.filter(x => x.id !== t.dataset.id); toast('تم حذف الحملة'); $('#view').innerHTML = renderMarket(); return; }
    if (action === 'campaign-add') {
      const ti = ($('#cp-title') || {}).value || '', de = ($('#cp-dest') || {}).value || 'المطاعم', un = ($('#cp-until') || {}).value || '';
      if (ti.trim().length < 3) { toast('اكتب عنوان الحملة (3 حروف على الأقل)'); return; }
      DB.marketData.campaigns.push({ id: 'cp' + Date.now(), title: ti.trim(), dest: de, active: true, until: un.trim() || 'حتى نهاية الأسبوع' });
      toast('تمت إضافة الحملة'); $('#view').innerHTML = renderMarket(); return;
    }
    if (action === 'cat-move-up' || action === 'cat-move-down') {
      const arr = DB.marketData.categories;
      const i = arr.findIndex(c => c.name === t.dataset.name);
      const j = action === 'cat-move-up' ? i - 1 : i + 1;
      if (i >= 0 && j >= 0 && j < arr.length) { const tmp = arr[i]; arr[i] = arr[j]; arr[j] = tmp; toast('تم تغيير ترتيب «' + t.dataset.name + '»'); $('#view').innerHTML = renderMarket(); }
      return;
    }
    /* ——— a14b: المال ——— */
    if (action === 'topup-approve' || action === 'topup-reject') {
      const tp = DB.money.topups.find(x => x.id === t.dataset.id);
      if (tp) {
        tp.status = action === 'topup-approve' ? 'approved' : 'rejected';
        if (action === 'topup-approve') { const w = DB.money.wallets.find(v => v.courier === tp.courier); if (w) { w.balance += tp.amount; w.txs.unshift(['شحن محفظة', '+' + tp.amount + ' ج']); } }
        toast(action === 'topup-approve' ? 'تم اعتماد شحن ' + tp.amount + ' ج لـ ' + tp.courier : 'تم رفض الشحن'); $('#view').innerHTML = renderMoney();
      }
      return;
    }
    if (action === 'wallet-add' || action === 'wallet-sub') {
      const w = DB.money.wallets.find(x => x.id === t.dataset.id);
      if (w) { const d = action === 'wallet-add' ? 100 : -100; w.balance = Math.max(0, w.balance + d); w.txs.unshift([action === 'wallet-add' ? 'تعديل أدمن — إضافة' : 'تعديل أدمن — خصم', (d > 0 ? '+' : '') + d + ' ج']); toast('تم تحديث محفظة ' + w.courier + ' — الرصيد ' + w.balance + ' ج'); $('#view').innerHTML = renderMoney(); }
      return;
    }
    /* ——— a14b: المناطق ——— */
    if (action === 'region-add-root') {
      const n = ($('#rg-name') || {}).value || '', lv = ($('#rg-level') || {}).value || 'قرية', co = ($('#rg-coords') || {}).value || '';
      if (n.trim().length < 2) { toast('اكتب اسم المنطقة'); return; }
      const parts = co.split(/[،,]/).map(x => parseFloat(x.trim()));
      DB.regionTree.push({ id: 'r' + Date.now(), name: n.trim(), level: lv, status: 'closed', lat: parts[0] || 0, lng: parts[1] || 0, children: [] });
      toast('تمت إضافة «' + n.trim() + '» — مقفولة افتراضيًا'); $('#view').innerHTML = renderRegions(); return;
    }
    if (action === 'region-add') {
      const parent = findRegion(t.dataset.id);
      if (!parent) return;
      parent.children = parent.children || [];
      parent.children.push({ id: 'r' + Date.now(), name: 'منطقة جديدة', level: 'قرية', status: 'closed', lat: parent.lat, lng: parent.lng, children: [] });
      toast('تمت إضافة منطقة فرعية تحت «' + parent.name + '» — عدّل اسمها من «تعديل»'); $('#view').innerHTML = renderRegions(); return;
    }
    if (action === 'region-edit') {
      const r = findRegion(t.dataset.id);
      const el = $('#regionEdit');
      if (r && el) el.innerHTML = '<div class="card"><h2>تعديل — ' + esc(r.name) + '</h2><div class="grid c3">' +
        '<div class="field"><label class="f" for="rg-edit-name">الاسم</label><input type="text" id="rg-edit-name" value="' + esc(r.name) + '"></div>' +
        '<div class="field"><label class="f" for="rg-edit-lat">خط العرض</label><input type="number" step="0.01" id="rg-edit-lat" value="' + r.lat + '"></div>' +
        '<div class="field"><label class="f" for="rg-edit-lng">خط الطول</label><input type="number" step="0.01" id="rg-edit-lng" value="' + r.lng + '"></div>' +
        '</div><button class="btn" data-action="region-save" data-id="' + r.id + '">حفظ التعديل</button></div>';
      return;
    }
    if (action === 'region-save') {
      const r = findRegion(t.dataset.id);
      if (r) {
        const n = ($('#rg-edit-name') || {}).value || '', la = parseFloat((($('#rg-edit-lat') || {}).value || '0')), ln = parseFloat((($('#rg-edit-lng') || {}).value || '0'));
        if (n.trim()) r.name = n.trim();
        if (!isNaN(la)) r.lat = la;
        if (!isNaN(ln)) r.lng = ln;
        toast('تم حفظ تعديل «' + r.name + '»'); $('#view').innerHTML = renderRegions();
      }
      return;
    }
    /* ——— a14b: المستخدمون والصلاحيات ——— */
    if (action === 'users-search') { state.usersQ = ($('#usersSearch') || {}).value || ''; $('#view').innerHTML = renderUsers(); return; }
    if (action === 'user-activate') { const u = DB.usersList.find(x => x.id === t.dataset.id); if (u) { u.status = 'active'; toast('تم تفعيل حساب ' + u.name + ' — كود الإعداد لمرة واحدة اتبعت'); $('#view').innerHTML = renderUsers(); } return; }
    if (action === 'user-reset') { const u = DB.usersList.find(x => x.id === t.dataset.id); if (u) toast('تم إصدار كود جديد لـ ' + u.name + ' — الكود: 4821 (لمرة واحدة)'); return; }
    if (action === 'matrix-template') { state.matrixRole = t.dataset.role; matrixState = MATRIX_PRESETS[t.dataset.role].rows(); $('#view').innerHTML = renderUsers(); return; }
    if (action === 'matrix-save') { toast('تم حفظ مصفوفة الصلاحيات (قالب: ' + MATRIX_PRESETS[state.matrixRole].label + ')'); return; }
    /* ——— a14b: التقارير والسجل ——— */
    if (action === 'log-search') { state.logQ = ($('#logSearch') || {}).value || ''; $('#view').innerHTML = renderReports(); return; }
    if (action === 'log-filter') { state.logFilter = t.dataset.filter; $('#view').innerHTML = renderReports(); return; }
    if (action === 'save-invites') { toast('تم حفظ إعدادات الدعوات والحدود'); return; }
    if (action === 'save-limits') { toast('تم حفظ الحدود والمهل'); return; }
    if (action === 'save-rx') { toast('تم حفظ إعدادات توجيه الروشتات'); return; }
  });

  /* تفويض تغيير السويتشات */
  $('#view').addEventListener('change', e => {
    const t = e.target.closest('[data-action]');
    if (!t) return;
    const action = t.dataset.action;
    if (action === 'delivery-global') {
      DB.settings.delivery[t.dataset.key] = t.checked;
      toast(t.checked ? 'تم تفعيل الدليفري' : 'تم إيقاف الدليفري');
      return;
    }
    if (action === 'shop-delivery') {
      const s = DB.settings.delivery.shops.find(x => x.id === t.dataset.id);
      if (s) { s.enabled = t.checked; toast(s.name + ': التوصيل ' + (t.checked ? 'اتفتح' : 'اتقفل')); renderContent(); }
      return;
    }
    if (action === 'pharm-distribution') {
      const p = DB.settings.delivery.pharmacies.find(x => x.id === t.dataset.id);
      if (p) { p.distribution = t.checked; toast(p.name + ': ' + (t.checked ? 'بقت مشاركة في التوزيع' : 'خرجت من التوزيع')); renderContent(); }
      return;
    }
    if (action === 'region-toggle') {
      const r = DB.circle.regions.find(x => x.id === t.dataset.id);
      if (r) { r.status = t.checked ? 'open' : 'closed'; toast(r.name + ': ' + (t.checked ? 'اتفتحت' : 'اتقفلت')); $('#view').innerHTML = renderCircle(); }
      return;
    }
    /* ——— a14b: تغييرات السوق والمناطق والمستخدمين ——— */
    if (action === 'listing-feature') {
      const l = DB.marketData.listings.find(x => x.id === t.dataset.id);
      if (l && t.value) { l.featured = true; l.featuredDaysLeft = parseInt(t.value, 10); toast('تم تمييز إعلان «' + l.title + '» لمدة ' + daysWord(l.featuredDaysLeft)); $('#view').innerHTML = renderMarket(); }
      return;
    }
    if (action === 'home-toggle') {
      const h = DB.marketData.homeSections.find(x => x.id === t.dataset.id);
      if (h) { h.on = t.checked; toast(h.name + ': ' + (t.checked ? 'ظهر في الرئيسية' : 'اتخفى من الرئيسية')); renderContent(); }
      return;
    }
    if (action === 'region-tree-toggle') {
      const r = findRegion(t.dataset.id);
      if (r) { r.status = t.checked ? 'open' : 'closed'; toast(r.name + ': ' + (t.checked ? 'اتفتحت' : 'اتقفلت')); renderContent(); }
      return;
    }
    if (action === 'role-change') {
      const u = DB.usersList.find(x => x.id === t.dataset.id);
      if (u) { u.role = t.value; u.roleLabel = ROLE_LABELS[t.value]; toast('تم تغيير دور ' + u.name + ' إلى «' + u.roleLabel + '» (POST /api/admin/users/' + u.id + '/role)'); renderContent(); }
      return;
    }
    if (action === 'matrix-toggle') {
      const i = parseInt(t.dataset.i, 10), j = parseInt(t.dataset.j, 10);
      matrixState[i][j] = t.checked ? 1 : 0;
      return;
    }
  });

  window.addEventListener('hashchange', render);
  if (!location.hash) location.hash = '#/overview';
  render();
});
