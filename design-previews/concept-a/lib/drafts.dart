import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// مسودات محلية للنصوص اللي العميل بيكتبها (إعلان/طلب/روشتة): بتتحفظ على
/// الجهاز أول بأول، وبترجع لو رجع للشاشة أو قفل التطبيق قبل الإرسال،
/// وبتتمسح بعد إرسال ناجح.
class Draft {
  static const _prefix = 'draft_';

  static Future<void> set(String key, String value) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (value.trim().isEmpty) {
        await p.remove('$_prefix$key');
      } else {
        await p.setString('$_prefix$key', value);
      }
    } catch (_) {}
  }

  static Future<String> get(String key) async {
    try {
      return (await SharedPreferences.getInstance())
              .getString('$_prefix$key') ??
          '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> clear(Iterable<String> keys) async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final k in keys) {
        await p.remove('$_prefix$k');
      }
    } catch (_) {}
  }

  /// بيربط كونترولر بمسودة: بيملا النص المحفوظ (لو الخانة فاضية) وبعد كده
  /// بيحفظ أي تغيير.
  static void bind(String key, TextEditingController ctl) {
    get(key).then((saved) {
      if (saved.isNotEmpty && ctl.text.isEmpty) {
        ctl.text = saved;
        ctl.selection = TextSelection.collapsed(offset: saved.length);
      }
    });
    ctl.addListener(() => set(key, ctl.text));
  }
}
