import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'app.dart';
import 'session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(AdminApp(
    store: PrefsSessionStore(prefs),
    apiFactory: (token) => HttpAdminApi(token: token),
  ));
}
