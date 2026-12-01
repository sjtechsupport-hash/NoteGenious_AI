import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';

/// Abstraction over secure key-value persistence for testability.
abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

typedef AndroidIdFetcher = Future<String?> Function();

/// Derives and caches a deterministic 64-character lowercase hex SHA-256
/// device hash under `notegenius_device_hash_v1` in secure storage.
class DeviceIdService {
  DeviceIdService({
    SecureKeyValueStore? store,
    AndroidIdFetcher? androidIdFetcher,
    Uuid? uuid,
  })  : _store = store ?? FlutterSecureKeyValueStore(),
        _androidIdFetcher = androidIdFetcher ?? _defaultAndroidIdFetcher,
        _uuid = uuid ?? const Uuid();

  final SecureKeyValueStore _store;
  final AndroidIdFetcher _androidIdFetcher;
  final Uuid _uuid;

  static final RegExp validHashRegex = RegExp(r'^[0-9a-f]{64}$');
  String? _memoryCache;

  static Future<String?> _defaultAndroidIdFetcher() async {
    const channel = MethodChannel(AppConstants.deviceMethodChannel);
    try {
      final raw = await channel.invokeMethod<String>('getAndroidId');
      return raw?.trim();
    } catch (_) {
      return null;
    }
  }

  /// Validates that [hash] is an exact 64-character lowercase hex string.
  static bool isValidDeviceHash(String? hash) {
    if (hash == null) return false;
    return validHashRegex.hasMatch(hash);
  }

  /// Computes a 64-character lowercase hex SHA-256 digest of [rawIdentifier].
  static String hashIdentifier(String rawIdentifier) {
    final normalized = rawIdentifier.trim();
    final digest = sha256.convert(utf8.encode(normalized));
    return digest.toString().toLowerCase();
  }

  /// Returns the persisted 64-char lowercase hex device hash, generating and
  /// persisting it from `ANDROID_ID` (or secure random fallback) if absent.
  Future<String> getDeviceHash() async {
    if (isValidDeviceHash(_memoryCache)) {
      return _memoryCache!;
    }

    final existing = (await _store.read(AppConstants.deviceHashStorageKey))
        ?.trim()
        .toLowerCase();
    if (isValidDeviceHash(existing)) {
      _memoryCache = existing;
      return existing!;
    }

    final androidId = (await _androidIdFetcher())?.trim();
    final rawSeed =
        (androidId != null && androidId.isNotEmpty) ? androidId : _uuid.v4();
    final computed = hashIdentifier(rawSeed);

    if (!isValidDeviceHash(computed)) {
      throw StateError('Generated device hash failed 64-char hex validation.');
    }

    await _store.write(AppConstants.deviceHashStorageKey, computed);
    _memoryCache = computed;
    return computed;
  }
}

final deviceIdServiceProvider = Provider<DeviceIdService>((ref) {
  return DeviceIdService();
});
