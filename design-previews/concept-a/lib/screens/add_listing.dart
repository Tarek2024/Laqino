import '../square_image.dart';
import 'dart:convert';
import 'dart:typed_data';

import '../ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../region_api.dart';
import '../theme.dart';
import '../drafts.dart';

/// a15c — Egyptian mobile validation: exactly 11 digits, nothing
/// else. Pure Dart (no widget dependency) so it is unit-testable in
/// isolation.
bool isValidEgyptianPhone(String value) =>
    RegExp(r'^[0-9]{11}$').hasMatch(value.trim());

/// a15b — minimal add-listing screen (demo only, no network).
/// There is NO add-listing screen in concept-a before this patch:
/// the market «أضف إعلان جديد» button only showed a SnackBar
/// (adding is from the Laqino website). This screen exists so the
/// contact-method choice (a15) can be made at creation time.
/// Form: photos (max 3, from the existing demo ad assets — the
/// first one becomes the listing photo), title, price (EGP),
/// category, region, description, and a «طريقة التواصل» section
/// (شات فقط / تليفون / الاتنين, default الاتنين).
/// Publish inserts a MarketAd at the top of the in-memory
/// `marketAds` list (badge «تجريبي») and pops with `true` so the
/// market rebuilds and the new listing shows immediately.
/// Entry points: market «أضف إعلان جديد» (demo mode only — live
/// mode keeps the old SnackBar) + ?page=add-listing.
class AddListingScreen extends StatefulWidget {
  const AddListingScreen({super.key});

  @override
  State<AddListingScreen> createState() => _AddListingScreenState();
}

class _AddListingScreenState extends State<AddListingScreen> {
  // سقف صور الإعلان في التطبيق = سقف السيرفر نفسه (market.MAX_LISTING_IMAGES = 8).
  static const _maxPhotos = 8;

  // Category icon + colors, matching the existing demo ads.
  static const _catStyle = {
    'سيارات': (
      Icons.directions_car_outlined,
      Color(0xFF0C1A30),
      Color(0xFF1D3A6E),
    ),
    'ملابس': (
      Icons.checkroom_outlined,
      Color(0xFFEC4899),
      Color(0xFF9D174D),
    ),
    'موبايلات': (
      Icons.smartphone_outlined,
      Color(0xFF1B2433),
      Color(0xFF475569),
    ),
    'أثاث': (
      Icons.weekend_outlined,
      Color(0xFFB45309),
      Color(0xFF78350F),
    ),
    'عقارات': (
      Icons.apartment_outlined,
      Color(0xFF00B15E),
      Color(0xFF065F46),
    ),
    'أجهزة': (
      Icons.local_laundry_service_outlined,
      Color(0xFF0284C7),
      Color(0xFF0C4A6E),
    ),
  };

  final _titleCtl = TextEditingController();
  final _priceCtl = TextEditingController();
  final _descCtl = TextEditingController();
  // a15-live: category-specific fields from GET /categories/<id>/fields
  List<Map> _catFields = const [];
  final Map<String, TextEditingController> _fieldCtl = {};
  final Map<String, String> _fieldSel = {};

  Future<void> _loadCatFields() async {
    if (!live.active) return;
    final cat = _liveCats.where((c) => c.name == _category).firstOrNull;
    if (cat == null) return;
    try {
      final f = (await live.client.categoryFields(cat.id))
          .where((x) => x['key'] != 'price')
          .toList();
      if (!mounted) return;
      setState(() {
        _catFields = f;
        _fieldCtl.clear();
        _fieldSel.clear();
        for (final x in f) {
          _fieldCtl['${x['key']}'] = TextEditingController();
        }
      });
    } catch (_) {
      if (mounted) setState(() => _catFields = const []);
    }
  }

  Map<String, dynamic> _collectFields() {
    final out = <String, dynamic>{};
    for (final x in _catFields) {
      final k = '${x['key']}';
      final v = x['type'] == 'select' ? (_fieldSel[k] ?? '') : (_fieldCtl[k]?.text.trim() ?? '');
      if (v.isNotEmpty) out[k] = v;
    }
    return out;
  }

