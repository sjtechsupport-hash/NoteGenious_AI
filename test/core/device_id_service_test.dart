import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/core/constants/app_constants.dart';
import 'package:note_genius_ai/core/services/device_id_service.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }
}

void main() {
  group('DeviceIdService', () {
    test('derives deterministic 64-char lowercase hex SHA-256 from ANDROID_ID and persists it',
        () async {
      final store = _InMemorySecureStore();
      var fetcherCalls = 0;

      final service = DeviceIdService(
        store: store,
        androidIdFetcher: () async {
          fetcherCalls++;
          return 'a1b2c3d4e5f60718';
        },
      );

      final first = await service.getDeviceHash();
      expect(DeviceIdService.isValidDeviceHash(first), isTrue);
      expect(first.length, 64);
      expect(first, first.toLowerCase());
      expect(
        first,
        DeviceIdService.hashIdentifier('a1b2c3d4e5f60718'),
      );
      expect(store.data[AppConstants.deviceHashStorageKey], first);
      expect(fetcherCalls, 1);

      // New service instance reads directly from secure storage without re-fetching
      final secondService = DeviceIdService(
        store: store,
        androidIdFetcher: () async {
          fetcherCalls++;
          return 'different-id';
        },
      );
      final second = await secondService.getDeviceHash();
      expect(second, first);
      expect(fetcherCalls, 1);
    });

    test('falls back to valid 64-char lowercase hex when ANDROID_ID is unavailable',
        () async {
      final store = _InMemorySecureStore();
      final service = DeviceIdService(
        store: store,
        androidIdFetcher: () async => null,
      );

      final hash = await service.getDeviceHash();
      expect(DeviceIdService.isValidDeviceHash(hash), isTrue);
      expect(store.data[AppConstants.deviceHashStorageKey], hash);
    });

    test('rejects invalid cached hashes and regenerates a valid 64-char hex hash',
        () async {
      final store = _InMemorySecureStore()
        ..data[AppConstants.deviceHashStorageKey] = 'NOT-A-VALID-HEX-HASH';

      final service = DeviceIdService(
        store: store,
        androidIdFetcher: () async => 'valid-android-id-123',
      );

      final hash = await service.getDeviceHash();
      expect(DeviceIdService.isValidDeviceHash(hash), isTrue);
      expect(store.data[AppConstants.deviceHashStorageKey], hash);
    });
  });
}
