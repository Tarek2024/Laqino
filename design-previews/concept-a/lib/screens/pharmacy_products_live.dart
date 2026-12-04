import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../theme.dart';

String _e(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

/// «منتجاتي» و«طلبات المنتجات» للصيدلية — نفس مسارات main:
/// GET/POST /api/provider/products، POST /api/provider/products/<id>/(confirm|delete)
/// GET /api/provider/product-orders، POST /api/provider/product-orders/<id>/(accept|ready|reject)
class PharmacyProductsTab extends StatefulWidget {
  const PharmacyProductsTab({super.key});
  @override
  State<PharmacyProductsTab> createState() => _PharmacyProductsTabState();
}

class _PharmacyProductsTabState extends State<PharmacyProductsTab> {
  List _products = [], _orders = [];
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await live.client.providerProducts();
      final o = await live.client.providerProductOrders();
      if (!mounted) return;
      setState(() { _products = p; _orders = o; _loading = false; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = _e(e); });
    }
  }

  static const _st = {
    'pending': 'بانتظار مراجعة الإدارة',
    'approved': 'منشور',
    'rejected': 'مرفوض',
    'new': 'طلب جديد',
    'accepted': 'مقبول — بيتحول لتوصيل',
    'ready': 'جاهز',
    'cancelled': 'ملغي',
  };

  Future<void> _act(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) showAppSnack(context, ok);
    } catch (e) {
      if (mounted) showAppSnack(context, _e(e));
    }
    if (mounted) setState(() => _busy = false);
    _load();
  }

  Future<void> _addProduct() async {
    final title = TextEditingController(), brand = TextEditingController(), price = TextEditingController();
    int? cat;
    List cats = [];
    try {
      cats = await live.client.productCategories(regionId: live.userRegionId);
    } catch (_) {}
    // أول تصنيف افتراضيًا (الإدارة بتحدد الأقسام الطبية؛ المنتج لازم تصنيف)
    if (cats.isNotEmpty) cat = ((cats.first as Map)['id'] as num).toInt();
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('أضف منتج', style: titleSm),
                const SizedBox(height: 8),
                TextField(controller: title, style: t(14, weight: FontWeight.w700), decoration: const InputDecoration(labelText: 'اسم المنتج')),
                TextField(controller: brand, style: t(14, weight: FontWeight.w700), decoration: const InputDecoration(labelText: 'الماركة (اختياري)')),
                TextField(controller: price, keyboardType: TextInputType.number, style: t(14, weight: FontWeight.w700), decoration: const InputDecoration(labelText: 'السعر')),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: cat,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: [for (final c in cats.whereType<Map>()) DropdownMenuItem(value: (c['id'] as num).toInt(), child: Text('${c['name']}'))],
                  onChanged: (v) => setSheet(() => cat = v),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('provider_add_product'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text('أضف (بيتبعت لمراجعة الإدارة)', style: t(13, weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _act(
      () => live.client.providerAddProduct(
          title: title.text.trim(),
          price: double.tryParse(price.text.trim()) ?? 0,
          brand: brand.text.trim(),
          categoryId: cat),
      'المنتج اتبعت لمراجعة الإدارة',
    );
  }

  Future<void> _reject(int id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('سبب الرفض'),
          content: TextField(controller: reason, decoration: const InputDecoration(hintText: 'اكتب السبب للعميل')),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('ارفض')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _act(() => live.client.providerProductOrderAct(id, 'reject', reason: reason.text.trim()), 'اترفض الطلب');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.orange)));
    if (_error != null) return AppCard(child: Text(_error!, style: caption));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader(title: 'منتجاتي'),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const Key('provider_products_add_btn'),
          onPressed: _busy ? null : _addProduct,
          icon: const Icon(Icons.add_outlined, size: 18),
          label: const Text('أضف منتج'),
          style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.orange)),
        ),
      ),
      const SizedBox(height: 10),
      if (_products.isEmpty)
        AppCard(child: Text('مفيش منتجات لسه — ضيف أول منتج', style: caption))
      else
        for (final p in _products.whereType<Map>()) ...[
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${p['title'] ?? ''}', style: bodyBold)),
                Text('${((p['price'] as num?) ?? 0).round()} ج', style: caption),
              ]),
              const SizedBox(height: 2),
              Text('${_st['${p['status']}'] ?? p['status']} • ${p['category'] ?? ''}', style: caption),
              if ('${p['reject_reason'] ?? ''}'.isNotEmpty) Text('سبب الرفض: ${p['reject_reason']}', style: caption),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if ('${p['status']}' == 'approved')
                  TextButton(
                    onPressed: _busy ? null : () => _act(() => live.client.providerConfirmProduct((p['id'] as num).toInt(), price: ((p['price'] as num?) ?? 0).toDouble()), 'اتأكد التوفر والسعر'),
                    child: Text('تأكيد التوفر', style: t(12, weight: FontWeight.w800, color: AppColors.green)),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _act(() => live.client.providerDeleteProduct((p['id'] as num).toInt()), 'اتحذف المنتج'),
                  child: Text('حذف', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 8),
        ],
      const SizedBox(height: 16),
      const SectionHeader(title: 'طلبات المنتجات'),
      const SizedBox(height: 8),
      if (_orders.isEmpty)
        AppCard(child: Text('مفيش طلبات منتجات', style: caption))
      else
        for (final o in _orders.whereType<Map>()) ...[
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('طلب #${o['id']} — ${((o['items_total'] as num?) ?? 0).round()} ج', style: bodyBold)),
                Text(_st['${o['status']}'] ?? '${o['status']}', style: caption),
              ]),
              for (final it in ((o['items'] as List?) ?? const []).whereType<Map>())
                Text('${it['qty']}× ${it['name']}', style: caption),
              if ('${o['note'] ?? ''}'.isNotEmpty) Text('ملاحظة: ${o['note']}', style: caption),
              if (o['courier_name'] != null) Text('المندوب: ${o['courier_name']}', style: caption),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (o['can_accept'] == true)
                  TextButton(
                    onPressed: _busy ? null : () => _act(() => live.client.providerProductOrderAct((o['id'] as num).toInt(), 'accept'), 'اتقبل الطلب واتحول لتوصيل'),
                    child: Text('اقبل', style: t(12, weight: FontWeight.w800, color: AppColors.green)),
                  ),
                if (o['can_ready'] == true)
                  TextButton(
                    onPressed: _busy ? null : () => _act(() => live.client.providerProductOrderAct((o['id'] as num).toInt(), 'ready'), 'اتعلم جاهز'),
                    child: Text('جاهز', style: t(12, weight: FontWeight.w800, color: AppColors.navy)),
                  ),
                if (o['can_reject'] == true)
                  TextButton(
                    onPressed: _busy ? null : () => _reject((o['id'] as num).toInt()),
                    child: Text('رفض', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                  ),
              ]),
            ]),
          ),
          const SizedBox(height: 8),
        ],
    ]);
  }
}
