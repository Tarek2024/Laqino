import '../square_image.dart';
import '../i18n.dart';
import '../live.dart';
import '../net_image.dart';
import '../page.dart';
import '../photo_viewer.dart';
import '../theme.dart';
import '../ui.dart';

/// صفحة تفاصيل منتج الصيدلية (كانت مش موجودة: الضغط على المنتج مكانش بيعمل
/// حاجة). بتعرض كل صور المنتج في معرض بالسحب، والاسم والماركة والسعر والوصف
/// والصيدلية، وعدّاد الكمية اللي بيرجّع الكمية المختارة لصفحة الصيدلية.
class ProductDetailsPage extends StatefulWidget {
  /// صف المنتج زي ما راجع من صفحة الصيدلية:
  /// id / title / title_en / brand / description / price / old_price / images.
  final Map product;
  final int pharmacyId;
  final String pharmacyName;
  final String pharmacyAddress;
  final int initialQty;
  const ProductDetailsPage(
      {super.key,
      required this.product,
      required this.pharmacyId,
      this.pharmacyName = '',
      this.pharmacyAddress = '',
      this.initialQty = 0});

  @override
  State<ProductDetailsPage> createState() => _ProductDetailsPageState();
}

class _ProductDetailsPageState extends State<ProductDetailsPage> {
  final _gallery = PageController();
  int _page = 0;
  late int _qty = widget.initialQty;

  int get _id => (widget.product['id'] as num?)?.toInt() ?? 0;
  int get _price => ((widget.product['price'] as num?) ?? 0).round();
  /// المنتج مش متسعّر (price = null): مش بنعرضه بسعر 0، بنقول «غير متاح»
  /// ومفيش إضافة للطلب خالص.
  bool get _sellable => (widget.product['price'] as num?) != null;
  int? get _oldPrice {
    final v = (widget.product['old_price'] as num?)?.round();
    return (v != null && v > _price) ? v : null;
  }

  /// صور المنتج بالترتيب (نفس سكيمة productImageUrl).
  List<String> get _photos => [
        for (final f in ((widget.product['images'] as List?) ?? const []))
          live.client.productImageUrl(_id, (f as num).toInt())
      ];

  @override
  void dispose() {
    _gallery.dispose();
    super.dispose();
  }

