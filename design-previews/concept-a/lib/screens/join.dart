import 'dart:convert';

import '../ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;

import '../data.dart';
import '../app_cause_log.dart';
import '../live.dart';
import '../theme.dart';

/// Join requests — mirrors the main app's حسابي role applications:
/// courier (ID front/back + optional selfie), pharmacy, and shop.
/// Everything here is live-only: no demo substitutes, server messages
/// are shown verbatim, and statuses come from /api/my/applications
/// and /api/owner/shops.
class JoinApplicationsPage extends StatefulWidget {
  const JoinApplicationsPage({super.key});

  @override
  State<JoinApplicationsPage> createState() => _JoinApplicationsPageState();
}

class _JoinApplicationsPageState extends State<JoinApplicationsPage> {
  bool _loading = true;
  String? _error;
  Map? _apps; // {courier: {...}|null, pharmacy: {...}|null}
  Map? _shop; // latest shop row, if any

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apps = await live.client.myApplications();
      Map? shop;
      try {
        final shops = await live.client.ownerShops();
        if (shops.isNotEmpty) {
          final list = shops.cast<Map>().toList()
            ..sort((a, b) =>
                (b['created_at'] ?? 0).compareTo(a['created_at'] ?? 0));
          shop = list.first;
        }
      } catch (_) {
        // Shop list failing must not hide courier/pharmacy status.
      }
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _shop = shop;
        _loading = false;
      });
    } on api.ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر تحميل حالة الطلبات';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.navy,
        foregroundColor: AppColors.card,
        title: Text('طلبات الانضمام',
            style: t(17, weight: FontWeight.w800, color: Colors.white)),
      ),
      body: !live.active
          ? _CenteredNote(
              icon: Icons.lock_outline,
              title: 'سجّل دخولك الأول',
              body: 'طلبات الانضمام تحتاج حسابًا حقيقيًا على السيرفر.')
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? _CenteredNote(
                      icon: Icons.error_outline,
                      title: _error!,
                      body: '',
                      actionLabel: 'إعادة المحاولة',
                      onAction: _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text(
                              'قدّم طلب انضمام والإدارة بتراجعه — هتلاقي حالته هنا أول ما تتغيّر.',
                              style: t(13,
                                  weight: FontWeight.w600,
                                  color: AppColors.muted)),
                          const SizedBox(height: 14),
                          _roleCard(
                            icon: Icons.delivery_dining_outlined,
                            title: 'مندوب توصيل',
                            status: _apps?['courier']?['status'] as String?,
                            reason: _apps?['courier']?['reason'] as String?,
                            note: (_apps?['courier']?['needs_documents'] ==
                                    true)
                                ? 'ارفع صورة البطاقة (وجه وظهر) لتكتمل المراجعة'
                                : null,
                            onApply: () => _open(const CourierApplyPage()),
                          ),
                          const SizedBox(height: 12),
                          _roleCard(
                            icon: Icons.local_pharmacy_outlined,
                            title: 'صيدلية',
                            status: _apps?['pharmacy']?['status'] as String?,
                            reason: null,
                            subtitle:
                                entityName(_apps?['pharmacy']).isEmpty ? null : entityName(_apps?['pharmacy']),
                            onApply: () => _open(const ProviderApplyPage()),
                          ),
                          const SizedBox(height: 12),
                          _roleCard(
                            icon: Icons.storefront_outlined,
                            title: 'محل',
                            status: _shop?['status'] as String?,
                            reason: _shop?['review_reason'] as String?,
                            subtitle: entityName(_shop).isEmpty ? null : entityName(_shop),
                            onApply: () => _open(const ShopApplyPage()),
                          ),
                        ],
                      ),
                    ),
    );
  }

  Future<void> _open(Widget page) async {
    final done = await Navigator.of(context)
        .push(MaterialPageRoute(builder: (ctx) => page));
    if (done == true) _load();
  }

  Widget _roleCard({
    required IconData icon,
    required String title,
    required String? status,
    String? reason,
    String? note,
    String? subtitle,
    required VoidCallback onApply,
  }) {
    final (label, color) = switch (status) {
      'pending' => ('قيد المراجعة', AppColors.orange),
      'approved' => ('معتمد', AppColors.green),
      'rejected' => ('مرفوض', AppColors.red),
      'suspended' => ('موقوف', AppColors.red),
      _ => ('لم تقدّم بعد', AppColors.muted),
    };
    // Main app rules: re-apply only after rejection; a pending courier
    // request missing documents can be completed.
    final canApply = status == null ||
        status == 'rejected' ||
        (title == 'مندوب توصيل' && note != null) ||
        title == 'محل'; // shop owners may run more than one shop
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.heading, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t(16, weight: FontWeight.w800)),
                    if (subtitle != null)
                      Text(subtitle,
                          style: t(12,
                              weight: FontWeight.w600,
                              color: AppColors.muted)),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(label,
                    style: t(12, weight: FontWeight.w800, color: color)),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(note,
                style: t(13,
                    weight: FontWeight.w700, color: AppColors.orange)),
          ],
          if (reason != null && reason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(trArgs('سبب الرفض: {0}', [reason]),
                style:
                    t(13, weight: FontWeight.w600, color: AppColors.red)),
          ],
          if (canApply) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: onApply,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.orange,
                  foregroundColor: AppColors.card,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                    status == 'rejected'
                        ? 'أعد التقديم'
                        : note != null
                            ? 'أكمل المستندات'
                            : status == null
                                ? 'قدّم طلب انضمام'
                                : 'قدّم طلب محل جديد',
                    style: t(14, weight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CenteredNote extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _CenteredNote(
      {required this.icon,
      required this.title,
      required this.body,
      this.actionLabel,
      this.onAction});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: t(15, weight: FontWeight.w700)),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(body,
                  textAlign: TextAlign.center,
                  style:
                      t(13, weight: FontWeight.w600, color: AppColors.muted)),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                  onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Cascading active-region picker (governorate → center → district),
