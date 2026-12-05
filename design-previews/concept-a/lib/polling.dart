import 'dart:async';

/// إيقاع قراءة متكيّف للشاشات اللايف — بدل Timer.periodic كل ثانية على طول.
///
/// - الأساس ثانيتين: أسرع من إن المستخدم يحس بتأخير، وأخف بكتير من ثانية.
/// - بيقف خالص لما مفيش حاجة لايف على الشاشة ([hasLive])، وبيرجع بـ[kick]
///   لما توصل بيانات جديدة من بوش أو من إجراء المستخدم.
/// - بعد 3 أخطاء متتالية بيبطّأ: 5 ثواني، وبعد الرابعة 15، وبيرجع للأساس
///   أول قراءة ناجحة.
class AdaptivePoller {
  AdaptivePoller({
    required this.tick,
    required this.hasLive,
    this.base = const Duration(seconds: 2),
    this.slow = const Duration(seconds: 5),
    this.slower = const Duration(seconds: 15),
  });

  /// القراءة نفسها؛ ترجع true لو نجحت.
  final Future<bool> Function() tick;

  /// فيه حاجة لايف على الشاشة؟ لو لأ، المؤقت بيقف.
  final bool Function() hasLive;

  final Duration base;

  /// الفاصل بعد 3 أخطاء متتالية، وبعد الرابعة.
  final Duration slow;
  final Duration slower;

  Timer? _t;
  int _errors = 0;
  bool _busy = false;
  bool _disposed = false;

  bool get running => _t != null;

  /// الفاصل الحالي حسب عدد الأخطاء المتتالية.
  Duration get delay {
    if (_errors >= 4) return slower;
    if (_errors == 3) return slow;
    return base;
  }

  /// عدد الأخطاء المتتالية الحالي (للتست).
  int get consecutiveErrors => _errors;

  void start() {
    if (_disposed) return;
    _errors = 0;
    _schedule(base);
  }

  /// فيه لايف جديد (بوش/إجراء) والمؤقت واقف: شغّله من جديد.
  void kick() {
    if (_disposed || _t != null) return;
    _schedule(base);
  }

  void pause() {
    _t?.cancel();
    _t = null;
  }

  void dispose() {
    _disposed = true;
    _t?.cancel();
    _t = null;
  }

  void _schedule(Duration d) {
    _t?.cancel();
    if (_disposed) return;
    _t = Timer(d, _fire);
  }

  Future<void> _fire() async {
    if (_disposed) return;
    _t = null;
    if (!hasLive()) return; // خلص كله: مفيش قراءة غير لما ييجي لايف جديد
    if (_busy) {
      _schedule(delay);
      return;
    }
    _busy = true;
    var ok = false;
    try {
      ok = await tick();
    } catch (_) {
      ok = false;
    }
    _busy = false;
    if (_disposed) return;
    _errors = ok ? 0 : _errors + 1;
    if (!hasLive()) return;
    _schedule(delay);
  }
}
