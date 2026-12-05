// Connected check: the bell counter comes from GET /api/notifications/count.
//   API_URL=http://127.0.0.1:8099 flutter test test/notif_count_test.dart
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  test('عدّاد الجرس من السيرفر وبيصفّر بعد قراءة الكل', () async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final c = api.LaqinoApi(base: url);
    await c.login('01199200001', 'password1');
    live.client = c;
    live.active = true;
    live.userPhone = '01199200001';
    final server = await c.notificationsUnread();
    await live.refreshNotifCount();
    print('server unread=$server app=${live.notifUnread.value}');
    expect(live.notifUnread.value, server);
    await c.markNotificationsRead(all: true);
    await live.refreshNotifCount();
    expect(live.notifUnread.value, 0);
  });
}