  List<Widget> _catFieldWidgets() {
    return [
      for (final x in _catFields) ...[
        _label('${x['label_ar']}${x['required'] == 1 || x['required'] == true ? ' *' : ''}'),
        if (x['type'] == 'select')
          DropdownButtonFormField<String>(
            key: Key('listing_f_${x['key']}'),
            initialValue: _fieldSel['${x['key']}'],
            items: [
              for (final o in (x['options'] is String
                  ? (jsonDecode(x['options']) as List)
                  : ((x['options'] as List?) ?? const [])))
                DropdownMenuItem(value: '$o', child: Text('$o')),
            ],
            onChanged: (v) => setState(() => _fieldSel['${x['key']}'] = v ?? ''),
          )
        else
          TextField(
            key: Key('listing_f_${x['key']}'),
            controller: _fieldCtl['${x['key']}'],
            keyboardType: (x['type'] == 'number') ? TextInputType.number : TextInputType.text,
          ),
        const SizedBox(height: 12),
      ],
    ];
  }
  /// a15-live — real gallery picker (up to 3 total), each image
  /// uploaded immediately to /listings/images; the returned ids go
  /// on the listing as image_file_ids.
  Future<void> _pickLivePhoto() async {
    final remain = _maxPhotos - _livePhotos.length;
    if (remain <= 0) {
      showAppSnack(context, trArgs('الحد الأقصى {0} صور للإعلان', [_maxPhotos]));
      return;
    }
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1200);
    if (picked.isEmpty || !mounted) return;
    // اختار أكتر من الفاضي: بناخد الأول بالعدد الباقي ونقول الحد.
    if (picked.length > remain) {
      showAppSnack(context, trArgs('الحد الأقصى {0} صور للإعلان', [_maxPhotos]));
    }
    setState(() => _publishing = true);
    try {
      for (final f in picked.take(remain)) {
        final bytes = await f.readAsBytes();
        final id = await live.client
            .uploadMarketImageBase64(base64Encode(bytes));
        _livePhotos.add((id, bytes));
      }
      if (mounted) setState(() {});
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في رفع الصور');
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  // a15c — phone field: shown only for phone/both, auto-filled
  // from the profile phone (demo: 01012345678 — the same number the
  // profile screen shows; live: live.userPhone from /api/me).
  final _phoneCtl = TextEditingController();
  // a15-live: late (NOT late final) — live mode swaps both lists in
  // _loadLive; a late final would throw on the second assignment.
  late List<String> _categories;
  late List<String> _regions;
  String _category = 'سيارات';
  String _region = 'مدينة نصر';
  ContactMethod _method = ContactMethod.both;
  final List<String> _photos = [];
  String? _titleError;
  String? _priceError;
  String? _phoneError;
  bool _publishError = false;
  // a15-live — live mode: real categories/regions from the server
  // (names feed the same String dropdowns; ids resolved on publish),
  // real gallery photos uploaded to /listings/images, and a real
  // POST /listings on publish. The demo path below is untouched.
  List<api.Category> _liveCats = const [];
  List<Region> _liveRegions = const [];
  final List<(int, Uint8List)> _livePhotos = [];
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    // رقم وهمي ممنوع (قرار المالك 8 ديسمبر 2026): رقم الحساب لو مسجّل،
    // وفاضي لو مش مسجّل — الزائر أصلاً ما بيوصلش هنا (رسالة الدخول بتسبقه).
    _phoneCtl.text = live.active ? (live.userPhone ?? '') : '';
    // مسودة الإعلان: العنوان/السعر/الوصف بيرجعوا لو خرج من الشاشة ورجع.
    Draft.bind('listing_title', _titleCtl);
    Draft.bind('listing_price', _priceCtl);
    Draft.bind('listing_desc', _descCtl);
    // Categories actually used by the demo ads (chips minus «الكل»,
    // plus «أجهزة» which one demo ad already uses).
    _categories = [
      for (final a in marketAds)
        if (!_seen(a.cat)) a.cat,
    ];
    // Level-1 demo regions (governorate districts / cities).
    _regions = [
      for (final r in demoRegions)
        if (r.level == 1) r.name,
    ];
    if (live.active) _loadLive();
  }

