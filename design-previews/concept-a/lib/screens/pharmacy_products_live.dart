import '../square_image.dart';
import 'dart:convert';
import '../ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../theme.dart';
import '../net_image.dart';

String _e(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// «منتجاتي» و«طلبات المنتجات» للصيدلية — نفس مسارات main:
/// GET/POST /api/provider/products، POST /api/provider/products/<id>/(confirm|delete)
/// GET /api/provider/product-orders، POST /api/provider/product-orders/<id>/(accept|ready|reject)
/// سقف صور المنتج الواحد — نفس رقم السيرفر (products.py: MAX_IMAGES = 3).
/// السيرفر بيرفض أي قائمة أكبر، فالواجهة لازم تمنعه قبل الرفع مش بعده.
const int maxImagesPerProduct = 3;

/// منتقي صور المنتج. الاختبارات بتستبدله عشان تضيف صور من غير منتقي النظام.
Future<List<XFile>> Function() pickProductImages =
    () => ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 85);

/// «فاضل لك كام صورة» — بجملة عربية سليمة للواحد والاتنين.
String slotsHint(int slots) => slots == 1
    ? 'فاضل لك صورة واحدة'
    : (slots == 2 ? 'فاضل لك صورتين' : trArgs('فاضل لك {0} صور', [slots]));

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

  /// صورة المنتج المصغّرة في كارت «منتجاتي»: نفس نمط كارت العميل —
  /// productImageUrl(offerId, fileId) وأيقونة بديلة لما مفيش صور.
  Widget _thumb(Map p) {
    final id = (p['id'] as num?)?.toInt() ?? 0;
    final imgs = (p['images'] as List?) ?? const [];
    final fileId = imgs.isEmpty ? null : (imgs.first as num?)?.toInt();
    final fallback = Container(
      key: Key('pp_thumb_empty_$id'),
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(11)),
      child: Icon(Icons.medication_outlined, color: AppColors.green, size: 22),
    );
    if (id <= 0 || fileId == null) return fallback;
    // البديل عند فشل تحميل الصورة له مفتاح مختلف، عشان الاختبار يفرّق بين
    // «مفيش صور» و«فيه صورة بس مش اتحمّلت».
    final loadFailed = Container(
      key: Key('pp_thumb_fallback_$id'),
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(11)),
      child: Icon(Icons.medication_outlined, color: AppColors.green, size: 22),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SquareImage(
        image: netImage(live.client.productImageUrl(id, fileId),
            cacheWidth: 192),
        key: Key('pp_thumb_$id'),
        width: 48,
        height: 48,
        errorBuilder: (_, __, ___) => loadFailed,
      ),
    );
  }

  /// صورة محفوظة في شيت التعديل: ضغطة على العلامة تشيلها من اللي هيتبعت
  /// (أو ترجّعها)، من غير ما تمسحها من السيرفر قبل الحفظ.
  Widget _existingImage(void Function(void Function()) setSheet, List<int> keep, int productId, int fileId) {
    final on = keep.contains(fileId);
    return Stack(children: [
      Opacity(
        opacity: on ? 1 : .35,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SquareImage(
            image: netImage(live.client.productImageUrl(productId, fileId),
                cacheWidth: 288),
            key: Key('pp_img_$fileId'),
            width: 72,
            height: 72,
            errorBuilder: (_, __, ___) => Container(
                width: 72,
                height: 72,
                color: AppColors.greenSoft,
                child: Icon(Icons.image_outlined, color: AppColors.green)),
          ),
        ),
      ),
      Positioned(
        top: 0,
        right: 0,
        child: InkWell(
          key: Key('pp_img_remove_$fileId'),
          onTap: () => setSheet(() => on ? keep.remove(fileId) : keep.add(fileId)),
          child: Container(
            decoration: BoxDecoration(color: on ? AppColors.red : AppColors.green, shape: BoxShape.circle),
            padding: const EdgeInsets.all(3),
            child: Icon(on ? Icons.close : Icons.undo, size: 14, color: Colors.white),
          ),
        ),
      ),
    ]);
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

  /// إضافة أو تعديل منتج (main: /provider/products و/provider/products/<id>/edit).
  /// الحقول: الاسم، الماركة، التصنيف (إجباري، من غير اختيار مسبق)، السعر، السعر قبل الخصم، الوصف، وحتى 3 صور (4 ميجا للصورة).
  Future<void> _productSheet({Map? existing}) async {
    final editing = existing != null;
    final title = TextEditingController(text: editing ? '${existing['title'] ?? ''}' : '');
    final brand = TextEditingController(text: editing ? '${existing['brand'] ?? ''}' : '');
    final price = TextEditingController(text: editing ? '${existing['price'] ?? ''}' : '');
    final oldPrice = TextEditingController(text: editing && existing['old_price'] != null ? '${existing['old_price']}' : '');
    final desc = TextEditingController(text: editing ? '${existing['description'] ?? ''}' : '');
    int? cat = editing ? (existing['category_id'] as num?)?.toInt() : null;
    List cats = [];
    try {
      cats = await live.client.productCategories(regionId: live.activeRegionId);
    } catch (_) {}
    if (cats.isEmpty) {
      if (mounted) showAppSnack(context, 'لا توجد تصنيفات منتجات متاحة — اطلب من الإدارة تفعيل تصنيفات القسم الطبي');
      return;
    }
    if (cat != null && !cats.whereType<Map>().any((c) => (c['id'] as num).toInt() == cat)) cat = null;
    final picked = <XFile>[];
    // الصور المحفوظة في وضع التعديل. السيرفر بيستبدل كل صور المنتج في كل
    // edit، فلازم نبعت اللي فضل منها — وإلا صورة موجودة تتمسح من غير ما
    // المستخدم يطلب.
    // كل صور المنتج المحفوظة. القسم بيفضل معروض طول ما فيه صور محفوظة، حتى
    // لو المستخدم شالهم كلهم من اللي هيتبعت (الإزالة علامة ولها تراجع).
    final savedImgs = <int>[
      if (editing)
        for (final i in ((existing['images'] as List?) ?? const []))
          if (i is num) i.toInt()
    ];
    final keep = <int>[...savedImgs];
    String? err;
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppDirectionality(child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(editing ? 'تعديل المنتج' : 'أضف منتج', style: titleSm),
                if (editing) Text('تغيير الاسم أو الوصف أو التصنيف أو الصور بيرجّع المنتج لمراجعة الإدارة. تغيير السعر بس مش بيرجّعه.', style: caption),
                const SizedBox(height: 8),
                TextField(key: Key('pp_title'), controller: title, maxLength: 120, style: t(14, weight: FontWeight.w700), decoration: InputDecoration(labelText: tr('اسم المنتج'), counterText: '')),
                TextField(key: Key('pp_brand'), controller: brand, maxLength: 60, style: t(14, weight: FontWeight.w700), decoration: InputDecoration(labelText: tr('الماركة (اختياري)'), counterText: '')),
                DropdownButtonFormField<int>(
                  key: Key('pp_cat'),
                  initialValue: cat,
                  decoration: InputDecoration(labelText: tr('التصنيف (إجباري)')),
                  hint: const Text('اختار التصنيف'),
                  items: [for (final c in cats.whereType<Map>()) DropdownMenuItem(value: (c['id'] as num).toInt(), child: Text(pickName(c, 'name')))],
                  onChanged: (v) => setSheet(() => cat = v),
                ),
                TextField(key: const Key('pp_price'), controller: price, keyboardType: TextInputType.number, style: t(14, weight: FontWeight.w700), decoration: InputDecoration(labelText: tr('السعر'))),
                TextField(key: const Key('pp_old_price'), controller: oldPrice, keyboardType: TextInputType.number, style: t(14, weight: FontWeight.w700), decoration: InputDecoration(labelText: tr('السعر قبل الخصم (اختياري)'))),
                TextField(key: const Key('pp_desc'), controller: desc, maxLength: 1000, maxLines: 3, style: t(14, weight: FontWeight.w700), decoration: InputDecoration(labelText: tr('وصف (اختياري)'), counterText: '')),
                const SizedBox(height: 6),
                if (editing && savedImgs.isNotEmpty) ...[
                  Text('صور المنتج الحالية', style: caption),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final i in savedImgs)
                      _existingImage(setSheet, keep, (existing['id'] as num).toInt(), i),
                  ]),
                  const SizedBox(height: 8),
                ],
                // السقف للمنتج كله (المحفوظة + الجديدة). المحفوظة اللي لسه
                // مختارة بتاخد من السقف، فالمتاح للجديد = 3 - عددها — وإلا
                // الرفع بينجح والتعديل بيرفض على السيرفر والصور تفضل يتيمة.
                Builder(builder: (_) {
                  final slots = maxImagesPerProduct - keep.length;
                  return Row(children: [
                    OutlinedButton.icon(
                      key: const Key('pp_pick_images'),
                      onPressed: () async {
                        if (slots <= 0) {
                          setSheet(() => err = 'الحد الأقصى 3 صور — شيل صورة محفوظة الأول');
                          return;
                        }
                        final r = await pickProductImages();
                        if (r.isEmpty) return;
                        for (final f in r) {
                          if (await f.length() > 4000000) { setSheet(() => err = 'الصورة كبيرة (الحد 4 ميجابايت)'); return; }
                        }
                        final take = r.length > slots ? r.sublist(0, slots) : r;
                        setSheet(() {
                          picked..clear()..addAll(take);
                          err = r.length > slots ? slotsHint(slots) : null;
                        });
                      },
                      icon: Icon(Icons.add_photo_alternate_outlined, size: 18),
                      label: const Text('صور المنتج (حتى 3)'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            picked.isNotEmpty
                                ? trArgs('{0} صورة جاهزة', [picked.length])
                                : slots <= 0
                                    ? 'مفيش مكان لصور جديدة'
                                    : (editing && savedImgs.isNotEmpty && keep.isEmpty)
                                        ? 'مفيش صور هتتبعت'
                                        : (editing && keep.isNotEmpty ? slotsHint(slots) : 'من غير صور'),
                            key: const Key('pp_slots_hint'),
                            style: caption)),
                  ]);
                }),
                if (err != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(err!, key: const Key('pp_err'), style: t(12, weight: FontWeight.w700, color: AppColors.red))),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('provider_add_product'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () {
                      final pr = double.tryParse(price.text.trim());
                      final op = oldPrice.text.trim().isEmpty ? null : double.tryParse(oldPrice.text.trim());
                      String? e;
                      if (title.text.trim().length < 3) {
                        e = 'اسم المنتج من 3 حروف على الأقل';
                      } else if (cat == null) {
                        e = 'اختار التصنيف';
                      } else if (pr == null || pr <= 0) {
                        e = 'اكتب السعر';
                      } else if (oldPrice.text.trim().isNotEmpty && (op == null || op <= pr)) {
                        e = 'السعر قبل الخصم لازم يكون أكبر من السعر الحالي';
                      } else if (keep.length + picked.length > maxImagesPerProduct) {
                        e = 'عدد الصور أكتر من 3';
                      }
                      if (e != null) { setSheet(() => err = e); return; }
                      Navigator.of(ctx).pop(true);
                    },
                    child: Text(editing ? 'احفظ التعديل' : 'أضف (بيتبعت لمراجعة الإدارة)', style: t(13, weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _act(() async {
      // نفس مسار main: الصور تترفع على /listings/images الأول وبعدين المنتج بـ image_file_ids.
      final uploaded = <int>[];
      for (final f in picked) {
        uploaded.add(await live.client.uploadMarketImageBase64(base64Encode(await f.readAsBytes())));
      }
      // التعديل بيبعت الصور المحفوظة اللي فضلت + الجديدة (السيرفر بيستبدل).
      final List<int>? ids = editing ? [...keep, ...uploaded] : (uploaded.isEmpty ? null : uploaded);
      final op = oldPrice.text.trim().isEmpty ? null : double.tryParse(oldPrice.text.trim());
      if (editing) {
        await live.client.providerEditProduct((existing['id'] as num).toInt(),
            title: title.text.trim(), price: double.parse(price.text.trim()), brand: brand.text.trim(), categoryId: cat!,
            oldPrice: op, description: desc.text.trim(), imageFileIds: ids);
      } else {
        await live.client.providerAddProduct(
            title: title.text.trim(), price: double.parse(price.text.trim()), brand: brand.text.trim(), categoryId: cat,
            oldPrice: op, description: desc.text.trim(), imageFileIds: ids);
      }
    }, editing ? 'اتحفظ التعديل' : 'المنتج اتبعت لمراجعة الإدارة');
  }

  Future<void> _addProduct() => _productSheet();

  /// تغيير السعر من القايمة (main: pu → /confirm بالسعر الجديد).
  Future<void> _changePrice(Map p) async {
    final c = TextEditingController(text: '${p['price'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDirectionality(child: AlertDialog(
          title: Text('السعر الحالي'),
          content: TextField(key: Key('pp_new_price'), controller: c, keyboardType: TextInputType.number, decoration: InputDecoration(hintText: tr('السعر الحالي (أو سيبه زي ما هو لتأكيده بس)'))),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('إلغاء')),
            FilledButton(key: Key('pp_new_price_ok'), onPressed: () => Navigator.of(ctx).pop(true), child: const Text('تأكيد')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final v = double.tryParse(c.text.trim());
    if (v == null || v <= 0) { if (mounted) showAppSnack(context, 'اكتب سعر صحيح'); return; }
    await _act(() => live.client.providerConfirmProduct((p['id'] as num).toInt(), price: v, available: p['available'] != 0 && p['available'] != false), 'السعر اتأكد');
  }

  Future<void> _reject(int id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDirectionality(child: AlertDialog(
          title: Text('سبب الرفض'),
          content: TextField(controller: reason, decoration: InputDecoration(hintText: tr('اكتب السبب للعميل'))),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('إلغاء')),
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
    AppLangScope.of(context);
    AppLangScope.of(context);
    if (_loading) return Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.orange)));
    if (_error != null) return AppCard(child: Text(_error!, style: caption));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(title: 'منتجاتي'),
      SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: Key('provider_products_add_btn'),
          onPressed: _busy ? null : _addProduct,
          icon: Icon(Icons.add_outlined, size: 18),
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
                _thumb(p),
                const SizedBox(width: 10),
                Expanded(child: Text(entityTitle(p), style: bodyBold)),
                Text(trArgs('{0} ج', [((p['price'] as num?) ?? 0).round()]), style: caption),
              ]),
              const SizedBox(height: 2),
              Text('${tr(_st['${p['status']}'] ?? '${p['status']}')} • ${p['category'] ?? ''}${(p['available'] == 0 || p['available'] == false) ? ' • ${tr('غير متوفر')}' : ''}', style: caption),
              if ('${p['reject_reason'] ?? ''}'.isNotEmpty) Text(trArgs('سبب الرفض: {0}', [p['reject_reason']]), style: caption),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  key: Key('pp_edit_${p['id']}'),
                  onPressed: _busy ? null : () => _productSheet(existing: p),
                  child: Text('تعديل', style: t(12, weight: FontWeight.w800, color: AppColors.heading)),
                ),
                if ('${p['status']}' == 'approved') ...[
                  TextButton(
                    key: Key('pp_price_${p['id']}'),
                    onPressed: _busy ? null : () => _changePrice(p),
                    child: Text('تغيير السعر', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                  ),
                  TextButton(
                    key: Key('pp_avail_${p['id']}'),
                    onPressed: _busy
                        ? null
                        : () => _act(() => live.client.providerConfirmProduct((p['id'] as num).toInt(), available: !(p['available'] != 0 && p['available'] != false)),
                            (p['available'] != 0 && p['available'] != false) ? 'اتقفل التوفر' : 'اتفتح التوفر'),
                    child: Text((p['available'] != 0 && p['available'] != false) ? 'غير متوفر' : 'متوفر', style: t(12, weight: FontWeight.w800, color: AppColors.green)),
                  ),
                ],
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
                Expanded(child: Text(trArgs('طلب #{0} — {1} ج', [o['id'], ((o['items_total'] as num?) ?? 0).round()]), style: bodyBold)),
                if (o['delivered'] == true)
                  Container(
                    key: Key('pp_delivered_${o['id']}'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: AppColors.greenSoft, borderRadius: BorderRadius.circular(8)),
                    child: Text('تم التسليم',
                        style: t(12, weight: FontWeight.w800, color: AppColors.green)),
                  )
                else
                  Text(_st['${o['status']}'] ?? '${o['status']}', style: caption),
              ]),
              for (final it in ((o['items'] as List?) ?? const []).whereType<Map>())
                Text('${it['qty']}× ${pickName(it, 'name')}', style: caption),
              if ('${o['note'] ?? ''}'.isNotEmpty) Text(trArgs('ملاحظة: {0}', [o['note']]), style: caption),
              if (o['courier_name'] != null) Text(trArgs('المندوب: {0}', [o['courier_name']]), style: caption),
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
                    child: Text('جاهز', style: t(12, weight: FontWeight.w800, color: AppColors.heading)),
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
