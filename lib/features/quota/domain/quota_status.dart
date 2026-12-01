import '../../../core/constants/app_constants.dart';

/// Authoritative user quota & subscription state returned by
/// `get_my_quota_status` or `sync-subscription`.
class QuotaStatus {
  const QuotaStatus({
    required this.plan,
    required this.tier,
    required this.aiMinutesUsed,
    required this.limitMinutes,
    required this.remainingMinutes,
    required this.subscriptionStatus,
    this.resetAt,
    this.lastSyncedAt,
  });

  final String plan; // 'free' | 'pro'
  final String tier; // 'free' | 'pro'
  final int aiMinutesUsed;
  final int limitMinutes;
  final int remainingMinutes;
  final String subscriptionStatus;
  final DateTime? resetAt;
  final DateTime? lastSyncedAt;

  bool get isPro => plan == 'pro' || tier == 'pro';

  double get usageRatio {
    if (limitMinutes <= 0) return 0;
    return (aiMinutesUsed / limitMinutes).clamp(0.0, 1.0);
  }

  /// Parses a full quota payload from `get_my_quota_status` or
  /// `sync-subscription.quota`. Returns `null` if numeric quota fields are
  /// missing or mathematically inconsistent (e.g. 0 used AND 0 remaining out of 15)
  /// so a partial payload never overwrites valid Free credits with `0 / 15`.
  static QuotaStatus? tryParse(
    Map<String, dynamic> json, {
    DateTime? lastSyncedAt,
  }) {
    final rawPlan = (json['plan'] ?? json['tier'] ?? 'free')
        .toString()
        .trim()
        .toLowerCase();
    final isPro = rawPlan == 'pro';
    final normalizedPlan = isPro ? 'pro' : 'free';
    final defaultLimit = isPro
        ? AppConstants.proCreditLimit
        : AppConstants.freeCreditLimit;

    final parsedLimit = (json['limit_minutes'] as num?)?.toInt();
    final limit =
        (parsedLimit != null && parsedLimit > 0) ? parsedLimit : defaultLimit;

    final rawUsed = (json['ai_minutes_used'] as num?)?.toInt();
    final rawRemaining = (json['remaining_minutes'] as num?)?.toInt() ??
        (json['minutes_left'] as num?)?.toInt();

    if (rawUsed == null && rawRemaining == null) {
      return null;
    }

    final used = (rawUsed ?? (limit - rawRemaining!)).clamp(0, limit);
    final remaining = (rawRemaining ?? (limit - used)).clamp(0, limit);

    // Consistency check: if 0 credits were used on a non-zero limit, remaining
    // cannot be 0. Rejects malformed/fallback `0 / 15` payloads.
    if (used == 0 && remaining == 0 && limit > 0) {
      return null;
    }

    final rawResetAt = json['reset_at'];
    DateTime? resetAt;
    if (rawResetAt is String && rawResetAt.trim().isNotEmpty) {
      resetAt = DateTime.tryParse(rawResetAt);
    }

    final subStatus = (json['subscription_status'] ?? 'inactive')
        .toString()
        .trim()
        .toLowerCase();

    return QuotaStatus(
      plan: normalizedPlan,
      tier: normalizedPlan,
      aiMinutesUsed: used,
      limitMinutes: limit,
      remainingMinutes: remaining,
      subscriptionStatus: subStatus.isEmpty ? 'inactive' : subStatus,
      resetAt: resetAt,
      lastSyncedAt: lastSyncedAt ??
          (json['last_synced_at'] is String
              ? DateTime.tryParse(json['last_synced_at'] as String)
              : null),
    );
  }

  /// Safely merges a `sync-subscription` response onto an existing [previous]
  /// state without ever clobbering valid Free-tier credits (`X / 15`) with `0 / 15`.
  static QuotaStatus mergeSyncResponse({
    required Map<String, dynamic> syncJson,
    QuotaStatus? previous,
    DateTime? now,
  }) {
    final syncedAt = now ?? DateTime.now().toUtc();
    final rawQuota = syncJson['quota'];
    if (rawQuota is Map) {
      final parsedQuota = QuotaStatus.tryParse(
        Map<String, dynamic>.from(rawQuota),
        lastSyncedAt: syncedAt,
      );
      if (parsedQuota != null) {
        // Extra anti-regression guard: if previous Free state had remaining
        // credits (>0) and incoming says 0 remaining while used == 0, keep previous.
        if (previous != null &&
            !previous.isPro &&
            !parsedQuota.isPro &&
            previous.remainingMinutes > 0 &&
            parsedQuota.remainingMinutes == 0 &&
            parsedQuota.aiMinutesUsed == 0) {
          return previous.copyWith(lastSyncedAt: syncedAt);
        }
        return parsedQuota;
      }
    }

    // Backend intentionally omits `quota` when Free user had no valid device_hash
    // or when partial sync occurred: update plan/status while preserving numbers.
    final rawPlan =
        (syncJson['plan'] ?? previous?.plan ?? 'free').toString().toLowerCase();
    final isPro = rawPlan == 'pro';
    final status =
        (syncJson['subscription_status'] ?? previous?.subscriptionStatus ?? 'inactive')
            .toString()
            .toLowerCase();

    if (previous != null && previous.isPro == isPro) {
      return previous.copyWith(
        subscriptionStatus: status,
        lastSyncedAt: syncedAt,
      );
    }

    final limit =
        isPro ? AppConstants.proCreditLimit : AppConstants.freeCreditLimit;
    return QuotaStatus(
      plan: isPro ? 'pro' : 'free',
      tier: isPro ? 'pro' : 'free',
      aiMinutesUsed: 0,
      limitMinutes: limit,
      remainingMinutes: limit,
      subscriptionStatus: status,
      lastSyncedAt: syncedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'plan': plan,
        'tier': tier,
        'ai_minutes_used': aiMinutesUsed,
        'limit_minutes': limitMinutes,
        'remaining_minutes': remainingMinutes,
        'minutes_left': remainingMinutes,
        'subscription_status': subscriptionStatus,
        'reset_at': resetAt?.toUtc().toIso8601String(),
        'last_synced_at': lastSyncedAt?.toUtc().toIso8601String(),
      };

  QuotaStatus copyWith({
    String? plan,
    String? tier,
    int? aiMinutesUsed,
    int? limitMinutes,
    int? remainingMinutes,
    String? subscriptionStatus,
    DateTime? resetAt,
    DateTime? lastSyncedAt,
  }) {
    return QuotaStatus(
      plan: plan ?? this.plan,
      tier: tier ?? this.tier,
      aiMinutesUsed: aiMinutesUsed ?? this.aiMinutesUsed,
      limitMinutes: limitMinutes ?? this.limitMinutes,
      remainingMinutes: remainingMinutes ?? this.remainingMinutes,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      resetAt: resetAt ?? this.resetAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  factory QuotaStatus.defaultFree() => const QuotaStatus(
        plan: 'free',
        tier: 'free',
        aiMinutesUsed: 0,
        limitMinutes: AppConstants.freeCreditLimit,
        remainingMinutes: AppConstants.freeCreditLimit,
        subscriptionStatus: 'inactive',
      );
}
