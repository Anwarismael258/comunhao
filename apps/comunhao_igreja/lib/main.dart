import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:comunhao_shared/comunhao_shared.dart';

import 'church_admin_app.dart';
import 'firebase_push_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeComunhaoSupabase();
  try {
    await initializeFirebasePush(appCode: 'church');
  } catch (error) {
    if (kDebugMode) {
      debugPrint('Comunhao church push startup skipped: ${error.runtimeType}');
    }
  }
  runApp(const ChurchAdminApp());
}