/// same drill-down as the region screen, returning the deepest Region.
class RegionPickerField extends StatefulWidget {
  final Region? value;
  final ValueChanged<Region> onPicked;
  const RegionPickerField({super.key, this.value, required this.onPicked});

  @override
  State<RegionPickerField> createState() => _RegionPickerFieldState();
}

class _RegionPickerFieldState extends State<RegionPickerField> {
  Future<void> _openSheet() async {
    // أثر في اللوج: نعرف بالدليل إن الشيت اتفتح (شكوى 7 ديسمبر: 9 ضغطات
    // على الصفوف من غير أي نداء ولا تغيير في الشاشة).
    await AppCauseLog.record(
      code: 'REGION_SHEET_OPEN',
      messageAr: tr('فتح منتقي المنطقة'),
      method: 'GET',
      endpoint: '/regions',
    );
    if (!mounted) return;
    final picked = await showModalBottomSheet<Region>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => const _RegionSheet(),
    );
    if (picked != null) widget.onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    return InkWell(
      onTap: _openSheet,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            const Icon(Icons.location_on_outlined,
                color: AppColors.orange, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                v == null ? 'اختار منطقتك' : v.path,
                style: t(14,
                    weight: FontWeight.w700,
                    color: v == null ? AppColors.muted : AppColors.ink),
              ),
            ),
            Icon(Icons.keyboard_arrow_down,
                color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _RegionSheet extends StatefulWidget {
  const _RegionSheet();

  @override
  State<_RegionSheet> createState() => _RegionSheetState();
}

class _RegionSheetState extends State<_RegionSheet> {
  List<Region> _trail = [];
  List<Region>? _items;
  bool _loading = true;
  String? _error;
  /// id المنطقة اللي بنسأل السيرفر عن أبنائها دلوقتي (سبينر على الصف).
  int? _probingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// بيعرض مستوى واحد: بيحط المسار الحقيقي على كل صف من الـtrail.
  void _show(List<Region> fetched) {
    // عدد الصفوف اللي وصلت فعلاً من السيرفر لهذا المستوى (0 = شيت فاضي).
    AppCauseLog.record(
      code: 'REGION_LEVEL_ROWS',
      messageAr: tr('صفوف المناطق اللي وصلت'),
      method: 'GET',
      endpoint: '/regions?parent_id=${_trail.isEmpty ? '' : _trail.last.id}',
      requestId: 'rows=${fetched.length}',
    );
    final prefix = _trail.map((t) => t.name).join(' — ');
    setState(() {
      _items = [
        for (final r in fetched)
          r.copyWith(
              pathOverride: prefix.isEmpty ? r.name : '$prefix — ${r.name}')
      ];
      _loading = false;
    });
  }

  /// ضغطة على منطقة. الحقيقة من السيرفر مش من `level`: لو الرد مفيهوش
  /// `has_children` (زي /api/regions في الإنتاج) بنسأل السيرفر عن أبنائها
  /// قبل ما نقرر. رجّع `[]` = دي آخر مستوى، والاختيار يتم فورًا — مفيش
  /// شاشة فاضية ولا تاب تأكيد زيادة.
  Future<void> _tap(Region r) async {
    // أثر في اللوج قبل أي نداء: لو الضغطة مش بتوصل، السطر ده مش هيظهر.
    await AppCauseLog.record(
      code: 'REGION_TAP',
      messageAr: tr('ضغط على منطقة'),
      method: 'GET',
      endpoint: '/regions?parent_id=${r.id}',
      regionId: r.id,
    );
    if (!mounted) return;
    if (r.serverHasChildren == true) {
      setState(() => _trail = [..._trail, r]);
      _load();
      return;
    }
    if (r.serverHasChildren == false) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() => _probingId = r.id);
    try {
      final kids = await live.loadRegions(parentId: r.id);
      if (!mounted) return;
      setState(() => _probingId = null);
      if (kids.isEmpty) {
        Navigator.of(context).pop(r);
      } else {
        setState(() => _trail = [..._trail, r]);
        _show(kids);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _probingId = null;
        _error = 'تعذّر تحميل المناطق';
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await live.loadRegions(
          parentId: _trail.isEmpty ? null : _trail.last.id);
      if (!mounted) return;
      _show(fetched);
      if (fetched.isEmpty &&
          _trail.isNotEmpty &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop(_trail.last);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر تحميل المناطق';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.65,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                if (_trail.isNotEmpty)
                  IconButton(
                    icon: BackChevron(
                        size: 18, color: AppColors.heading),
                    onPressed: () {
                      setState(() =>
                          _trail = _trail.sublist(0, _trail.length - 1));
                      _load();
                    },
                  ),
                Expanded(
                  child: Text(
                    _trail.isEmpty
                        ? 'اختار منطقتك'
                        : _trail.map((r) => r.name).join(' — '),
                    style: t(15, weight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _CenteredNote(
                        icon: Icons.error_outline,
                        title: _error!,
                        body: '',
                        actionLabel: 'إعادة المحاولة',
                        onAction: _load)
                    : _items!.isEmpty && _trail.isEmpty
                        // جذور فاضية من السيرفر: قبل كده كان بيطلع شيت أبيض فاضي بلا أي رسالة،
                        // واللي بيشوفه بيفتكره «منتقي ميت». الرسالة + إعادة المحاولة بتوضّح السبب.
                        ? _CenteredNote(
                            icon: Icons.location_off_outlined,
                            title: tr('مفيش مناطق مفعّلة دلوقتي'),
                            body: tr(
                                'الإدارة لسه مافتحتش أي منطقة للتسجيل. جرّب تاني بعد شوية أو كلّم الدعم.'),
                            actionLabel: tr('إعادة المحاولة'),
                            onAction: _load)
                        : _items!.isEmpty && _trail.isNotEmpty
                        ? ListView(
                            children: [
                              ListTile(
                                leading: const Icon(
                                    Icons.location_on_outlined,
                                    color: AppColors.orange),
                                title: Text(trArgs('اختر «{0}»', [_trail.last.name]),
                                    style: t(14, weight: FontWeight.w700)),
                                subtitle: Text('مفيش مناطق أدق تحتها',
                                    style: t(12, color: AppColors.muted)),
                                onTap: () => Navigator.of(context)
                                    .pop(_trail.last),
                              ),
                            ],
                          )
                        : ListView.builder(
                        itemCount: _items!.length,
                        itemBuilder: (ctx, i) {
                          AppLangScope.of(ctx);
                          final r = _items![i];
                          return ListTile(
                            title: Text(r.name,
                                style: t(14, weight: FontWeight.w700)),
                            trailing: _probingId == r.id
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : r.hasChildren
                                    ? ForwardChevron(
                                        color: AppColors.muted)
                                    : const Icon(Icons.check_circle_outline,
                                        color: AppColors.green),
                            onTap: () => _tap(r),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

/// Shared form scaffolding for the three apply pages.
mixin _ApplyFormState<T extends StatefulWidget> on State<T> {
  bool busy = false;

  Widget formShell(BuildContext context, String title, List<Widget> children,
      String cta, Future<void> Function() submit) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.navy,
        foregroundColor: AppColors.card,
        title: Text(title,
            style: t(17, weight: FontWeight.w800, color: Colors.white)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ...children,
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        await submit();
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.orange,
                foregroundColor: AppColors.card,
                disabledBackgroundColor: AppColors.orange.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : Text(cta, style: t(15, weight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }

  Widget field(String label, TextEditingController c,
      {IconData? icon,
      TextInputType? keyboard,
      int maxLength = 200,
      String? hint,
      TextDirection? dir}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        textDirection: dir,
        maxLength: maxLength,
        style: t(15, weight: FontWeight.w700),
        decoration: InputDecoration(
          labelText: tr(label),
          hintText: hint == null ? null : tr(hint),
          counterText: '',
          prefixIcon:
              icon != null ? Icon(icon, color: AppColors.heading) : null,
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
              borderSide:
                  BorderSide(color: AppColors.heading, width: 1.5)),
        ),
      ),
    );
  }

  void okAndPop(String message) {
    showAppSnack(context, message, icon: Icons.check_circle_outline);
    Navigator.of(context).pop(true);
  }

  void fail(Object e) {
    final msg = apiErrorText(e, fallback: 'حصل خطأ، حاول تاني');
    showAppSnack(context, msg, icon: Icons.error_outline);
  }
}

/// Courier: region + ID front/back (required) + selfie (optional).
class CourierApplyPage extends StatefulWidget {
  const CourierApplyPage({super.key});

  @override
  State<CourierApplyPage> createState() => _CourierApplyPageState();
}

class _CourierApplyPageState extends State<CourierApplyPage>
    with _ApplyFormState {
  Region? _region;
  final _picker = ImagePicker();
  XFile? _front, _back, _selfie;
  List? _vtypes;
  String _vehicleType = 'motorcycle';
  String? _vtypesError;

  @override
  void initState() {
    super.initState();
    _loadVtypes();
  }

  Future<void> _loadVtypes() async {
    try {
      final types = await live.client.vehicleTypes();
      if (!mounted) return;
      setState(() => _vtypes = types);
    } catch (_) {
      if (!mounted) return;
      setState(() => _vtypesError = 'تعذّر تحميل أنواع المركبات');
    }
  }

  Future<void> _pick(String kind) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_outlined,
                  color: AppColors.heading),
              title: Text('من المعرض', style: t(14, weight: FontWeight.w700)),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_outlined,
                  color: AppColors.heading),
              title:
                  Text('بالكاميرا', style: t(14, weight: FontWeight.w700)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    try {
      // maxWidth+quality keep the image well under the server's 4 MB cap,
      // like imgShrink in the main web app.
      final f = await _picker.pickImage(
          source: src, maxWidth: 1600, imageQuality: 85);
      if (f == null || !mounted) return;
      setState(() {
        switch (kind) {
          case 'front':
            _front = f;
          case 'back':
            _back = f;
          case 'selfie':
            _selfie = f;
        }
      });
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'تعذّر فتح الصور', icon: Icons.error_outline);
      }
    }
  }

  Future<int> _upload(XFile f) async {
    final bytes = await f.readAsBytes();
    return live.client.uploadFileBase64(base64Encode(bytes));
  }

  Future<void> _submit() async {
    if (_region == null) {
      showAppSnack(context, 'اختار منطقتك الأول', icon: Icons.info_outline);
      return;
    }
    if (_front == null || _back == null) {
      showAppSnack(context, 'صورة البطاقة (الوجه والظهر) مطلوبة',
          icon: Icons.info_outline);
      return;
    }
    try {
      final frontId = await _upload(_front!);
      final backId = await _upload(_back!);
      final selfieId = _selfie == null ? null : await _upload(_selfie!);
      await live.client.courierApply(
          regionId: _region!.id,
          idFrontFileId: frontId,
          idBackFileId: backId,
          selfieFileId: selfieId,
          vehicleType: _vehicleType);
      if (!mounted) return;
      okAndPop('تم إرسال طلبك للإدارة.');
    } catch (e) {
      fail(e);
    }
  }

  Widget _docTile(String label, XFile? file, String kind, bool required) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _pick(kind),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: file != null ? AppColors.green : AppColors.line,
                width: file != null ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Icon(
                  file != null
                      ? Icons.check_circle
                      : Icons.add_photo_alternate_outlined,
                  color: file != null ? AppColors.green : AppColors.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  file != null ? trArgs('{0} — تم اختيار الصورة', [label]) : label,
                  style: t(14,
                      weight: FontWeight.w700,
                      color: file != null ? AppColors.green : AppColors.ink),
                ),
              ),
              if (required && file == null)
                Text('مطلوبة',
                    style: t(11,
                        weight: FontWeight.w700, color: AppColors.red)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return formShell(
        context,
        'طلب انضمام مندوب',
        [
          Text(
              'ارفع صورة البطاقة (وجه وظهر) لتُراجع الإدارة طلبك.',
              style:
                  t(13, weight: FontWeight.w600, color: AppColors.muted)),
          const SizedBox(height: 14),
          RegionPickerField(
              value: _region,
              onPicked: (r) => setState(() => _region = r)),
          const SizedBox(height: 14),
          if (_vtypesError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: OutlinedButton(
                  onPressed: _loadVtypes, child: Text(_vtypesError!)),
            )
          else if (_vtypes != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: DropdownButtonFormField<String>(
                initialValue: _vehicleType,
                items: [
                  for (final vt in (_vtypes ?? const []))
                    DropdownMenuItem<String>(
                      value: vt['key'] as String,
                      child: Text(entityName(vt),
                          style: t(14, weight: FontWeight.w700)),
                    ),
                ],
                onChanged: (v) =>
                    setState(() => _vehicleType = v ?? 'motorcycle'),
                decoration: InputDecoration(
                  labelText: tr('نوع المركبة'),
                  prefixIcon: Icon(Icons.two_wheeler_outlined,
                      color: AppColors.heading),
                  filled: true,
                  fillColor: AppColors.card,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.line)),
                ),
              ),
            ),
          _docTile('صورة البطاقة — الوجه', _front, 'front', true),
          _docTile('صورة البطاقة — الظهر', _back, 'back', true),
          _docTile('صورة شخصية (اختياري)', _selfie, 'selfie', false),
        ],
        'قدّم طلب انضمام',
        _submit);
  }
}

/// Pharmacy: display name + region (+ optional address).
class ProviderApplyPage extends StatefulWidget {
  const ProviderApplyPage({super.key});

  @override
  State<ProviderApplyPage> createState() => _ProviderApplyPageState();
}

class _ProviderApplyPageState extends State<ProviderApplyPage>
    with _ApplyFormState {
  final _name = TextEditingController();
  final _nameEn = TextEditingController();
  final _address = TextEditingController();
  final _addressEn = TextEditingController();
  Region? _region;

  @override
  void dispose() {
    _name.dispose();
    _nameEn.dispose();
    _address.dispose();
    _addressEn.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().length < 3) {
      showAppSnack(context, 'اكتب اسم الصيدلية', icon: Icons.info_outline);
      return;
    }
    if (_region == null) {
      showAppSnack(context, 'اختار منطقة مفعّلة', icon: Icons.info_outline);
      return;
    }
    try {
      await live.client.providerApply(
          nameAr: _name.text.trim(),
          regionId: _region!.id,
          address: _address.text.trim(),
          nameEn: _nameEn.text.trim(),
          addressEn: _addressEn.text.trim());
      if (!mounted) return;
      okAndPop('تم إرسال طلبك للإدارة.');
    } catch (e) {
      fail(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return formShell(
        context,
        'طلب انضمام صيدلية',
        [
          field('اسم الصيدلية', _name,
              icon: Icons.local_pharmacy_outlined, maxLength: 80),
          field('الاسم بالإنجليزي (اختياري)', _nameEn,
              icon: Icons.translate,
              maxLength: 80,
              dir: TextDirection.ltr),
          RegionPickerField(
              value: _region,
              onPicked: (r) => setState(() => _region = r)),
          const SizedBox(height: 14),
          field('العنوان (اختياري)', _address,
              icon: Icons.location_on_outlined),
          field('العنوان بالإنجليزي (اختياري)', _addressEn,
              icon: Icons.translate,
              maxLength: 200,
              dir: TextDirection.ltr),
        ],
        'قدّم طلب انضمام',
        _submit);
  }
}

/// Shop: type + name + address + region; phone optional.
class ShopApplyPage extends StatefulWidget {
  const ShopApplyPage({super.key});

  @override
  State<ShopApplyPage> createState() => _ShopApplyPageState();
}

class _ShopApplyPageState extends State<ShopApplyPage> with _ApplyFormState {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  Region? _region;
  List? _types;
  int? _typeId;
  String? _typesError;

  @override
  void initState() {
    super.initState();
    _loadTypes();
  }

  Future<void> _loadTypes() async {
    try {
      final types = await live.client.shopTypes();
      if (!mounted) return;
      setState(() => _types = types);
    } catch (_) {
      if (!mounted) return;
      setState(() => _typesError = 'تعذّر تحميل أنواع المحلات');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_typeId == null) {
      showAppSnack(context, 'اختر نوع المحل', icon: Icons.info_outline);
      return;
    }
    if (_name.text.trim().length < 3) {
      showAppSnack(context, 'اكتب اسم المحل', icon: Icons.info_outline);
      return;
    }
    if (_address.text.trim().length < 3) {
      showAppSnack(context, 'اكتب العنوان', icon: Icons.info_outline);
      return;
    }
    if (_region == null) {
      showAppSnack(context, 'اختر منطقة مفعّلة', icon: Icons.info_outline);
      return;
    }
    try {
      await live.client.shopApply(
          typeId: _typeId!,
          regionId: _region!.id,
          nameAr: _name.text.trim(),
          address: _address.text.trim(),
          phone: _phone.text.trim(),
          lat: _region!.lat,
          lng: _region!.lng);
      if (!mounted) return;
      okAndPop('تم إرسال طلبك للإدارة.');
    } catch (e) {
      fail(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return formShell(
        context,
        'طلب انضمام محل',
        [
          if (_typesError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: OutlinedButton(
                  onPressed: _loadTypes, child: Text(_typesError!)),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: DropdownButtonFormField<int>(
                initialValue: _typeId,
                items: [
                  for (final ty in (_types ?? const []))
                    DropdownMenuItem<int>(
                      value: ty['id'] as int,
                      child: Text(entityName(ty),
                          style: t(14, weight: FontWeight.w700)),
                    ),
                ],
                onChanged: (v) => setState(() => _typeId = v),
                decoration: InputDecoration(
                  labelText: tr('نوع المحل'),
                  prefixIcon: Icon(Icons.category_outlined,
                      color: AppColors.heading),
                  filled: true,
                  fillColor: AppColors.card,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.line)),
                ),
              ),
            ),
          field('اسم المحل', _name,
              icon: Icons.storefront_outlined, maxLength: 80),
          field('العنوان', _address, icon: Icons.location_on_outlined),
          field('تليفون المحل (اختياري)', _phone,
              icon: Icons.phone_outlined,
              keyboard: TextInputType.phone,
              maxLength: 20),
          RegionPickerField(
              value: _region,
              onPicked: (r) => setState(() => _region = r)),
        ],
        'قدّم طلب انضمام',
        _submit);
  }
}
