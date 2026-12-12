import '../square_image.dart';
import 'dart:convert';
import 'dart:typed_data';
import '../ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../region_api.dart';
import '../theme.dart';
import '../net_image.dart';

String _err(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// تعديل إعلان كامل (main: POST /listings/<id>/edit، وواجهة «تعديل الإعلان» في index.js):
/// العنوان 3-120، الوصف ≤2000، التصنيف، المنطقة (شجرة)، حقول التصنيف الديناميكية
/// (السعر منها)، الحالة، قابل للتفاوض، مجهول، وحتى 8 صور بإضافة/حذف و«★ رئيسية».
/// أي تعديل بيرجّع الإعلان «قيد المراجعة».
class EditListingScreen extends StatefulWidget {
  final Map listing; // صف من GET /my/listings
  const EditListingScreen({super.key, required this.listing});
  @override
  State<EditListingScreen> createState() => _EditListingScreenState();
}

class _Img {
  final int fileId;
  final String? url;
  final Uint8List? bytes;
  _Img(this.fileId, {this.url, this.bytes});
}

class _EditListingScreenState extends State<EditListingScreen> {
  static const maxImages = 8;
  late final int _id = (widget.listing['id'] as num).toInt();
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final Map<String, TextEditingController> _fieldCtl = {};
  final Map<String, String> _fieldSel = {};
  List<api.Category> _cats = const [];
  api.Category? _cat;
  List<Map> _fields = const [];
  // شجرة المنطقة: مستوى لكل قايمة خيارات + المختار
  final List<List<Region>> _regionLevels = [];
  final List<int?> _regionSel = [];
  String? _cond; // null | new | used
  bool _neg = false;
  bool _anon = false;
  final List<_Img> _imgs = [];
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  String? _error;
  Map<String, dynamic> _origData = {};

  @override
  void initState() {
    super.initState();
    final l = widget.listing;
    _title.text = '${l['title'] ?? ''}';
    _desc.text = '${l['description'] ?? ''}';
    _cond = l['condition'] == null ? null : '${l['condition']}';
    _neg = l['negotiable'] == 1 || l['negotiable'] == true;
    _anon = l['anonymous'] == 1 || l['anonymous'] == true;
    try {
      final d = l['data'];
      _origData = d is String && d.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(d) as Map) : (d is Map ? Map<String, dynamic>.from(d) : {});
    } catch (_) {}
    for (final id in ((l['images'] as List?) ?? const [])) {
      final fid = (id as num).toInt();
      _imgs.add(_Img(fid, url: live.client.listingImageUrl(_id, fid)));
    }
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    for (final c in _fieldCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cats = (await live.client.categories()).where((c) => c.section == 'souq' && c.parentId != null).toList();
      final catId = (widget.listing['category_id'] as num?)?.toInt();
      _cats = cats;
      _cat = cats.where((c) => c.id == catId).firstOrNull ?? (cats.isNotEmpty ? cats.first : null);
      await _loadRegionChain();
      await _loadFields(keepValues: true);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = _err(e); });
    }
  }

  Future<void> _loadRegionChain() async {
    final api_ = RegionApi(live.client);
    final rid = (widget.listing['region_id'] as num?)?.toInt();
    // سلسلة المنطقة الحالية من تفاصيل الإعلان (root → … → المنطقة)
    var chain = <int>[];
    try {
      final d = await live.client.listingDetail(_id);
      chain = [for (final r in ((d['region'] as List?) ?? const [])) ((r as Map)['id'] as num).toInt()];
    } catch (_) {}
    if (chain.isEmpty && rid != null) chain = [rid];
    _regionLevels.clear();
    _regionSel.clear();
    _regionLevels.add(await api_.regions());
    for (var i = 0; i < chain.length; i++) {
      _regionSel.add(chain[i]);
      final kids = await api_.regions(parentId: chain[i]);
      if (kids.isEmpty) break;
      _regionLevels.add(kids);
    }
    if (_regionSel.length < _regionLevels.length) _regionSel.add(null);
  }

  Future<void> _pickRegion(int level, int? id) async {
    setState(() {
      _regionSel.length = level + 1;
      _regionSel[level] = id;
      _regionLevels.length = level + 1;
    });
    if (id == null) return;
    final kids = await RegionApi(live.client).regions(parentId: id);
    if (!mounted) return;
    if (kids.isNotEmpty) {
      setState(() {
        _regionLevels.add(kids);
        _regionSel.add(null);
      });
    }
  }

  int? get _regionId {
    for (var i = _regionSel.length - 1; i >= 0; i--) {
      if (_regionSel[i] != null) return _regionSel[i];
    }
    return null;
  }

  Future<void> _loadFields({bool keepValues = false}) async {
    final cat = _cat;
    if (cat == null) return;
    final f = await live.client.categoryFields(cat.id);
    final old = {for (final e in _fieldCtl.entries) e.key: e.value.text};
    final oldSel = Map<String, String>.from(_fieldSel);
    _fieldCtl.clear();
    _fieldSel.clear();
    for (final x in f) {
      final k = '${x['key']}';
      final init = keepValues ? _origData[k] : (old[k] ?? oldSel[k]);
      if (x['type'] == 'select') {
        if (init != null) _fieldSel[k] = '$init';
      } else {
        final v = init == null ? '' : (init is num && init == init.roundToDouble() ? '${init.round()}' : '$init');
        _fieldCtl[k] = TextEditingController(text: v);
      }
    }
    if (mounted) setState(() => _fields = f);
  }

  Future<void> _addImages() async {
    final remain = maxImages - _imgs.length;
    if (remain <= 0) return;
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1200);
    if (picked.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      for (final f in picked.take(remain)) {
        final bytes = await f.readAsBytes();
        final id = await live.client.uploadMarketImageBase64(base64Encode(bytes));
        _imgs.add(_Img(id, bytes: bytes));
      }
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e));
    }
    if (mounted) setState(() => _uploading = false);
  }

  Map<String, dynamic> _collectFields() {
    final out = <String, dynamic>{};
    for (final x in _fields) {
      final k = '${x['key']}';
      final v = x['type'] == 'select' ? (_fieldSel[k] ?? '') : (_fieldCtl[k]?.text.trim() ?? '');
      if (v.isNotEmpty) out[k] = v;
    }
    return out;
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    String? e;
    if (title.length < 3 || title.length > 120) {
      e = 'العنوان من 3 إلى 120 حرف';
    } else if (_desc.text.trim().length > 2000) {
      e = 'الوصف أقصاه 2000 حرف';
    } else if (_cat == null || _regionId == null) {
      e = 'اختار التصنيف والمنطقة';
    }
    for (final x in _fields) {
      if (e != null) break;
      final req = x['required'] == 1 || x['required'] == true;
      final k = '${x['key']}';
      final v = x['type'] == 'select' ? (_fieldSel[k] ?? '') : (_fieldCtl[k]?.text.trim() ?? '');
      if (req && v.isEmpty) e = trArgs('الحقل مطلوب: {0}', [x['label_ar']]);
    }
    if (e != null) {
      setState(() => _error = e);
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await live.client.listingEdit(_id, {
        'title': title,
        'description': _desc.text.trim(),
        'category_id': _cat!.id,
        'region_id': _regionId,
        'fields': _collectFields(),
        'condition': _cond,
        'negotiable': _neg,
        'anonymous': _anon,
        'image_file_ids': [for (final i in _imgs) i.fileId],
      });
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = _err(e); });
      return;
    }
    if (!mounted) return;
    showAppSnack(context, 'اتبعت التعديل للمراجعة — الإعلان رجع «قيد المراجعة» لحد ما الإدارة تراجعه', icon: Icons.check_circle_outlined);
    Navigator.of(context).pop(true);
  }

  Widget _label(String s) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(s, style: t(13, weight: FontWeight.w800)));

  Widget _imageTile(int i) {
    final im = _imgs[i];
    return SizedBox(
      width: 92,
      child: Column(children: [
        Stack(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: im.bytes != null
                ? SquareImage.memory(im.bytes!, width: 92, height: 92, )
                : SquareImage(image: netImage(im.url!, cacheWidth: 368), width: 92, height: 92, errorBuilder: (_, __, ___) => Container(width: 92, height: 92, color: AppColors.cream, child: const Icon(Icons.image_outlined))),
          ),
          PositionedDirectional(
            top: 2, end: 2,
            child: InkWell(
              key: Key('edl_img_rm_$i'),
              onTap: () => setState(() => _imgs.removeAt(i)),
              child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
            ),
          ),
        ]),
        if (i == 0)
          Text('★ رئيسية', key: const Key('edl_main_badge'), style: t(11, weight: FontWeight.w800, color: AppColors.orange))
        else
          InkWell(
            key: Key('edl_img_main_$i'),
            onTap: () => setState(() { final x = _imgs.removeAt(i); _imgs.insert(0, x); }),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('خليها رئيسية', style: t(11, color: AppColors.muted))),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        const PageHeader(title: 'تعديل الإعلان', subtitle: 'بعد الحفظ الإعلان بيرجع للمراجعة'),
        if (_loading)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          Container(
            key: const Key('edl_notice'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(12)),
            child: Text('أي تعديل بيرجّع الإعلان «قيد المراجعة» ومش هيظهر في السوق لحد ما الإدارة توافق عليه تاني.', style: t(12, weight: FontWeight.w700)),
          ),
          _label('العنوان'),
          TextField(key: const Key('edl_title'), controller: _title, maxLength: 120),
          _label('الوصف'),
          TextField(key: const Key('edl_desc'), controller: _desc, maxLines: 4, maxLength: 2000),
          _label('التصنيف'),
          DropdownButtonFormField<int>(
            key: const Key('edl_cat'),
            initialValue: _cat?.id,
            items: [for (final c in _cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
            onChanged: (v) async {
              _cat = _cats.firstWhere((c) => c.id == v);
              await _loadFields();
            },
          ),
          _label('المنطقة'),
          for (var i = 0; i < _regionLevels.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DropdownButtonFormField<int?>(
                key: Key('edl_region_$i'),
                initialValue: _regionSel.length > i ? _regionSel[i] : null,
                hint: Text(i == 0 ? 'اختار المنطقة' : 'اختار المنطقة الفرعية (اختياري)'),
                items: [for (final r in _regionLevels[i]) DropdownMenuItem<int?>(value: r.id, child: Text(r.name))],
                onChanged: (v) => _pickRegion(i, v),
              ),
            ),
          for (final x in _fields) ...[
            _label('${x['label_ar']}${x['required'] == 1 || x['required'] == true ? ' *' : ''}'),
            if (x['type'] == 'select')
              DropdownButtonFormField<String>(
                key: Key('edl_f_${x['key']}'),
                initialValue: _fieldSel['${x['key']}'],
                items: [
                  for (final o in (x['options'] is String ? (jsonDecode(x['options']) as List) : ((x['options'] as List?) ?? const [])))
                    DropdownMenuItem(value: '$o', child: Text('$o')),
                ],
                onChanged: (v) => setState(() => _fieldSel['${x['key']}'] = v ?? ''),
              )
            else
              TextField(
                key: Key('edl_f_${x['key']}'),
                controller: _fieldCtl['${x['key']}'],
                keyboardType: (x['type'] == 'number' || x['type'] == 'price') ? TextInputType.number : TextInputType.text,
              ),
          ],
          _label('حالة المنتج'),
          Wrap(spacing: 8, children: [
            for (final o in [(null, 'غير محدد'), ('new', 'جديد'), ('used', 'مستعمل')])
              ChoiceChip(
                key: Key('edl_cond_${o.$1 ?? 'none'}'),
                label: Text(o.$2),
                selected: _cond == o.$1,
                onSelected: (_) => setState(() => _cond = o.$1),
              ),
          ]),
          // SwitchListTile جوه كارت ليه لون من غير Material: فلاتر بيحذّر إن
          // خلفية الـListTile مش مرئية والحبر مش مضمون. بنلفّهم في Material شفاف.
          Material(
            type: MaterialType.transparency,
            child: Column(children: [
              SwitchListTile(key: Key('edl_neg'), contentPadding: EdgeInsets.zero, title: Text('قابل للتفاوض'), value: _neg, onChanged: (v) => setState(() => _neg = v)),
              SwitchListTile(key: Key('edl_anon'), contentPadding: EdgeInsets.zero, title: const Text('انشر باسم مجهول'), value: _anon, onChanged: (v) => setState(() => _anon = v)),
            ]),
          ),
          _label(trArgs('الصور ({0}/{1})', [_imgs.length, maxImages])),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.start, children: [
            for (var i = 0; i < _imgs.length; i++) _imageTile(i),
            if (_imgs.length < maxImages)
              InkWell(
                key: const Key('edl_add_image'),
                onTap: _uploading ? null : _addImages,
                child: Container(
                  width: 92, height: 92,
                  decoration: BoxDecoration(border: Border.all(color: AppColors.orange), borderRadius: BorderRadius.circular(10)),
                  child: _uploading ? const Center(child: CircularProgressIndicator()) : const Icon(Icons.add_photo_alternate_outlined, color: AppColors.orange),
                ),
              ),
          ]),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('edl_error'), style: t(12, weight: FontWeight.w800, color: AppColors.red))),
          const SizedBox(height: 16),
          OrangeButton(label: _saving ? 'بيتحفظ...' : 'احفظ وابعت للمراجعة', icon: Icons.check, onTap: _saving ? null : _save),
        ],
      ]),
    );
  }
}
