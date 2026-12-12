import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:url_launcher/url_launcher.dart';
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'market.dart' show ProductPage;
import 'med_sections.dart' show PharmacyChip, gridCardWidth, gridCardHeight, gridGap, gridPad;

/// مفضلة السوق: مفتاحها رقم الإعلان (مش العنوان — عناوين الإعلانات ممكن تتكرر).
final ValueNotifier<Set<int>> favoriteIds = ValueNotifier<Set<int>>(<int>{});

Future<void> loadFavoriteIds() async {
  if (!live.active) return;
  try {
    final l = await live.client.myFavorites();
    favoriteIds.value = {for (final m in l.whereType<Map>()) (m['id'] as num).toInt()};
  } catch (_) {}
}

/// تبديل (إضافة/إزالة) مع تحديث فوري ورجوع لو السيرفر رفض. بيرجع الحالة الجديدة.
/// المفضلة بيانات حساب: الزائر بياخد رسالة الدخول الزرقاء ومايتغيّرش عنده حاجة.
Future<bool> toggleFavorite(BuildContext context, int listingId) async {
  if (!requireLogin(context, action: tr('المفضلة'))) {
    return favoriteIds.value.contains(listingId);
  }
  final was = favoriteIds.value.contains(listingId);
  favoriteIds.value = was ? ({...favoriteIds.value}..remove(listingId)) : {...favoriteIds.value, listingId};
  try {
    await live.client.listingFavorite(listingId, !was);
  } catch (e) {
    favoriteIds.value = was ? {...favoriteIds.value, listingId} : ({...favoriteIds.value}..remove(listingId));
    if (context.mounted) showAppSnack(context, apiErrorText(e, fallback: 'تعذّر حفظ المفضلة'));
    return was;
  }
  return !was;
}

/// السعر زي main (fmtPrice): أرقام عربية بفاصل آلاف + « ج»، أو «بدون سعر».
String shareMoney(num? v) {
  if (v == null || v <= 0) return tr('بدون سعر');
  // أرقام لاتينية بفواصل آلاف زي باقي التطبيق، والوحدة حسب اللغة.
  return '${fmtNum(v)}${moneySuffix()}';
}

/// نص ورابط المشاركة بالظبط زي main (market.js).
String shareText(String title, num? price, int id) =>
    '${tr('شوف الإعلان ده على سوق لاقينو:')}\n$title\n${shareMoney(price)}\nhttps://laqino.tech/share/listing/$id';

Uri shareUri(String title, num? price, int id) => Uri.parse('https://wa.me/?text=${Uri.encodeComponent(shareText(title, price, id))}');

/// فتح واتساب بنص المشاركة (من غير canLaunchUrl: بيتفتح في التطبيق الخارجي مباشرة).
Future<void> shareListing(BuildContext context, {required String title, required num? price, required int id}) async {
  try {
    final ok = await launchUrl(shareUri(title, price, id), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) showAppSnack(context, 'تعذّر فتح واتساب');
  } catch (_) {
    if (context.mounted) showAppSnack(context, 'تعذّر فتح واتساب');
  }
}

/// مفضلتي (main: GET /my/favorites).
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});
  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  List? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.myFavorites();
      favoriteIds.value = {for (final m in r.whereType<Map>()) (m['id'] as num).toInt()};
      if (mounted) setState(() { _rows = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() { _error = apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'); _rows ??= const []; });
    }
  }

  Future<void> _remove(Map m) async {
    final id = (m['id'] as num).toInt();
    await toggleFavorite(context, id);
    if (!favoriteIds.value.contains(id)) setState(() => _rows!.remove(m));
  }

  void _open(Map m) {
    final id = (m['id'] as num).toInt();
    final imgs = (m['images'] as List?) ?? const [];
    final ad = MarketAd(entityTitle(m), '', ((m['price'] as num?) ?? 0).round(), '', Icons.sell_outlined, AppColors.navy, AppColors.navy,
        listingId: id, photo: imgs.isEmpty ? null : live.client.listingImageUrl(id, (imgs.first as num).toInt()));
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductPage(ad: ad)));
  }

  Widget _favCard(Map x, double width) {
    final id = (x['id'] as num).toInt();
    final imgs = (x['images'] as List?) ?? const [];
    final url = imgs.isEmpty
        ? null
        : live.client.listingImageUrl(id, (imgs.first as num).toInt());
    return SizedBox(
      height: gridCardHeight(),
      child: Stack(children: [
        PharmacyChip(
          key: Key('fav_row_$id'),
          width: width,
          name: entityTitle(x),
          addr: '',
          open: false,
          showStatus: false,
          icon: Icons.sell_outlined,
          imageUrl: url,
          category: 'السوق',
          meta: x['price'] == null ? null : trArgs('{0} ج', [x['price']]),
          onTap: () => _open(x),
        ),
        Positioned(
          top: 4,
          left: 4,
          child: Material(
            color: AppColors.card,
            shape: const CircleBorder(),
            child: IconButton(
              key: Key('fav_rm_$id'),
              tooltip: tr('شيل من المفضلة'),
              visualDensity: VisualDensity.compact,
              onPressed: () => _remove(x),
              icon: const Icon(Icons.favorite, color: AppColors.red, size: 18),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    AppLangScope.of(context);
    final rows = _rows;
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'مفضلتي', subtitle: 'الإعلانات اللي حفظتها'),
        if (rows == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: caption)),
          if (rows.isEmpty && _error == null)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('لا توجد إعلانات في المفضلة بعد', key: const Key('fav_empty'), style: caption))),
          // نفس كارت/شبكة الرئيسية: غلاف مالي، اسم، والسعر في سطر تحت (مش صورة صغيرة).
          if (rows.isNotEmpty)
            LayoutBuilder(builder: (ctx, cs) {
              final w = gridCardWidth(cs.maxWidth);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: gridPad),
                child: Wrap(spacing: gridGap, runSpacing: gridGap, children: [
                  for (final x in rows) _favCard(x as Map, w),
                ]),
              );
            }),
        ],
      ]),
    );
  }
}
