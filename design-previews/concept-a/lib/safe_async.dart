/// أدوات للمستقبِلات اللي بتفشل: قيمة بديلة بدل ما الاستثناء يوصل للشاشة.
library;

/// تنفيذ [f]، ولو فشل ترجّع [fallback] بنفس نوع الـFuture.
///
/// بديل `Future.catchError`: لو القيمة اللي الـhandler بيرجّعها مش من نوع
/// الـFuture، الـhandler نفسه بيرمي
/// `ArgumentError: The error handler of Future.catchError must return a value
/// of the future's type` بدل ما يرجّع البديل. ده اللي كان بيخلّي لوحة الصيدلية
/// كلها شاشة خطأ لما نداء واحد يفشل (11 ديسمبر 2026). الدالة دي بتفرض النوع
/// وقت الترجمة، فالعيب ده مستحيل يتكرر.
Future<T> orFallback<T>(Future<T> f, T fallback) async {
  try {
    return await f;
  } catch (_) {
    return fallback;
  }
}
