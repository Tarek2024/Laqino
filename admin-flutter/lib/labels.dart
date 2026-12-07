/// نصوص عربية للحالات — نفس مفردات لوحة الإدارة (static/js/admin.js MON_ST)
/// عشان الأدمن يشوف نفس الكلام اللي متعوّد عليه في اللوحة.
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
