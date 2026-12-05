import 'package:package_info_plus/package_info_plus.dart';

/// نسخة التطبيق المثبّتة على الجهاز.
class AppVersionInfo {
  /// versionName من الحزمة (مثال: 1.0.0).
  final String name;

  /// versionCode من الحزمة (مثال: 51).
  final String build;
  const AppVersionInfo(this.name, this.build);
}

/// النسخة الحقيقية من الحزمة نفسها (`PackageInfo`)، مش نص ثابت.
///
/// لو البلجن مش متاح (اختبار ويدجت، أو منصة مش مدعومة) بنرجع [kAppVersion]
/// اللي بيتزامن مع `version:` في pubspec، فالصفحة بتعرض رقم صحيح برضه.
Future<AppVersionInfo> readAppVersion() async {
  try {
    final i = await PackageInfo.fromPlatform();
    if (i.version.isNotEmpty) {
      return AppVersionInfo(i.version, i.buildNumber);
    }
  } catch (_) {
    // بنكمل على الثابت.
  }
  final p = kAppVersion.split('+');
  return AppVersionInfo(p.first, p.length > 1 ? p[1] : '');
}

/// نسخة التطبيق اللي بتظهر في تقرير الأخطاء.
///
/// لازم تتحدّث مع `version:` في pubspec.yaml (نفس الرقم اللي البيتدفع بيه
/// البيلد). صفحة «عن التطبيق» بتقرا النسخة الحقيقية من الحزمة، والثابت ده
/// بديل لو القراءة مش متاحة وكمان رقم النسخة في تقرير الأخطاء.
const String kAppVersion = '1.0.0+51';
