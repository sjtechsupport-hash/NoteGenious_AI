import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Hardware-backed `LocalStorage` adapter for `supabase_flutter` using
/// `FlutterSecureStorage` (`EncryptedSharedPreferences` on Android).
///
/// Defensively catches keystore/decryption exceptions (e.g. `BadPaddingException`
/// after backup restore or OEM keystore reset), clears the corrupted entry, and
/// falls back cleanly so the user is prompted to sign in again instead of crashing.
class SecureLocalStorage extends LocalStorage {
  SecureLocalStorage({
    FlutterSecureStorage? storage,
    this.persistKey = supabasePersistSessionKey,
  }) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final String persistKey;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async {
    try {
      final value = await _storage.read(key: persistKey);
      return value != null && value.isNotEmpty;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SecureLocalStorage] Read failed during hasAccessToken: $e');
      }
      await _safeDelete();
      return false;
    }
  }

  @override
  Future<String?> accessToken() async {
    try {
      return await _storage.read(key: persistKey);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SecureLocalStorage] Read failed during accessToken: $e');
      }
      await _safeDelete();
      return null;
    }
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await _storage.write(key: persistKey, value: persistSessionString);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SecureLocalStorage] Write failed during persistSession: $e');
      }
      await _safeDelete();
    }
  }

  @override
  Future<void> removePersistedSession() => _safeDelete();

  Future<void> _safeDelete() async {
    try {
      await _storage.delete(key: persistKey);
    } catch (_) {}
  }
}
