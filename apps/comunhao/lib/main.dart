import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:comunhao_shared/comunhao_shared.dart';

import 'app/app.dart';
import 'firebase_push_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeComunhaoSupabase();
  try {
    await initializeFirebasePush(appCode: 'members');
  } catch (error) {
    if (kDebugMode) {
      debugPrint('Comunhao push startup skipped: ${error.runtimeType}');
    }
  }

  runApp(const ChurchApp());
}
