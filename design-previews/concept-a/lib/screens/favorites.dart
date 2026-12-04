import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:url_launcher/url_launcher.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'market.dart' show ProductPage;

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
Future<bool> toggleFavorite(BuildContext context, int listingId) async {
  final was = favoriteIds.value.contains(listingId);
  favoriteIds.value = was ? ({...favoriteIds.value}..remove(listingId)) : {...favoriteIds.value, listingId};
  try {
    await live.client.listingFavorite(listingId, !was);
  } catch (e) {
    favoriteIds.value = was ? {...favoriteIds.value, listingId} : ({...favoriteIds.value}..remove(listingId));
    if (context.mounted) showAppSnack(context, e is api.ApiError ? e.message : 'تعذّر حفظ المفضلة');
    return was;
  }
  return !was;
}

/// السعر زي main (fmtPrice): أرقام عربية بفاصل آلاف + « ج»، أو «بدون سعر».
String shareMoney(num? v) {
  if (v == null || v <= 0) return 'بدون سعر';
  final s = v.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write('٬');
    buf.write(String.fromCharCode(0x0660 + int.parse(s[i])));
  }
  return '$buf ج';
}

/// نص ورابط المشاركة بالظبط زي main (market.js).
String shareText(String title, num? price, int id) =>
    'شوف الإعلان ده على سوق لاقينو:\n$title\n${shareMoney(price)}\nhttps://laqino.tech/share/listing/$id';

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
      if (mounted) setState(() { _error = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر'; _rows ??= const []; });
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
    final ad = MarketAd('${m['title']}', '', ((m['price'] as num?) ?? 0).round(), '', Icons.sell_outlined, AppColors.navy, AppColors.navy,
        listingId: id, photo: imgs.isEmpty ? null : live.client.listingImageUrl(id, (imgs.first as num).toInt()));
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductPage(ad: ad)));
  }

  @override
  Widget build(BuildContext context) {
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
          for (final x in rows)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: AppCard(
                key: Key('fav_row_${(x as Map)['id']}'),
                onTap: () => _open(x),
                child: Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ((x['images'] as List?) ?? const []).isEmpty
                        ? Container(width: 64, height: 64, color: AppColors.cream, child: const Icon(Icons.image_outlined, color: AppColors.muted))
                        : Image.network(live.client.listingImageUrl((x['id'] as num).toInt(), (((x['images'] as List).first) as num).toInt()), width: 64, height: 64, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(width: 64, height: 64, color: AppColors.cream, child: const Icon(Icons.image_outlined))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['title']}', style: titleSm, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(shareMoney(x['price'] as num?), style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
                  ])),
                  IconButton(
                    key: Key('fav_rm_${x['id']}'),
                    tooltip: 'شيل من المفضلة',
                    onPressed: () => _remove(x),
                    icon: const Icon(Icons.favorite, color: AppColors.red),
                  ),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