  void _openViewer() {
    final photos = _photos;
    if (photos.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoViewerPage(
              photos: photos,
              initialIndex: _page,
              seed: entityTitle(widget.product),
              icon: Icons.medication_outlined,
            )));
  }

  Widget _photo(String? url) {
    if (url == null) {
      return Container(
        color: AppColors.greenSoft,
        alignment: Alignment.center,
        child: Icon(Icons.medication_outlined,
            color: AppColors.green, size: 72),
      );
    }
    return SquareImage(
      image: netImage(url, cacheWidth: 900),
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => Container(
        color: AppColors.greenSoft,
        alignment: Alignment.center,
        child: Icon(Icons.medication_outlined,
            color: AppColors.green, size: 72),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final photos = _photos;
    final brand = '${widget.product['brand'] ?? ''}'.trim();
    final desc = '${widget.product['description'] ?? ''}'.trim();
    return PopScope<int>(
      // الرجوع بإيماءة النظام أو زر الرجوع لازم يرجّع الكمية الحالية كمان،
      // مش بس زر «أضف للطلب» — وإلا اللي المستخدم زوّده بيضيع.
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.of(context).pop(_qty);
      },
      child: PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 300,
            child: Stack(
              children: [
                Positioned.fill(
                  child: photos.length > 1
                      ? PageView.builder(
                          key: const Key('pd_gallery'),
                          controller: _gallery,
                          itemCount: photos.length,
                          onPageChanged: (i) => setState(() => _page = i),
                          itemBuilder: (_, i) => GestureDetector(
                            key: Key('pd_photo_$i'),
                            onTap: _openViewer,
                            child: _photo(photos[i]),
                          ),
                        )
                      : GestureDetector(
                          key: const Key('pd_photo_0'),
                          onTap: _openViewer,
                          child: _photo(photos.isEmpty ? null : photos.first),
                        ),
                ),
                PositionedDirectional(
                  top: 48,
                  start: 16,
                  child: IconButton(
                    key: const Key('pd_back'),
                    // arrow_back_outlined بيتقلب لوحده في RTL (matchTextDirection)،
                    // فالسهم بيشاور صح في العربي (يمين) والإنجليزي (شمال).
                    // قبل كده كان arrow_forward في العربي وده بيتقلب كمان فكان
                    // بيطلع شايل شمال — اتجاه غلط.
                    icon: const Icon(Icons.arrow_back_outlined),
                    color: Colors.white,
                    // خلفية غامقة ثابتة + ظل: السهم بيبان على أي صورة فاتحة
                    // أو غامقة (كان أبيض على شفافية 0.2 فيختفي على صورة فاتحة).
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.6),
                      elevation: 3,
                      shadowColor: Colors.black54,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ],
            ),
          ),
          // مؤشر المعرض تحت الصورة (نقط + عدّاد) — نفس صفحة الإعلان.
          if (photos.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                key: const Key('pd_dots'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < photos.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: i == _page ? 20 : 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _page ? AppColors.orange : AppColors.line,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  const SizedBox(width: 10),
                  Container(
                    key: const Key('pd_counter'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      border: Border.all(color: AppColors.line),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text('${_page + 1}/${photos.length}',
                        textDirection: TextDirection.ltr,
                        style: t(11.5,
                            weight: FontWeight.w800, color: AppColors.ink)),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entityTitle(widget.product), style: titleXl),
                if (brand.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(brand, style: caption),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    priceText(_price, size: 22, color: AppColors.orange),
                    if (_oldPrice != null) ...[
                      const SizedBox(width: 8),
                      Text(trArgs('{0} ج', [fmtNum(_oldPrice!)]),
                          style: t(13,
                              weight: FontWeight.w700,
                              color: AppColors.muted).copyWith(
                              decoration: TextDecoration.lineThrough)),
                    ],
                  ],
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(tr('تفاصيل المنتج'), style: titleMd),
                  const SizedBox(height: 8),
                  Text(desc, style: body),
                ],
                if (widget.pharmacyName.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  AppCard(
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.greenSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.local_pharmacy_outlined,
                              color: AppColors.green, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.pharmacyName, style: titleSm),
                              if (widget.pharmacyAddress.isNotEmpty)
                                Text(widget.pharmacyAddress,
                                    style: caption,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // عدّاد الكمية + زر الإضافة للطلب (للمنتج المتسعّر بس).
                if (_sellable)
                Row(
                  children: [
                    _roundBtn(
                        key: const Key('pd_qty_remove'),
                        icon: Icons.remove,
                        onTap: () {
                          if (_qty > 0) setState(() => _qty--);
                        }),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text('$_qty',
                          key: const Key('pd_qty'),
                          style: t(16, weight: FontWeight.w800)),
                    ),
                    _roundBtn(
                        key: const Key('pd_qty_add'),
                        icon: Icons.add,
                        onTap: () => setState(() => _qty++)),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OrangeButton(
                    key: const Key('pd_add_btn'),
                    label: !_sellable
                        ? tr('غير متاح')
                        : _qty > 0
                            ? trArgs('أضف للطلب · {0} ج', [_price * _qty])
                            : tr('أضف للطلب'),
                    icon: _sellable
                        ? Icons.add_shopping_cart_outlined
                        : Icons.block_outlined,
                    onTap: _sellable ? () => Navigator.of(context).pop(_qty) : null,
                  ),
                ),
                const SizedBox(height: 110),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _roundBtn(
      {required Key key, required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: AppColors.card,
      shape: CircleBorder(side: BorderSide(color: AppColors.line)),
      child: InkWell(
        key: key,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, size: 20, color: AppColors.orange),
        ),
      ),
    );
  }
}
