import '../ui.dart';
import 'package:geolocator/geolocator.dart';
import '../data.dart';
import '../gps.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';

enum _Phase { prompt, gps, manual }

/// ليه إحنا في الاختيار اليدوي بدل التحديد التلقائي؟
///   location: مقدرناش نجيب موقعك أصلاً (صلاحية/خدمة مقفولة/timeout/إحداثيات فاضية)
///   outside : جبنا إحداثيات سليمة والسيرفر قال مفيش منطقة عندها
///   server  : جبنا إحداثيات بس فيه مشكلة تانية (ambiguous أو خطأ اتصال)
enum _GpsProblem { none, location, outside, ambiguous, server }

/// Screen a7 — «فين توصلك؟»: location-first, first thing after
/// login, no skip.
///
/// GPS result — three states, all implemented, never guessed:
/// clear (one region, confirm it), ambiguous (NO candidates from
/// the server — the user must choose manually), unspecified
/// (honest «not working in your area» + manual selection from
/// activated regions only). A GPS failure (permission denied)
/// shows a short message + manual selection. No invented
/// distances, no stars anywhere on this screen.
///
/// a7b — real GPS only: the button tries a real geolocation fix and
/// POST /api/location/resolve. There is no demo resolver any more: with
/// no server the screen says so and asks for a manual region instead of
/// showing an invented location.
class RegionScreen extends StatefulWidget {
  final bool changeMode;
  final void Function()? onSaved;
  final void Function()? onUnauthorized;
  const RegionScreen({
    super.key,
    this.changeMode = false,
    this.onSaved,
    this.onUnauthorized,
  });

  @override
  State<RegionScreen> createState() => _RegionScreenState();
}

class _RegionScreenState extends State<RegionScreen> {
  _Phase _phase = _Phase.prompt;
  bool _resolvingGps = false;

  /// GPS outcome, once resolved (real resolve — see _resolveGps).
  Region? _gpsRegion; // clear outcome
  bool _gpsAmbiguous = false; // ambiguous: NO candidates, manual only
  bool _gpsUnspecified = false;
  /// اسم المحافظة اللي النقطة جواها لما السيرفر يقول «uncovered» (منطقة معروفة
  /// بس مفيهاش مركز مفعّل) — بنقولها للعميل بدل «مافيش بيانات» العمياء.
  String? _gpsGov;
  // «مفيش منطقة عند موقعك»: العميل مايتحبسش قصاد نص مسدود — بنفتح شجرة
  // المناطق على طول ونكتب سطر صغير فوقها يوضّح السبب.
  bool _manualFromGps = false;
  _GpsProblem _gpsProblem = _GpsProblem.none;
  /// مناطق السيرفر رجّع لها أولاد فاضية: آخر مستوى فعليًا. الـlevel لوحده
  /// بيقول إن المركز ليه أولاد، وده اللي كان بيودّي على شاشة فاضية.
  final Set<int> _leafIds = <int>{};
  bool _gpsDenied = false;
  // فشل قراية الـGPS نفسه (timeout أو خطأ من النظام) — رسالة عن الموقع،
  // مش رسالة اتصال بالسيرفر: السيرفر ما اتكلّمش أصلًا.
  bool _gpsLocationFailed = false;
  String? _gpsError; // resolve/network failure — error card + manual
  // Manual flow state.
  List<Region> _trail = []; // breadcrumb: governorate → city → district
  List<Region>? _manualItems;
  String? _manualError;
  bool _manualLoading = false;
  Region? _manualSelected;

  bool _saving = false;

  void _resetGpsOutcome() {
    _gpsRegion = null;
    _gpsAmbiguous = false;
    _gpsUnspecified = false;
    _gpsGov = null;
    _manualFromGps = false;
    _gpsProblem = _GpsProblem.none;
    _gpsDenied = false;
    _gpsLocationFailed = false;
    _gpsError = null;
  }

