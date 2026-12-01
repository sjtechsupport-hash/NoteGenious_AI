import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_env.dart';
import 'core/services/hive_cache_service.dart';
import 'core/services/secure_local_storage.dart';
import 'core/services/supabase_client_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    final env = await AppEnv.load();
    await HiveCacheService.initialize();
    await Supabase.initialize(
      url: env.supabaseUrl,
      publishableKey: env.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureLocalStorage(),
      ),
    );

    runApp(
      ProviderScope(
        overrides: [
          appEnvProvider.overrideWithValue(env),
        ],
        child: const NoteGeniusApp(),
      ),
    );
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[Startup] Initialization failed: $e');
    }
    runApp(
      const StartupErrorApp(
        message: 'Unable to start NoteGenius AI. Please restart the app.',
      ),
    );
  }
}
