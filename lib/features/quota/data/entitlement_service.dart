import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/device_id_service.dart';
import '../../../core/services/hive_cache_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../domain/quota_status.dart';

/// Manages RevenueCat SDK lifecycle, Hive `entitlements_box` caching,
/// `get_my_quota_status`, and `sync-subscription` Edge Function calls.
class EntitlementService {
  EntitlementService({
    required this.supabase,
    required this.deviceIdService,
    required this.env,
  });

  final SupabaseClient supabase;
  final DeviceIdService deviceIdService;
  final AppEnv env;

  bool _rcConfigured = false;
  String? _lastLoggedInUserId;

  /// Configures RevenueCat once on mobile Android and binds [userId] if signed in.
  Future<void> configureRevenueCatIfNeeded({String? userId}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      if (!_rcConfigured) {
        final alreadyConfigured = await Purchases.isConfigured;
        if (!alreadyConfigured) {
          final config = PurchasesConfiguration(env.revenueCatAndroidApiKey)
            ..appUserID = userId;
          await Purchases.configure(config);
        }
        _rcConfigured = true;
        _lastLoggedInUserId = userId;
      }

      if (userId != null &&
          userId.isNotEmpty &&
          userId != _lastLoggedInUserId) {
        await Purchases.logIn(userId);
        _lastLoggedInUserId = userId;
      }
    } catch (e) {
      debugPrint('[EntitlementService] RevenueCat configure/logIn skipped: $e');
    }
  }

  Future<void> logOutRevenueCat() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      if (await Purchases.isConfigured) {
        final isAnon = await Purchases.isAnonymous;
        if (!isAnon) {
          await Purchases.logOut();
        }
      }
      _lastLoggedInUserId = null;
    } catch (e) {
      debugPrint('[EntitlementService] RevenueCat logOut skipped: $e');
    }
  }

  /// Reads cached [QuotaStatus] from Hive `entitlements_box`.
  QuotaStatus? readCachedQuota() {
    try {
      final raw = HiveCacheService.entitlementsBox
          .get(AppConstants.cachedQuotaKey);
      if (raw is Map) {
        return QuotaStatus.tryParse(Map<String, dynamic>.from(raw));
      }
    } catch (e) {
      debugPrint('[EntitlementService] Failed reading cached quota: $e');
    }
    return null;
  }

  Future<void> writeCachedQuota(QuotaStatus status) async {
    try {
      await HiveCacheService.entitlementsBox
          .put(AppConstants.cachedQuotaKey, status.toJson());
    } catch (e) {
      debugPrint('[EntitlementService] Failed writing cached quota: $e');
    }
  }

  /// Calls `get_my_quota_status(p_device_hash)` and persists valid result.
  Future<QuotaStatus> fetchAuthoritativeQuota() async {
    final deviceHash = await deviceIdService.getDeviceHash();
    final response = await supabase.rpc(
      AppConstants.rpcGetMyQuotaStatus,
      params: <String, dynamic>{'p_device_hash': deviceHash},
    );

    if (response is! Map) {
      throw StateError('Unexpected response from get_my_quota_status');
    }

    final parsed = QuotaStatus.tryParse(
      Map<String, dynamic>.from(response),
      lastSyncedAt: DateTime.now().toUtc(),
    );
    if (parsed == null) {
      throw StateError('Malformed quota payload from get_my_quota_status');
    }

    await writeCachedQuota(parsed);
    return parsed;
  }

  /// Calls `sync-subscription` Edge Function with `device_hash` and `force`.
  /// Never overwrites valid Free credits with `0 / 15`; falls back to
  /// `get_my_quota_status(p_device_hash)` if `sync-subscription` omits `quota`.
  Future<QuotaStatus> syncSubscription({bool force = false}) async {
    final deviceHash = await deviceIdService.getDeviceHash();
    final previous = readCachedQuota();

    final FunctionResponse res;
    try {
      res = await supabase.functions.invoke(
        AppConstants.fnSyncSubscription,
        body: <String, dynamic>{
          'device_hash': deviceHash,
          'force': force,
        },
      );
    } on FunctionException {
      if (previous != null) return previous;
      return fetchAuthoritativeQuota();
    }

    if (res.status >= 400 || res.data is! Map) {
      // Fallback to authoritative RPC if sync-subscription is temporarily unavailable
      if (previous != null) return previous;
      return fetchAuthoritativeQuota();
    }

    final syncJson = Map<String, dynamic>.from(res.data as Map);
    final merged = QuotaStatus.mergeSyncResponse(
      syncJson: syncJson,
      previous: previous,
    );

    // If sync-subscription omitted `quota`, refresh authoritative numbers via RPC
    if (syncJson['quota'] == null) {
      try {
        return await fetchAuthoritativeQuota();
      } catch (_) {
        await writeCachedQuota(merged);
        return merged;
      }
    }

    await writeCachedQuota(merged);
    return merged;
  }

  Future<Offerings> getOfferings() async {
    await configureRevenueCatIfNeeded(
      userId: supabase.auth.currentUser?.id,
    );
    return Purchases.getOfferings();
  }

  Future<QuotaStatus> purchasePackage(Package package) async {
    await configureRevenueCatIfNeeded(
      userId: supabase.auth.currentUser?.id,
    );
    await Purchases.purchase(PurchaseParams.package(package));
    return syncSubscription(force: true);
  }

  Future<QuotaStatus> restorePurchases() async {
    await configureRevenueCatIfNeeded(
      userId: supabase.auth.currentUser?.id,
    );
    await Purchases.restorePurchases();
    return syncSubscription(force: true);
  }
}

final entitlementServiceProvider = Provider<EntitlementService>((ref) {
  return EntitlementService(
    supabase: ref.watch(supabaseClientProvider),
    deviceIdService: ref.watch(deviceIdServiceProvider),
    env: ref.watch(appEnvProvider),
  );
});
