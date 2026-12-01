import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Validated environment configuration loaded from `.env`.
class AppEnv {
  const AppEnv({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.googleWebClientId,
    required this.revenueCatAndroidApiKey,
  });

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String googleWebClientId;
  final String revenueCatAndroidApiKey;

  static const List<String> requiredKeys = [
    'SUPABASE_URL',
    'SUPABASE_ANON_KEY',
    'GOOGLE_WEB_CLIENT_ID',
    'REVENUECAT_ANDROID_API_KEY',
  ];

  /// Loads `.env` and validates that all required keys are present and non-empty.
  static Future<AppEnv> load() async {
    await dotenv.load(fileName: '.env');

    final missing = <String>[];
    for (final key in requiredKeys) {
      final val = dotenv.maybeGet(key)?.trim() ?? '';
      if (val.isEmpty) {
        missing.add(key);
      }
    }

    if (missing.isNotEmpty) {
      throw EnvConfigException(
        'Missing required environment variables in .env: ${missing.join(', ')}',
      );
    }

    return AppEnv(
      supabaseUrl: dotenv.get('SUPABASE_URL').trim(),
      supabaseAnonKey: dotenv.get('SUPABASE_ANON_KEY').trim(),
      googleWebClientId: dotenv.get('GOOGLE_WEB_CLIENT_ID').trim(),
      revenueCatAndroidApiKey: dotenv.get('REVENUECAT_ANDROID_API_KEY').trim(),
    );
  }
}

class EnvConfigException implements Exception {
  const EnvConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}