  /// a15-live — pull the real souq categories + root regions and
  /// swap the dropdown contents to them.
  Future<void> _loadLive() async {
    try {
      final cats = (await live.client.categories())
          .where((c) => c.section == 'souq' && c.parentId != null)
          .toList();
      final roots = await RegionApi(live.client).regions();
      if (!mounted) return; // الشاشة اتقفلت والنداء لسه شغال
      // Region choice: the user's saved region first (the listing
      // belongs where they are), then the roots.
      final regions = <Region>[
        if (live.currentRegion != null) live.currentRegion!,
        for (final r in roots)
          if (r.id != live.currentRegion?.id) r,
      ];
      setState(() {
        _liveCats = cats;
        _liveRegions = regions;
        _categories = [for (final c in cats) c.name];
        _regions = [for (final r in regions) r.name];
        if (_categories.isNotEmpty) _category = _categories.first;
        if (_regions.isNotEmpty) {
          final saved = live.currentRegion?.name;
          _region = saved != null && _regions.contains(saved)
              ? saved
              : _regions.first;
        }
      });
      _loadCatFields();
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'مشكلة في تحميل التصنيفات والمناطق');
      }
    }
  }

  // Helper so the category list keeps first-seen order without
  // duplicates (a Set literal in the loop above would need a
  // separate mutable set; this keeps initState readable).
  final Set<String> _seenCats = {};
  bool _seen(String cat) {
    if (_seenCats.contains(cat)) return true;
    _seenCats.add(cat);
    return false;
  }

  @override
  void dispose() {
    _titleCtl.dispose();
    _priceCtl.dispose();
    _descCtl.dispose();
    _phoneCtl.dispose();
    super.dispose();
  }

  void _pickPhoto() {
    if (live.active) {
      _pickLivePhoto();
      return;
    }
    if (_photos.length >= _maxPhotos) {
      showAppSnack(context, trArgs('الحد الأقصى {0} صور للإعلان', [_maxPhotos]));
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        AppLangScope.of(sheetCtx);
        return Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('اختار صورة', style: titleLg),
            const SizedBox(height: 4),
            Text(trArgs('لحد {0} صور — الأولى هي الصورة الرئيسية', [_maxPhotos]),
                style: caption),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.line.withOpacity(0.25),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('رفع الصور من الموبايل مش متاح في النسخة دي',
                      style: t(13, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                      'تقدر تنشر الإعلان من غير صور دلوقتي، والصور هتتضاف أول ما الرفع يتفعّل.',
                      style: caption),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                      child: const Text('تمام'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      },
    );
  }

  void _publish() {
    if (live.active) {
      _publishLive();
      return;
    }
    final title = _titleCtl.text.trim();
    final price = int.tryParse(normalizeDigits(_priceCtl.text).trim());
    // a15c — the phone field only exists for phone/both. For
    // «شات فقط» the phone is never validated and never saved
    // (stays null) even if a value was typed before switching.
    final phone = _method == ContactMethod.chat
        ? null
        : _phoneCtl.text.trim();
    setState(() {
      _titleError = title.isEmpty ? 'اكتب عنوان الإعلان' : null;
      _priceError = price == null || price <= 0
          ? 'اكتب سعر صحيح بالجنيه'
          : null;
      _phoneError = phone == null
          ? null
          : (isValidEgyptianPhone(phone) ? null : 'اكتب رقم صحيح من 11 رقم');
      _publishError = false;
    });
    if (_titleError != null || _priceError != null || _phoneError != null) {
      return;
    }
    try {
      // a15c — the picked photos go on the ad as `photos` (the
      // first one is the main image via the `photo` getter).
      final (icon, from, to) =
          _catStyle[_category] ?? _catStyle['سيارات']!;
      marketAds.insert(
        0,
        MarketAd(
          title,
          _category,
          price!,
          _region,
          icon,
          from,
          to,
          photos: List.of(_photos),
          phone: phone,
          desc: _descCtl.text.trim().isEmpty
              ? null
              : _descCtl.text.trim(),
          badge: null,
          contactMethod: _method,
        ),
      );
    } catch (_) {
      // Demo store write never fails in practice — this is the
      // error + retry pattern for the (theoretical) failure.
      setState(() => _publishError = true);
      return;
    }
    if (!mounted) return;
    showAppSnack(context, 'تم نشر إعلانك — ظهر في السوق',
        icon: Icons.check_circle_outlined);
    Navigator.of(context).pop(true);
  }

  /// a15-live — real publish: POST /listings with the live
  /// category/region ids, contact_mode and uploaded image ids.
  /// The listing lands as pending until an admin approves it.
  Future<void> _publishLive() async {
    final title = _titleCtl.text.trim();
    final price = int.tryParse(normalizeDigits(_priceCtl.text).trim());
    setState(() {
      _titleError = title.length < 3
          ? 'اكتب عنوان الإعلان (3 أحرف على الأقل)'
          : null;
      _priceError = price == null || price <= 0
          ? 'اكتب سعر صحيح بالجنيه'
          : null;
    });
    if (_titleError != null || _priceError != null) return;
    final cat = _liveCats.where((c) => c.name == _category).firstOrNull;
    final region =
        _liveRegions.where((r) => r.name == _region).firstOrNull;
    if (cat == null || region == null) {
      showAppSnack(context, 'التصنيفات والمناطق لسه بتحمل — جرب تاني');
      return;
    }
    final mode = switch (_method) {
      ContactMethod.chat => 'chat',
      ContactMethod.phone => 'phone',
      ContactMethod.both => 'both',
    };
    setState(() => _publishing = true);
    try {
      await live.client.createListing(
        categoryId: cat.id,
        regionId: region.id,
        title: title,
        price: price!,
        description: _descCtl.text.trim(),
        contactMode: mode,
        imageFileIds: [for (final (id, _) in _livePhotos) id],
        extraFields: _collectFields(),
      );
    } on api.ApiError catch (e) {
      if (mounted) {
        setState(() => _publishing = false);
        showAppSnack(context, e.message);
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _publishing = false);
        showAppSnack(context, 'حصل خطأ في نشر الإعلان');
      }
      return;
    }
    if (!mounted) return;
    showAppSnack(context, 'اتنشر إعلانك — هيظهر في السوق بعد المراجعة',
        icon: Icons.check_circle_outlined);
    await Draft.clear(const ['listing_title', 'listing_price', 'listing_desc']);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: titleSm),
      );

  Widget _field(TextEditingController ctl, String hint,
      {int maxLines = 1,
      TextInputType? keyboardType,
      List<TextInputFormatter>? inputFormatters,
      TextInputAction? textInputAction,
      ValueChanged<String>? onChanged,
      String? error}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: ctl,
          maxLines: maxLines,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textInputAction: textInputAction,
          onChanged: onChanged,
          // دوس بره الحقل يقفل الكيبورد (كان بيفضل مفتوح وبيغطي الفورم).
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          decoration: InputDecoration(
            hintText: tr(hint),
            hintStyle: t(14, color: AppColors.muted),
            filled: true,
            fillColor: AppColors.card,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.line)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.line)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.orange)),
            errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.red)),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          Text(error,
              style: t(12,
                  weight: FontWeight.w700, color: AppColors.red)),
        ],
      ],
    );
  }

  Widget _dropdown(String value, List<String> items, ValueChanged<String?> onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          items: [
            for (final item in items)
              DropdownMenuItem(value: item, child: Text(item, style: t(14))),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _methodOption(ContactMethod method, String title, String sub) {
    final selected = _method == method;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _method = method),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.cream : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.orange : AppColors.line,
                width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_outlined
                    : Icons.radio_button_unchecked_outlined,
                color:
                    selected ? AppColors.orange : AppColors.muted,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: t(14,
                            weight: FontWeight.w800,
                            color: AppColors.ink)),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(sub, style: caption),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: Column(
        children: [
          const PageHeader(
            title: 'إضافة إعلان',
            subtitle: 'انشر إعلانك في السوق',
            action: null,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                _label(trArgs('صور الإعلان (لحد {0} صور)', [_maxPhotos])),
                Row(
                  children: [
                    // a15-live — live mode shows the uploaded gallery
                    // photos (bytes); demo keeps the asset picks.
                    if (live.active)
                      for (final (pid, bytes) in _livePhotos) ...[
                        Stack(
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: AppColors.line),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(11),
                                child: SquareImage.memory(bytes,
                                    ),
                              ),
                            ),
                            Positioned(
                              top: 2,
                              left: 2,
                              child: GestureDetector(
                                onTap: () => setState(() => _livePhotos
                                    .removeWhere((p) => p.$1 == pid)),
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: const BoxDecoration(
                                    color: AppColors.red,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close,
                                      color: Colors.white, size: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                      ]
                    else
                      for (final asset in _photos) ...[
                      Stack(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: AppColors.line),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(11),
                              child: SquareImage.asset(asset, ),
                            ),
                          ),
                          Positioned(
                            top: 2,
                            left: 2,
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _photos.remove(asset)),
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: const BoxDecoration(
                                  color: AppColors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close,
                                    color: Colors.white, size: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                    ],
                    if ((live.active
                            ? _livePhotos.length
                            : _photos.length) <
                        _maxPhotos)
                      GestureDetector(
                        onTap: _pickPhoto,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: AppColors.line,
                                style: BorderStyle.solid),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_photo_alternate_outlined,
                                  color: AppColors.orange, size: 24),
                              SizedBox(height: 2),
                              Text('أضف صورة',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.orange)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('الأولى هي الصورة الرئيسية للإعلان', style: caption),
                const SizedBox(height: 16),
                _label('عنوان الإعلان *'),
                _field(_titleCtl, 'مثال: عربية للبيع بحالة ممتازة',
                    // الخطأ الأحمر يختفي أول ما يبدأ يصلّح، مش يفضل لحد النشر.
                    onChanged: (_) {
                      if (_titleError != null) {
                        setState(() => _titleError = null);
                      }
                    },
                    error: _titleError),
                const SizedBox(height: 16),
                _label('السعر (جنيه) *'),
                // أرقام عربية-هندية (١٥٠٠٠) كانت بتتدخل زي ما هي وبعدين
                // int.tryParse بيفشل → «اكتب سعر صحيح». الفورماتر بيحوّلها
                // ASCII وبيرمي أي حاجة مش رقم أول ما تتكتب.
                _field(_priceCtl, 'مثال: 15000',
                    keyboardType: TextInputType.number,
                    inputFormatters: const [DigitsOnlyFormatter()],
                    textInputAction: TextInputAction.next,
                    onChanged: (_) {
                      if (_priceError != null) {
                        setState(() => _priceError = null);
                      }
                    },
                    error: _priceError),
                const SizedBox(height: 16),
                _label('القسم'),
                _dropdown(_category, _categories,
                    (v) { setState(() => _category = v ?? _category); _loadCatFields(); }),
                const SizedBox(height: 16),
                _label('المنطقة'),
                _dropdown(_region, _regions,
                    (v) => setState(() => _region = v ?? _region)),
                const SizedBox(height: 16),
                ..._catFieldWidgets(),
                _label('وصف الإعلان (اختياري)'),
                _field(_descCtl, 'اكتب تفاصيل عن المنتج...', maxLines: 3),
                const SizedBox(height: 20),
                // a15b — contact method at creation time: the choice
                // is stored on the MarketAd (ContactMethod) and the
                // listing detail already reads it (chat → number
                // hidden, phone/both → number shown as text).
                _label('طريقة التواصل'),
                _methodOption(ContactMethod.chat,
                    'شات فقط (الرقم مخفي)', 'المشتري يكلمك من شات التطبيق'),
                const SizedBox(height: 8),
                _methodOption(ContactMethod.phone, 'تليفون',
                    'رقمك يظهر للمشتري كنص'),
                const SizedBox(height: 8),
                _methodOption(ContactMethod.both, 'الاتنين',
                    'شات + رقمك يظهر للمشتري'),
                const SizedBox(height: 8),
                Text('شات فقط = رقمك مش هيظهر للمشتري',
                    style: t(12,
                        weight: FontWeight.w700,
                        color: AppColors.orange)),
                // a15c — phone field only for phone/both; hidden
                // entirely for «شات فقط» (and its value is not saved
                // — see _publish). Auto-filled from the profile
                // phone; must be exactly 11 digits.
                // a15-live — in live mode the number is read-only:
                // the server reveals the PROFILE phone to buyers
                // (GET /listings/<id>/contact returns users.phone);
                // there is no per-listing phone field server-side.
                if (_method != ContactMethod.chat) ...[
                  const SizedBox(height: 16),
                  _label(live.active
                      ? 'رقم التليفون (من حسابك — هيظهر للمشتري)'
                      : 'رقم التليفون *'),
                  if (live.active)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 14),
                      decoration: BoxDecoration(
                        color: AppColors.bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(_phoneCtl.text,
                          style: t(14, weight: FontWeight.w700)),
                    )
                  else
                    _field(_phoneCtl, '01xxxxxxxxx',
                        keyboardType: TextInputType.phone,
                        inputFormatters: const [DigitsOnlyFormatter()],
                        onChanged: (_) {
                          if (_phoneError != null) {
                            setState(() => _phoneError = null);
                          }
                        },
                        error: _phoneError),
                ],
                if (_publishError) ...[
                  const SizedBox(height: 16),
                  AppCard(
                    child: Column(
                      children: [
                        const Icon(Icons.error_outline,
                            color: AppColors.red, size: 40),
                        const SizedBox(height: 12),
                        Text('حصل خطأ في نشر الإعلان', style: titleSm),
                        const SizedBox(height: 4),
                        Text('حاول تاني', style: caption),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 48,
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _publishing ? null : _publish,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.orange,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            child: Text('إعادة المحاولة',
                                style: t(14,
                                    weight: FontWeight.w800,
                                    color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                OrangeButton(
                  label: 'نشر الإعلان',
                  icon: Icons.publish_outlined,
                  onTap: _publish,
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                      live.active
                          ? 'الإعلان بيعدي مراجعة قبل ما يظهر في السوق'
                          : 'الإعلان بيظهر في السوق فورًا',
                      style: caption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
