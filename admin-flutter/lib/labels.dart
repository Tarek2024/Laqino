/// نصوص عربية للحالات — نفس مفردات لوحة الإدارة (static/js/admin.js MON_ST)
/// عشان الأدمن يشوف نفس الكلام اللي متعوّد عليه في اللوحة.
/// كل خرائط الترجمة في التطبيق مكانها هنا (مفيش خرايط مكررة جوه الشاشات).
const Map<String, String> kStatusLabels = {
  'new': 'جديد',
  'searching': 'بحث عن مندوب',
  'assigned': 'معيّن',
  'heading_pickup': 'في الطريق للاستلام',
  'picked_up': 'مع المندوب',
  'collecting': 'بيجمع الطلب',
  'heading_customer': 'في الطريق للعميل',
  'arrived': 'وصل',
  'awaiting_confirmation': 'بانتظار تأكيد',
  'completed': 'مكتمل',
  'cancelled': 'ملغي',
  'rejected': 'مرفوض',
  'disputed': 'اعتراض',
  'pending': 'بانتظار التوزيع',
  'forwarded': 'عند الصيدليات',
  'closed': 'مغلقة',
};

String statusLabel(String? status) {
  if (status == null || status.isEmpty) return '—';
  return kStatusLabels[status] ?? status;
}

/// الحالات اللي «شغّالة دلوقتي» — الطلب لسه مخلصش.
const Set<String> kLiveStatuses = {
  'new',
  'searching',
  'assigned',
  'heading_pickup',
  'picked_up',
  'heading_customer',
  'arrived',
  'awaiting_confirmation',
};

/// نوع الصف في مركز العمليات (`kind` من السيرفر).
const Map<String, String> kKindAr = {
  'rx': 'روشتة',
  'delivery': 'طلب دليفري',
  'cart': 'طلب سلة',
  'courier': 'طلب مندوب',
  'product': 'طلب منتجات',
};

/// prescriptions.kind: روشتة عادية أو بحث نواقص (أصناف مطلوبة من غير صورة روشتة).
const Map<String, String> kRxKindAr = {'rx': 'روشتة', 'item': 'بحث نواقص'};

/// شكل رد الصيدلية (rx.reply_shape).
const Map<String, String> kShapeAr = {'full': 'رد كامل', 'partial': 'رد جزئي', 'refused': 'رفض'};

/// اعتماد الإدارة على رد الصيدلية (prescription_responses.review).
const Map<String, String> kReviewAr = {
  'approved': 'معتمد',
  'pending': 'بانتظار اعتماد الإدارة',
  'rejected': 'مرفوض',
};

/// حالة البحث في الروشتة (rx.search_state).
const Map<String, String> kSearchAr = {
  'searching': 'البحث شغال',
  'awaiting_partial_approval': 'رد بانتظار اعتماد الإدارة',
  'ended_partial': 'البحث انتهى — فيه أفضل رد جزئي',
  'partial_accepted': 'العميل قبل رد جزئي',
  'ended_none': 'البحث انتهى بلا رد',
  'complete': 'اكتمل',
  'not_enabled': 'توزيع يدوي — مستنية تحويل',
};

/// حالة المحطة جوه طلب السلة (cart_stops.stop_status).
const Map<String, String> kStopAr = {
  'new': 'مستنية رد المحل',
  'accepted': 'المحل قبل',
  'ready': 'جاهز للاستلام',
  'picked': 'اتاخد من المحل',
  'rejected': 'اعتذر / انتهت المهلة',
};

/// حالة الصيدلية في حلقة البحث (rx.monitor_row pharmacies[].state) — كانت بتطلع إنجليزي خام.
const Map<String, String> kPoolAr = {
  'received': 'اتسلمت، مستنية رد',
  'replied': 'ردت',
  'reserved': 'حاجزة الطلب',
  'declined': 'اعتذرت',
  'offered': 'معروض عليها',
  'claim_expired': 'حجزها انتهى',
  'admin_direct': 'توجيه إداري',
  'withdrawn': 'اتسحبت منها',
  'taken': 'خدها غيرها',
  'offer_expired': 'العرض انتهى',
  'direct': 'توجيه مباشر',
};

String poolLabel(String? state) {
  if (state == null || state.isEmpty) return '';
  return kPoolAr[state] ?? state;
}

/// حالة الأجرة (delivery_orders.fare_status / cart_orders.fare_status).
const Map<String, String> kFareAr = {
  'none': 'لسه ما اتحددتش',
  'draft': 'المندوب بيحدد الأجرة',
  'proposed': 'مقترحة للعميل — مستنية موافقته',
  'approved': 'معتمدة',
};

String money(num? value) {
  if (value == null) return '—';
  final d = value.toDouble();
  final s = d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
  return '$s ج';
}

String timeAgo(int? ts, {DateTime? now}) {
  if (ts == null || ts <= 0) return '—';
  final n = now ?? DateTime.now();
  final d = n.difference(DateTime.fromMillisecondsSinceEpoch(ts * 1000));
  if (d.inSeconds < 60) return 'الآن';
  if (d.inMinutes < 60) return 'من ${d.inMinutes} دقيقة';
  if (d.inHours < 24) return 'من ${d.inHours} ساعة';
  if (d.inDays < 30) return 'من ${d.inDays} يوم';
  final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  return '${dt.day}/${dt.month}/${dt.year}';
}
