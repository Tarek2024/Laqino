import 'i18n.dart';
import 'live.dart';
import 'push.dart';
import 'screens/login.dart';
import 'theme.dart';
import 'ui.dart';

/// لون رسالة «لازم تسجيل دخول»: أزرق واضح (قرار المالك 8 ديسمبر 2026)، مش
/// لون التنبيه العادي (navy) — الرسالة دعوة للدخول مش رسالة خطأ.
const Color kLoginBlue = Color(0xFF1E6FD9);

/// RootShell بيربط النداء ده: بعد نجاح الدخول من الشاشة اللي فتحها
/// [openLoginScreen] التطبيق يدخل على التابات على طول من غير ما يرجع
/// لشاشة الدخول الأولى.
VoidCallback? onGuestLoginSucceeded;

/// فتح شاشة الدخول من أي مكان (زرار «تصفح كضيف» في شاشة الدخول، أو الضغط على
/// رسالة «لازم تسجيل دخول» جوه التطبيق).
Future<void> openLoginScreen({BuildContext? context}) async {
  // الجذر الأساسي هو مفتاح التطبيق (الضغط على الرسالة من أي شاشة)، ومعاه
  // رجوع لملّاح الشاشة الحالية عشان الشاشات اللي بتشتغل في شجرة اختبار/متصفح
  // بدون المفتاح العام تفضل شغالة.
  final nav = Push.navigatorKey.currentState ??
      (context == null ? null : Navigator.maybeOf(context));
  if (nav == null) return;
  await nav.push(MaterialPageRoute(
    builder: (_) => LoginScreen(
      onLogin: () {
        nav.pop();
        onGuestLoginSucceeded?.call();
      },
      onGuest: () => nav.pop(),
    ),
  ));
}

/// رسالة زرقاء: «لازم تسجيل دخول». الضغط عليها بيفتح شاشة الدخول مباشرة.
/// [action] اسم الفعل اللي الزائر حاول يعمله (طلب/روشتة/إعلان...).
void showLoginRequired(BuildContext context, {String action = ''}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  void go() {
    messenger.hideCurrentSnackBar();
    openLoginScreen(context: context);
  }

  messenger.showSnackBar(SnackBar(
    key: const Key('guest_login_prompt'),
    backgroundColor: kLoginBlue,
    behavior: SnackBarBehavior.floating,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 100),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    duration: const Duration(seconds: 8),
    content: InkWell(
      key: const Key('guest_login_prompt_tap'),
      onTap: go,
      child: Row(
        children: [
          const Icon(Icons.lock_outline, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              action.isEmpty
                  ? tr('لازم تسجيل دخول')
                  : trArgs('لازم تسجيل دخول — {0}', [action]),
              style: t(13, weight: FontWeight.w800, color: Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          Text(tr('دخول'),
              style: t(13, weight: FontWeight.w900, color: Colors.white)),
          const Icon(Icons.chevron_left, color: Colors.white, size: 18),
        ],
      ),
    ),
  ));
}

/// بوابة فعل في وضع الزائر: true = مسجّل دخول والفعل يكمل، false = الزائر
/// شاف رسالة الدخول الزرقاء (والضغط عليها بيفتح شاشة الدخول).
bool requireLogin(BuildContext context, {String action = ''}) {
  if (live.active) return true;
  showLoginRequired(context, action: action);
  return false;
}
