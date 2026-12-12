import '../ui.dart';
import 'directory_detail_live.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'med_sections.dart';
import 'region.dart';
import '../region_badge.dart';

/// دليل الدكاترة / المعامل / الخدمات (وضع متصل): قوائم عامة من السيرفر،
/// ورقم التواصل بعد تسجيل الدخول فقط (السيرفر بيحدّ عدد الطلبات).
enum DirectoryKind { doctors, labs }

class DirectoryLivePage extends StatefulWidget {
  final DirectoryKind kind;
  const DirectoryLivePage({super.key, required this.kind});
  @override
  State<DirectoryLivePage> createState() => _DirectoryLivePageState();
}

class _DirectoryLivePageState extends State<DirectoryLivePage> {
  final _q = TextEditingController();
  List _items = [];
  bool _loading = true;
  String? _error;
  /// مفيش منطقة للعميل: بنعرض حالة اختيار منطقة بدل قايمة كل الدولة.
  bool _needRegion = false;
  /// فيه صفحة زيادة؟ من هيدر X-Has-More في رد /api/doctors (زرار «شوف المزيد»).
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _moreError;

  String get _path => const {
        DirectoryKind.doctors: 'doctors',
        DirectoryKind.labs: 'labs',
      }[widget.kind]!;
  String get _title => tr(const {
        DirectoryKind.doctors: 'الدكاترة',
        DirectoryKind.labs: 'المعامل',
      }[widget.kind]!);

  /// أول تحميل خلص؟ قبل كده الشاشة بتعرض تحميل مش «مفيش نتايج».
  bool _loaded = false;
  int? _loadedRegion;

  @override
  void initState() {
    super.initState();
    // من غير force: ensureGpsRegion بتحل الـGPS في الخلفية (وبتكتب المنطقة على
    // الحساب بس لو مفيش منطقة محفوظة)، وبتأخّر الرسم
    live.addListener(_onLiveChanged);
    _load();
  }

  /// المنطقة اتغيّرت بعد ما الصفحة فتحت (حل GPS أو اختيار من شاشة تانية): نعيد التحميل
  /// بدل ما نفضل على «مفيش نتايج» لحد ما المستخدم يخرج ويرجع.
  void _onLiveChanged() {
    if (!mounted || _loading) return;
    final rid = live.listRegionId;
    if (rid != null && rid != _loadedRegion) _load();
  }

  @override
  void dispose() {
    live.removeListener(_onLiveChanged);
    super.dispose();
  }