  /// a7b — real GPS: a real geolocation fix + POST
  /// /api/location/resolve, mapped onto the three states.
  /// Demo/preview mode (no server) uses the demo resolver instead.
  /// Denied/unavailable geolocation shows the honest denied UI —
  /// the demo resolver NEVER runs in live mode: it would auto-select
  /// a demo region (مدينة نصر), which the confirmed contract
  /// forbids (no default region).
  Future<void> _resolveGps() async {
    if (_resolvingGps) return;
    setState(() {
      _resolvingGps = true;
      _resetGpsOutcome();
    });
    // الزائر بيحدد موقعه زي المسجّل بالظبط: /api/location/resolve علني
    // (server.py: بلا تسجيل دخول)، فمفيش سبب نمنعه. لو فشل أو اتلغى الإذن
    // أو السيرفر رجّع مفيش منطقة، الشاشة بتنزّل على الاختيار اليدوي.
    // قراية الـGPS مفصولة عن نداء السيرفر: فشل قراية الموقع مش فشل اتصال،
    // ورسالة «السيرفر» في الحالة دي بتضلّل العميل (عيب من دورة المناطق).
    Position? pos;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _showGpsDenied();
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _showGpsDenied();
        return;
      }
      // السلسلة: high/8s → آخر موقع معروف لو عمره أقل من 5 دقايق →
      // محاولة تانية medium/20s. أي قراءة بتنجح بتتبعت لنفس النداء تحت.
      pos = await readPositionChain();
    } catch (_) {
      pos = null;
    }
    if (pos == null) {
      // الـGPS نفسه ما رجعش قراية (timeout أو خطأ نظام): رسالة موقع.
      _showGpsLocationFailed();
      return;
    }
    live.gpsLat = pos.latitude;
    live.gpsLng = pos.longitude;
    try {
      final result = await live.resolveGps(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() {
        _resolvingGps = false;
        _phase = _Phase.gps;
        switch (result.state) {
          case 'clear':
            // نتيجة غير متسقة مع المسافة (إحداثيات مقلوبة مثلًا) = فشل،
            // مش «برّه التغطية»: السيرفر رد بمنطقة بس المسافة بتقول إنها
            // بعيدة. ممنوع تتخزن وممنوع تتعرض كاقتراح.
            if (result.trusted) {
              _gpsRegion = result.region;
            } else {
              _manualFromGps = true;
              _gpsProblem = _GpsProblem.server;
            }
          case 'ambiguous':
            // NO candidates from the server — manual selection only.
            _gpsAmbiguous = true;
          case 'uncovered':
            // محافظة معروفة ومفيش فيها مركز مفعّل: نفس مسار «مش مغطاة»،
            // بس باسم المحافظة عشان الرسالة تبقى مفيدة.
            _gpsUnspecified = true;
            _gpsGov = result.governorateName;
          case 'unspecified':
          default:
            _gpsUnspecified = true;
        }
        // مشكلة في تحديد المنطقة: نفتح الشجرة في نفس الخطوة بدل نص مسدود،
        // وسبب التحويل بحدد الرسالة: «برّه التغطية» مش بنقولها إلا لما
        // يكون معانا إحداثيات سليمة والسيرفر ردّ إن مفيش منطقة.
        if (_gpsUnspecified) {
          _manualFromGps = true;
          _gpsProblem = _GpsProblem.outside;
        } else if (_gpsAmbiguous) {
          // أكتر من منطقة قريبة: مش عطل، العميل بس محتاج يختار.
          _manualFromGps = true;
          _gpsProblem = _GpsProblem.ambiguous;
        } else if (_gpsRegion == null) {
          _manualFromGps = true;
          _gpsProblem = _GpsProblem.server;
        }
      });
      if (_manualFromGps && mounted) _openManual();
    } catch (_) {
      // النداء نفسه فشل (شبكة/سيرفر): رسالة عامة + الشجرة، مش رسالة تغطية.
      if (!mounted) return;
      setState(() {
        _resolvingGps = false;
        _gpsError = 'تعذّر تحديد موقعك';
        _manualFromGps = true;
        _gpsProblem = _GpsProblem.server;
      });
      _openManual();
    }
  }

  /// فشل قراية الـGPS: رسالة عن الموقع + الاختيار اليدوي، من غير أي ذكر للسيرفر.
  void _showGpsLocationFailed() {
    if (!mounted) return;
    setState(() {
      _resolvingGps = false;
      _gpsLocationFailed = true;
      _manualFromGps = true;
      _gpsProblem = _GpsProblem.location;
    });
    _openManual();
  }

  void _showGpsDenied() {
    if (!mounted) return;
    setState(() {
      _resolvingGps = false;
      _gpsDenied = true;
      _manualFromGps = true;
      _gpsProblem = _GpsProblem.location;
    });
    _openManual();
  }

  /// «جرّب تاني»: نرجع لشاشة البداية بالسبينر ونعيد المحاولة من الأول.
  void _retryGps() {
    setState(() {
      _phase = _Phase.prompt;
      _resetGpsOutcome();
    });
    _resolveGps();
  }

  void _openManual() {
    setState(() {
      _phase = _Phase.manual;
      _manualSelected = null;
    });
    if (_manualItems == null && !_manualLoading) _loadManual();
  }

  Future<void> _loadManual() async {
    setState(() {
      _manualLoading = true;
      _manualError = null;
      _manualItems = null;
    });
    try {
      final fetched = await live.loadRegions(
          parentId: _trail.isEmpty ? null : _trail.last.id);
      // Server list rows carry no path field, and Region.path's demo-tree
      // fallback would show DEMO parent names for live ids (the demo and
      // server trees share ids). Stamp the real path from the drill trail.
      final prefix = _trail.map((t) => t.name).join(' — ');
      final items = [
        for (final r in fetched)
          r.copyWith(
              pathOverride: prefix.isEmpty ? r.name : '$prefix — ${r.name}')
      ];
      if (!mounted) return;
      if (items.isEmpty && _trail.isNotEmpty) {
        // مفيش أولاد فعلًا: المركز آخر مستوى — نختاره على طول بدل شاشة فاضية.
        setState(() {
          _manualItems = items;
          _manualLoading = false;
          _leafIds.add(_trail.last.id);
          _manualSelected = _trail.last;
        });
        return;
      }
      setState(() {
        _manualItems = items;
        _manualLoading = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        setState(() => _manualLoading = false);
        widget.onUnauthorized?.call();
        return;
      }
      setState(() {
        _manualError = e.message;
        _manualLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _manualError = 'تعذّر تحميل المناطق';
        _manualLoading = false;
      });
    }
  }

  void _tapManual(Region r) {
    if (r.hasChildren && !_leafIds.contains(r.id)) {
      setState(() {
        _trail = [..._trail, r];
        _manualSelected = null;
      });
      _loadManual();
    } else {
      setState(() => _manualSelected = r);
    }
  }

  void _manualBack() {
    if (_trail.isNotEmpty) {
      setState(() {
        _trail = _trail.sublist(0, _trail.length - 1);
        _manualSelected = null;
      });
      _loadManual();
    } else {
      setState(() {
        _phase = _Phase.prompt;
        _manualFromGps = false;
        _gpsProblem = _GpsProblem.none;
      });
    }
  }

  Future<void> _save(Region r) async {
    if (_saving) return;
    setState(() => _saving = true);
    String? err;
    try {
      err = await live.saveRegion(r);
    } catch (_) {
      err = 'تعذّر الاتصال بالسيرفر';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (err == '__unauthorized__') {
      widget.onUnauthorized?.call();
      return;
    }
    if (err != null) {
      showAppSnack(context, err, icon: Icons.error_outline);
      return;
    }
    widget.onSaved?.call();
  }

  String get _manualTitle {
    switch (_trail.length) {
      case 0:
        return 'اختار المحافظة';
      case 1:
        return 'اختار المدينة / المركز';
      default:
        return 'اختار المنطقة / الحي';
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'فين توصلك؟',
            subtitle: widget.changeMode
                ? 'غيّر المنطقة اللي بتوصلك'
                : 'عشان نوصّلك صح من أول مرة',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: switch (_phase) {
              _Phase.prompt => _prompt(),
              _Phase.gps => _gpsResult(),
              _Phase.manual => _manual(),
            },
          ),
        ],
      ),
    );
  }

  Widget _currentRegionCard() {
    final r = live.currentRegion;
    if (r == null) return const SizedBox.shrink();
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.check_circle_outlined, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('منطقتك الحالية', style: caption),
                Text(r.path, style: bodyBold),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _prompt() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.changeMode) ...[
          _currentRegionCard(),
          const SizedBox(height: 20),
        ],
        const SizedBox(height: 24),
        // LARGE GPS button in the middle.
        Center(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _resolvingGps ? null : _resolveGps,
              customBorder: const CircleBorder(),
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.orange.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(Icons.my_location_outlined,
                    size: 52, color: Colors.white),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text('حدد موقعي',
              style: t(20, weight: FontWeight.w800, color: AppColors.heading)),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text('هنستخدم موقعك مرة واحدة بس عشان نعرف منطقتك',
              style: caption, textAlign: TextAlign.center),
        ),
        if (_resolvingGps) ...[
          const SizedBox(height: 20),
          const Center(
              child:
                  CircularProgressIndicator(color: AppColors.orange)),
          const SizedBox(height: 8),
          Center(child: Text('بنحدد موقعك...', style: caption)),
        ],
        const SizedBox(height: 20),
        TextButton(
          onPressed: _resolvingGps ? null : _openManual,
          child: Text('أو اختار منطقتك بنفسك',
              style: t(15,
                  weight: FontWeight.w800, color: AppColors.orange)),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// شارة «تجريبي» اتشالت من التطبيق: مفيش محتوى تجريبي يتعرض.
  Widget _demoBadgeRow() => const SizedBox.shrink();

  Widget _gpsResult() {
    // GPS failure: short message + manual selection, no dead end.
    if (_gpsDenied) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_off_outlined,
                    color: AppColors.orange, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('مقدرناش نوصل لموقعك', style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          'اتأكد إن الـ GPS مفتوح وإنك سمحت للتطبيق يستخدم موقعك، أو اختار منطقتك بنفسك.',
                          style: t(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'اختار منطقتك بنفسك',
            icon: Icons.edit_location_outlined,
            onTap: _openManual,
          ),
        ],
      );
    }
    // Unspecified: honest message + manual selection from
    // ACTIVATED regions only. No invented lists.
    if (_gpsUnspecified) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outlined,
                    color: AppColors.orange, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          _gpsGov == null
                              ? 'إحنا لسه مش شغالين في منطقتك'
                              : trArgs('إحنا لسه مش شغالين في {0}', [_gpsGov]),
                          style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          _gpsGov == null
                              ? 'موقعك برّه المناطق المفعّلة دلوقتي — اختار من المناطق المفعّلة بس.'
                              : trArgs('موقعك في {0}، ومفيش مركز مفعّل بيغطيه دلوقتي. اختار أقرب منطقة متاحة، أو جرّب تاني بعدين.', [_gpsGov]),
                          style: t(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'اختار من المناطق المفعّلة',
            icon: Icons.edit_location_outlined,
            onTap: _openManual,
          ),
        ],
      );
    }
    // Ambiguous: the server returns NO candidates (region == null)
    // — the user must choose manually. No invented cards.
    if (_gpsAmbiguous) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_searching_outlined,
                    color: AppColors.orange, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('مقدرناش نحدد منطقتك بدقة', style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          'موقعك قريب من أكتر من منطقة — اختار منطقتك بنفسك من المناطق المفعّلة.',
                          style: t(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'اختار منطقتك بنفسك',
            icon: Icons.edit_location_outlined,
            onTap: _openManual,
          ),
        ],
      );
    }
    // GPS read failed (timeout / system error): the message is about the
    // location, not the server. The server was never called.
    if (_gpsLocationFailed) {
      return Column(
        key: const Key('region_gps_location_failed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.my_location_outlined,
                    color: AppColors.orange, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('مقدرناش نحدد موقعك بالـGPS', style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          'اتأكد إن الـ GPS شغال وإن التطبيق مسموح له بموقعك، أو اختار منطقتك بنفسك.',
                          style: t(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'اختار منطقتك بنفسك',
            icon: Icons.edit_location_outlined,
            onTap: _openManual,
          ),
        ],
      );
    }
    // Resolve/network failure: honest error + manual selection.
    // Never fabricate a region.
    if (_gpsError != null) {
      return Column(
        key: const Key('region_gps_server_failed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline,
                    color: AppColors.orange, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('تعذّر تحديد موقعك', style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          'حصلت مشكلة في الاتصال بالسيرفر — اختار منطقتك بنفسك.',
                          style: t(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'اختار منطقتك بنفسك',
            icon: Icons.edit_location_outlined,
            onTap: _openManual,
          ),
        ],
      );
    }
    // Clear: one region, confirm it.
    final r = _gpsRegion;
    if (r != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _demoBadgeRow(),
          AppCard(
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.greenSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_outlined,
                      color: AppColors.green, size: 34),
                ),
                const SizedBox(height: 12),
                Text('دي منطقتك؟', style: titleLg),
                const SizedBox(height: 4),
                Text(r.name,
                    style: t(20,
                        weight: FontWeight.w900, color: AppColors.heading)),
                Text(r.path, style: caption),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OrangeButton(
            label: 'أيوه، دي منطقتي',
            icon: Icons.check_circle_outline,
            onTap: _saving ? null : () => _save(r),
          ),
          if (_saving) ...[
            const SizedBox(height: 12),
            const Center(
                child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: AppColors.orange, strokeWidth: 2.5))),
          ],
          const SizedBox(height: 4),
          TextButton(
            onPressed: _saving ? null : _openManual,
            child: Text('مش دي؟ اختار بنفسك',
                style: t(14,
                    weight: FontWeight.w800, color: AppColors.orange)),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  /// نص التنبيه فوق الشجرة — بيتغيّر حسب سبب التحويل، وممنوع نقول
  /// «برّه التغطية» إلا لو معانا إحداثيات سليمة والسيرفر ردّ إن مفيش منطقة.
  String get _gpsNoticeText {
    switch (_gpsProblem) {
      case _GpsProblem.location:
        return 'مقدرناش نجيب موقعك دلوقتي (الصلاحية أو إشارة الـGPS) — اختار منطقتك من القايمة، أو جرّب تاني.';
      case _GpsProblem.outside:
        return _gpsGov == null
            ? 'موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة'
            : trArgs('موقعك في {0} ولسه مش مغطى عندنا — اختار أقرب منطقة متاحة', [_gpsGov]);
      case _GpsProblem.ambiguous:
        return 'فيه أكتر من منطقة قريبة منك — اختار منطقتك من القايمة';
      case _GpsProblem.server:
        return 'حصلت مشكلة وإحنا بنحدد منطقتك — اختار منطقتك من القايمة';
      case _GpsProblem.none:
        return '';
    }
  }

  Widget _manual() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_manualFromGps) ...[
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                    _gpsProblem == _GpsProblem.location
                        ? Icons.location_disabled_outlined
                        : _gpsProblem == _GpsProblem.outside
                            ? Icons.info_outlined
                            : Icons.error_outline,
                    color: AppColors.orange,
                    size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_gpsNoticeText,
                      style: t(13, color: AppColors.muted)),
                ),
              ],
            ),
          ),
          if (_gpsProblem == _GpsProblem.location)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('region_gps_retry'),
                onPressed: _retryGps,
                icon: const Icon(Icons.refresh, size: 18,
                    color: AppColors.orange),
                label: Text('جرّب تاني',
                    style: t(14,
                        weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (widget.changeMode) ...[
          _currentRegionCard(),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_outlined, size: 20),
              color: AppColors.heading,
              style: IconButton.styleFrom(
                backgroundColor: AppColors.card,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: AppColors.line)),
              ),
              onPressed: _manualBack,
              tooltip: tr('رجوع'),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(_manualTitle, style: titleLg)),
          ],
        ),
        if (_trail.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_trail.map((r) => r.name).join(' › '), style: caption),
        ],
        const SizedBox(height: 12),
        if (_manualLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: CircularProgressIndicator(color: AppColors.orange),
            ),
          )
        else if (_manualError != null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('تعذّر تحميل المناطق', style: titleSm),
                const SizedBox(height: 4),
                Text(_manualError!, style: caption),
                const SizedBox(height: 12),
                TonalButton(
                  label: 'حاول تاني',
                  icon: Icons.refresh_outlined,
                  onTap: _loadManual,
                ),
              ],
            ),
          )
        // مركز السيرفر رجّع له أولاد فاضية = آخر مستوى فعلًا (بعد ما دخلناه).
        // ممنوع الكارت ده يظهر لمجرد إن القايمة فاضية: القايمة الفاضية في
        // المستوى الأول أو أثناء التحميل مش دليل إن مفيش أولاد. ولما كارت
        // الاختيار نفسه ظاهر، مفيش داعي لكارت تاني بيقول نفس الكلام.
        else if (_manualItems != null &&
            _manualItems!.isEmpty &&
            _trail.isNotEmpty &&
            _leafIds.contains(_trail.last.id)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AppCard(
              onTap: _saving
                  ? null
                  : () => setState(() => _manualSelected = _trail.last),
              child: Row(
                children: [
                  const Icon(Icons.location_on_outlined,
                      color: AppColors.orange),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(trArgs('اختر «{0}»', [_trail.last.name]),
                          style: bodyBold)),
                  if (_manualSelected?.id == _trail.last.id)
                    const Icon(Icons.check_circle_outlined,
                        color: AppColors.orange, size: 20),
                ],
              ),
            ),
          ),
        ]
        else if (_manualItems != null)
          ..._manualItems!.map((r) {
            final isCurrent = live.currentRegion?.id == r.id;
            final isSelected = _manualSelected?.id == r.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: _saving ? null : () => _tapManual(r),
                child: Row(
                  children: [
                    Icon(
                        r.hasChildren
                            ? Icons.folder_outlined
                            : Icons.location_on_outlined,
                        color: AppColors.orange),
                    const SizedBox(width: 10),
                    Expanded(child: Text(r.name, style: bodyBold)),
                    if (isCurrent)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('الحالية',
                              style: t(11,
                                  weight: FontWeight.w800,
                                  color: AppColors.green)),
                          const SizedBox(width: 4),
                          const Icon(Icons.check_circle_outlined,
                              color: AppColors.green, size: 18),
                        ],
                      )
                    else if (isSelected)
                      const Icon(Icons.check_circle_outlined,
                          color: AppColors.orange, size: 20)
                    else if (r.hasChildren)
                      ForwardChevron(color: AppColors.muted),
                  ],
                ),
              ),
            );
          }),
        if (_manualSelected != null) ...[
          const SizedBox(height: 4),
          OrangeButton(
            label: 'أيوه، دي منطقتي',
            icon: Icons.check_circle_outline,
            onTap: _saving ? null : () => _save(_manualSelected!),
          ),
          if (_saving) ...[
            const SizedBox(height: 12),
            const Center(
                child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: AppColors.orange, strokeWidth: 2.5))),
          ],
        ],
        const SizedBox(height: 16),
        Center(
          child: Text(
              'لو مش لاقي منطقتك، يبقى لسه مش مفعّلة عندنا — وهنضيف مناطق جديدة قريب.',
              style: caption,
              textAlign: TextAlign.center),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
