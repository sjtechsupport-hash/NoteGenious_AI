import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/supabase_client_provider.dart';
import '../data/entitlement_service.dart';
import '../domain/quota_status.dart';

/// Holds the current [QuotaStatus], hydrating immediately from Hive
/// `entitlements_box` and reconciling with Supabase / RevenueCat.
class QuotaNotifier extends AsyncNotifier<QuotaStatus> {
  @override
  Future<QuotaStatus> build() async {
    final service = ref.watch(entitlementServiceProvider);
    final user = ref.watch(supabaseClientProvider).auth.currentUser;
    if (user == null) {
      return QuotaStatus.defaultFree();
    }

    final cached = service.readCachedQuota();
    try {
      await service.configureRevenueCatIfNeeded(userId: user.id);
      return await service.fetchAuthoritativeQuota();
    } catch (e) {
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<void> refreshQuota() async {
    final service = ref.read(entitlementServiceProvider);
    final previous = state.asData?.value ?? service.readCachedQuota();
    try {
      final fresh = await service.fetchAuthoritativeQuota();
      state = AsyncData(fresh);
    } catch (e, st) {
      if (previous != null) {
        state = AsyncData(previous);
      } else {
        state = AsyncError(e, st);
      }
    }
  }

  Future<QuotaStatus> syncSubscription({bool force = false}) async {
    final service = ref.read(entitlementServiceProvider);
    final synced = await service.syncSubscription(force: force);
    state = AsyncData(synced);
    return synced;
  }

  Future<QuotaStatus> restorePurchases() async {
    final service = ref.read(entitlementServiceProvider);
    final synced = await service.restorePurchases();
    state = AsyncData(synced);
    return synced;
  }

  void setQuota(QuotaStatus status) {
    state = AsyncData(status);
  }
}

final quotaNotifierProvider =
    AsyncNotifierProvider<QuotaNotifier, QuotaStatus>(QuotaNotifier.new);
