import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:url_launcher/url_launcher.dart';
import '../live.dart';
import '../page.dart';
import '../net_image.dart';
import '../photo_viewer.dart';
import '../square_image.dart';
import '../theme.dart';
import '../region_badge.dart';

String _errText(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// صفحة تفاصيل طبيب/معمل/مقدم خدمة (main: GET /api/<kind>/<id>) —
/// البيانات المنشورة + الصورة + التقييمات (للخدمات: GET /services/<id>/ratings)
/// + زر الاتصال (main: GET /<kind>/<id>/contact — تسجيل دخول وحد ساعي).
class DirectoryDetailPage extends StatefulWidget {
  final String kind; // doctors | labs | services
  final int id;
  final String name;
  /// صف الكيان كما رجع من السيرفر. لو موجود، العنوان بيتحسب وقت الرسم
  /// (entityName بيختار اللغة)، فما بيفضلش بلغة لحظة الملاحة. `name` بيفضل
  /// زي ما هو كاحتياطي لأي نداء قديم.
  final Map<String, dynamic>? row;
  const DirectoryDetailPage(
      {super.key, required this.kind, required this.id, required this.name, this.row});
  @override
  State<DirectoryDetailPage> createState() => _DirectoryDetailPageState();
}

class _DirectoryDetailPageState extends State<DirectoryDetailPage> {
  Map? _d;
  Map? _ratings;
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await live.client.directoryDetail(widget.kind, widget.id);
      const Map? r = null;
      if (!mounted) return;
      setState(() { _d = d; _ratings = r; _loading = false; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = _errText(e); });
    }
  }

  Future<void> _contact() async {
    setState(() => _busy = true);
    try {
      final c = await live.client.directoryContact(widget.kind, widget.id);
      final phone = '${c['phone'] ?? ''}';
      final wa = '${c['whatsapp'] ?? ''}';
      if (!mounted) return;
      if (phone.isEmpty && wa.isEmpty) {
        showAppSnack(context, 'مفيش رقم متاح', icon: Icons.phone_disabled_outlined);
      } else if (!mounted) {
        return;
      } else {
        await showModalBottomSheet<void>(
          context: context,
          backgroundColor: AppColors.card,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          builder: (ctx) => AppDirectionality(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(entityName(c).isEmpty ? widget.name : entityName(c), style: titleSm),
                if (phone.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('dir_call'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                      onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                      icon: const Icon(Icons.call_outlined, size: 18),
                      label: Text('اتصل', style: t(14, weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ],
                if (wa.isNotEmpty) ...[
                  SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://wa.me/${wa.replaceAll(RegExp(r'\D'), '')}'),
                          mode: LaunchMode.externalApplication),
                      icon: Icon(Icons.chat_outlined, size: 18),
                      label: const Text('واتساب'),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, _errText(e), icon: Icons.error_outline);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _photo(Map d) {
    final url = '${d['photo_url'] ?? ''}';
    final fallback = CircleAvatar(
      radius: 34,
      backgroundColor: AppColors.bg,
      child: AvatarInitial(widget.name,
          style: t(24, weight: FontWeight.w900, color: AppColors.orange),
          fallbackSize: 30,
          fallbackColor: AppColors.orange),
    );
    if (url.isEmpty) return fallback;
    // صورة البروفايل نفسها تفتح العارض ملء الشاشة — القايمة بقت بتفتح
    // البروفايل، فالعارض مكانه هنا. ولو الصورة فشلت بترجع للحرف الأول.
    final full = live.client.directoryPhotoUrl(widget.kind, widget.id, url);
    return GestureDetector(
      key: const Key('dir_photo'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PhotoViewerPage(
              photos: [full],
              seed: widget.name,
              icon: widget.kind == 'labs'
                  ? Icons.science_outlined
                  : Icons.medical_services_outlined))),
      child: SquareImage(
        image: netImage(full, cacheWidth: 204),
        width: 68,
        height: 68,
        radius: 34,
        padding: EdgeInsets.zero,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }


  /// الاسم بلغة الواجهة الحالية من صف السيرفر، وwidget.name احتياطي لما
  /// الصف مش موجود أو ناقص. الهيدر والجسم بيقروا من هنا عشان ما يختلفوش.
  String get _name {
    final r = widget.row;
    if (r != null) {
      final n = entityName(r);
      if (n.isNotEmpty) return n;
    }
    return widget.name;
  }

  /// مواعيد العمل: schedule للدكاترة، hours للمعامل (السيرفر بيرجّعهم منفصلين).
  String _hours(Map d) {
    final sc = '${d['schedule'] ?? ''}'.trim();
    return sc.isNotEmpty ? sc : '${d['hours'] ?? ''}'.trim();
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final d = _d ?? const {};
    return PageScaffold(
      child: Column(children: [
        PageHeader(
            title: _name,
            subtitle: switch (widget.kind) {
          'doctors' => pickName(d, 'specialty'),
          'labs' => tr('معمل تحاليل'),
          _ => tr('مقدّم خدمة'),
        }),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.orange))
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!, style: caption)))
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      Row(children: [
                        _photo(d),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_name, style: titleMd),
                            if (outOfRegionBadge(d) != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: outOfRegionBadge(d)!,
                              ),
                            if (pickName(d, 'clinic_name').isNotEmpty) Text(pickName(d, 'clinic_name'), style: caption),
                            if (_ratings != null && (_ratings!['count'] as num? ?? 0) > 0)
                              Row(children: [
                                const Icon(Icons.star, size: 16, color: AppColors.amber),
                                Text(' ${_ratings!['average']} (${_ratings!['count']})', style: caption),
                              ]),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (pickName(d, 'address').isNotEmpty)
                            Text(trArgs('العنوان: {0}', [pickName(d, 'address')]), style: body),
                          if (pickName(d, 'region_name').isNotEmpty)
                            Text(trArgs('المنطقة: {0}', [pickName(d, 'region_name')]), style: caption),
                          // الدكاترة بيرجّعوا schedule والمعامل hours — الاتنين
                          // مواعيد العمل، وكانت مواعيد المعامل مش بتظهر خالص.
                          if (_hours(d).isNotEmpty) Text(trArgs('المواعيد: {0}', [_hours(d)]), style: caption),
                          if (pickName(d, 'tests').isNotEmpty)
                            Text(trArgs('التحاليل: {0}', [pickName(d, 'tests')]), style: caption),
                          if ('${d['home_visit'] ?? ''}' == '1' || d['home_visit'] == true)
                            Text(tr('زيارة منزلية متاحة'), style: caption),
                          if ('${d['bio'] ?? ''}'.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('${d['bio']}', style: body),
                          ],
                        ]),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('dir_contact_btn'),
                          onPressed: _busy ? null : _contact,
                          style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                          icon: const Icon(Icons.call_outlined, size: 18),
                          label: Text(_busy ? '...' : tr('اتصل / واتساب'), style: t(14, weight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                      if (_ratings != null) ...[
                        const SizedBox(height: 18),
                        SectionHeader(title: tr('التقييمات')),
                        const SizedBox(height: 8),
                        if (((_ratings!['items'] as List?) ?? const []).isEmpty)
                          AppCard(child: Text(tr('مفيش تقييمات لسه'), style: caption))
                        else
                          for (final r in ((_ratings!['items'] as List?) ?? const []).whereType<Map>()) ...[
                            AppCard(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  for (var i = 0; i < (r['stars'] as num? ?? 0).toInt(); i++)
                                    const Icon(Icons.star, size: 14, color: AppColors.amber),
                                ]),
                                if ('${r['comment'] ?? ''}'.isNotEmpty) Text('${r['comment']}', style: body),
                              ]),
                            ),
                            const SizedBox(height: 8),
                          ],
                      ],
                    ]),
        ),
      ]),
    );
  }
}