  /// مفيش forceRegion: [Live.ensureGpsRegion] بتحل الـGPS في الخلفية (وبتكتب المنطقة
  /// على الحساب بس لو مفيش منطقة محفوظة) وبتأخّر الرسم لحد 8 ثواني، فبنعتمد على
  /// الحل العادي في الخلفية.
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await live.ensureGpsRegion();
      if (!mounted) return; // الشاشة اتقفلت والنداء لسه شغال
      final rid = live.listRegionId;
      if (live.browsing && rid == null) {
        setState(() {
          _loading = false;
          _error = null;
          _items = const [];
          _needRegion = true;
        });
        return;
      }
      setState(() => _needRegion = false);
      final q = _q.text.trim();
      _lastQ = q; // «شوف المزيد» بيكمّل نفس الاستعلام اللي الصفحة دي جابتها
      final r = switch (widget.kind) {
        DirectoryKind.doctors => await live.client.doctors(q: q, regionId: rid),
        DirectoryKind.labs => await live.client.labs(q: q, regionId: rid),
      };
      if (!mounted) return;
      setState(() {
        _items = r;
        _hasMore = live.client.lastDirectoryHasMore;
        _moreError = null;
        _loadingMore = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');
      });
    } finally {
      _loaded = true;
      _loadedRegion = live.listRegionId;
    }
  }

  /// آخر استعلام اتبعت فعلًا للسيرفر — «شوف المزيد» بيكمّل عليه هو، مش على
  /// نص الخانة الحالي (اللي ممكن يكون اتغيّر من غير بحث).
  String _lastQ = '';

  /// مفتاح الشريحة المختارة ثابت ('all' / 'home' / 'sp:<id>') مش نص معروض:
  /// لو خزّنّا الاسم المترجَم، تغيير اللغة بيسيب الاختيار على قيمة مش موجودة
  /// في الشرائح فمافيش شريحة مختارة والقايمة تفضل مفلترة (بند نور).
  /// نفس نمط restaurants.dart: مفتاح + نص.
  String _chip = 'all';
  /// فلتر التخصص بالـid مش بالنص: النص بيتغير مع اللغة، فلو خزّناه كان
  /// الفلتر بيفضل على قيمة بلغة قديمة والقايمة تبقى فاضية بعد تغيير اللغة.
  int? _chipSpecialtyId;
  String get _subtitle => tr(const {
        DirectoryKind.doctors: 'أطباء معتمدون في منطقتك',
        DirectoryKind.labs: 'تحاليل وزيارات منزلية في منطقتك',
      }[widget.kind]!);

  /// الصفحة اللي بعدها (زرار «شوف المزيد»): بنضيف تحت القايمة الحالية من غير
  /// ما نعيد تحميل اللي فوق، ولو فشلت بنعرض سطر خطأ + «جرّب تاني» مكان الزرار.
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final next = await live.client.directoryPage(_path,
          q: _lastQ, regionId: live.listRegionId, offset: _items.length);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...next];
        _hasMore = live.client.lastDirectoryHasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreError = apiErrorText(e, fallback: 'تعذّر تحميل المزيد');
      });
    }
  }

  /// آخر القايمة: زرار «شوف المزيد» بس لما يكون فيه صفحة زيادة فعلاً،
  /// ومؤشر صغير تحت وقت التحميل (مش شاشة فاضية ولا إعادة تحميل للقايمة).
  Widget _moreRow() {
    if (_shown.isEmpty) return const SizedBox.shrink();
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Center(
          child: SizedBox(
            key: const Key('directory_more_loading'),
            height: 22,
            width: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.orange),
          ),
        ),
      );
    }
    if (_moreError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Column(children: [
          Text(_moreError!, style: t(13, color: AppColors.muted)),
          const SizedBox(height: 8),
          TonalButton(
              key: const Key('directory_more_retry'),
              label: 'جرّب تاني',
              onTap: _loadMore),
        ]),
      );
    }
    if (!_hasMore) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: TonalButton(
          key: const Key('directory_more'),
          label: 'شوف المزيد',
          onTap: _loadMore),
    );
  }

  /// Filter chips come from the server data only: doctor specialties,
  /// or (labs) the home-visit flag. Services get no chips.
  List<({String key, String label})> get _chips {
    if (widget.kind == DirectoryKind.doctors) {
      final byId = <int, String>{};
      for (final m in _items.whereType<Map>()) {
        final id = (m['specialty_id'] as num?)?.toInt();
        final label = pickName(m, 'specialty');
        if (id != null && label.isNotEmpty) byId.putIfAbsent(id, () => label);
      }
      return byId.length > 1
          ? [
              (key: 'all', label: 'الكل'),
              for (final e in byId.entries) (key: 'sp:${e.key}', label: e.value),
            ]
          : [];
    }
    if (widget.kind == DirectoryKind.labs &&
        _items.whereType<Map>().any((m) => _home(m))) {
      return [(key: 'all', label: 'الكل'), (key: 'home', label: 'زيارة منزلية')];
    }
    return [];
  }

  bool _home(Map m) => m['home_visit'] == 1 || m['home_visit'] == true;

  List<Map> get _shown => [
        for (final m in _items.whereType<Map>())
          if (_chip == 'all' ||
              (_chip == 'home'
                  ? _home(m)
                  : _chipSpecialtyId != null &&
                      (m['specialty_id'] as num?)?.toInt() == _chipSpecialtyId))
            m
      ];

  Widget _chipRow() {
    final cs = _chips;
    if (cs.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final c in cs)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                // المفتاح ثابت مع اللغة، فربط الاختيار ما بيتغيّرش بعد التبديل.
                key: Key('dir_chip_${c.key}'),
                label: Text(tr(c.label),
                    style: t(13,
                        weight: FontWeight.w800,
                        // كحلي على برتقالي (6.1:1) للمختار، ولون العنوان للباقي
                        // (كان كحلي على كحلي في الوضع الداكن ~1.1:1).
                        color: _chip == c.key ? AppColors.navy : AppColors.heading)),
                selected: _chip == c.key,
                showCheckmark: false,
                selectedColor: AppColors.orange,
                backgroundColor: AppColors.card,
                side: BorderSide(
                    color: _chip == c.key ? AppColors.orange : AppColors.line),
                shape: const StadiumBorder(),
                onSelected: (_) => setState(() {
                  _chip = c.key;
                  _chipSpecialtyId =
                      c.key.startsWith('sp:') ? int.tryParse(c.key.substring(3)) : null;
                }),
              ),
            ),
        ],
      ),
    );
  }

  /// كارت الدكتور/المعمل بنفس كارت الرئيسية بالحرف: غلاف مالي للكارت من فوق،
  /// الاسم، النوع تحته، وفي الآخر سطر العنوان (+ «زيارة منزلية» للمعامل).
  Widget _card(Map m, double width) {
    final name = entityName(m);
    final isLab = widget.kind == DirectoryKind.labs;
    final line1 = isLab
        ? '${m['tests'] ?? ''}'
        : [
            if (pickName(m, 'specialty').isNotEmpty) pickName(m, 'specialty'),
            if (pickName(m, 'clinic_name').isNotEmpty) pickName(m, 'clinic_name'),
          ].join(' — ');
    final line2 = [
      if (pickName(m, 'address').isNotEmpty) pickName(m, 'address'),
      if (pickName(m, 'region_name').isNotEmpty) pickName(m, 'region_name'),
    ].join(sep());
    final pu = '${m['photo_url'] ?? ''}';
    return SizedBox(
        height: 262 + (gTextScale - 1) * 140,
        child: PharmacyChip(
          key: Key('directory_card_${m['id']}'),
          width: width,
          name: name,
          addr: line2,
          open: true,
          showStatus: false,
          logoMode: true,
          directoryMode: true,
          icon: isLab ? Icons.science_outlined : Icons.medical_services_outlined,
          imageUrl: pu.isEmpty
              ? null
              : live.client.directoryPhotoUrl(_path, m['id'] as int, pu),
          category: line1.isEmpty
              ? (isLab ? 'معامل' : 'دكاترة')
              : (isLab ? 'معامل' : line1),
          meta: isLab && _home(m) ? 'زيارة منزلية' : null,
          badge: outOfRegionBadge(m, compact: true),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => DirectoryDetailPage(
                  kind: _path, id: m['id'] as int, name: name, row: Map<String, dynamic>.from(m as Map)))),
        ),
    );
  }

  void _pickRegion() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RegionScreen(
            changeMode: true,
            onSaved: () {
              Navigator.of(context).maybePop();
              _load();
            },
            onUnauthorized: () => Navigator.of(context).maybePop(),
          )));

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(title: _title, subtitle: _subtitle),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.heading.withValues(alpha: 0.10),
                      blurRadius: 16,
                      offset: const Offset(0, 6)),
                ],
              ),
              child: TextField(
                key: const Key('directory_search'),
                controller: _q,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  hintText: widget.kind == DirectoryKind.labs
                      ? tr('دوّر باسم المعمل أو التحليل...')
                      : tr('دوّر باسم الطبيب أو التخصص...'),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.search), onPressed: _load),
                ),
              ),
            ),
          ),
          _chipRow(),
          const SizedBox(height: 8),
          if (_loading || !_loaded)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator())),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(_error!, style: t(13, color: AppColors.muted)),
                const SizedBox(height: 8),
                TonalButton(label: 'جرّب تاني', onTap: _load),
              ]),
            ),
          if (!_loading && _error == null && _shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: _needRegion
                  ? AppCard(
                      key: const Key('directory_need_region'),
                      child: Column(children: [
                        Text(
                            widget.kind == DirectoryKind.labs
                                ? 'محتاجين منطقتك عشان نعرض المعامل القريبة منك'
                                : 'محتاجين منطقتك عشان نعرض الدكاترة القريبين منك',
                            style: caption,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 6),
                        TextButton(
                          key: const Key('directory_need_region_btn'),
                          onPressed: _pickRegion,
                          child: Text('اختار منطقتك',
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ]))
                  : Center(
                      child: Text('مفيش نتايج',
                          style: t(13, color: AppColors.muted))),
            ),
          // نفس مقاس كارت الرئيسية بالظبط (150×168) — عمودين.
          if (_shown.isNotEmpty)
            LayoutBuilder(builder: (ctx, cs) {
              final w = gridCardWidth(cs.maxWidth - gridPad * 2);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: gridPad),
                child: Wrap(spacing: gridGap, runSpacing: gridGap, children: [
                  for (final m in _shown) _card(m, w),
                ]),
              );
            }),
          _moreRow(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
