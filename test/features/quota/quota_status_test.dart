import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/quota/domain/quota_status.dart';

void main() {
  group('QuotaStatus', () {
    test('parses valid Free 15-credit response from get_my_quota_status', () {
      final status = QuotaStatus.tryParse({
        'plan': 'free',
        'tier': 'free',
        'ai_minutes_used': 4,
        'limit_minutes': 15,
        'remaining_minutes': 11,
        'minutes_left': 11,
        'reset_at': null,
        'subscription_status': 'inactive',
      });

      expect(status, isNotNull);
      expect(status!.isPro, isFalse);
      expect(status.aiMinutesUsed, 4);
      expect(status.limitMinutes, 15);
      expect(status.remainingMinutes, 11);
      expect(status.resetAt, isNull);
    });

    test('parses valid Pro 300-credit response from get_my_quota_status', () {
      final status = QuotaStatus.tryParse({
        'plan': 'pro',
        'tier': 'pro',
        'ai_minutes_used': 42,
        'limit_minutes': 300,
        'remaining_minutes': 258,
        'minutes_left': 258,
        'reset_at': '2026-12-31T00:00:00.000Z',
        'subscription_status': 'active',
      });

      expect(status, isNotNull);
      expect(status!.isPro, isTrue);
      expect(status.aiMinutesUsed, 42);
      expect(status.limitMinutes, 300);
      expect(status.remainingMinutes, 258);
      expect(status.subscriptionStatus, 'active');
      expect(status.resetAt, isNotNull);
    });

    test('rejects malformed 0 used / 0 remaining out of 15 payload', () {
      final malformed = QuotaStatus.tryParse({
        'plan': 'free',
        'ai_minutes_used': 0,
        'limit_minutes': 15,
        'remaining_minutes': 0,
      });

      expect(malformed, isNull);
    });

    test('mergeSyncResponse preserves valid Free 11/15 credits when sync omits quota',
        () {
      const previous = QuotaStatus(
        plan: 'free',
        tier: 'free',
        aiMinutesUsed: 4,
        limitMinutes: 15,
        remainingMinutes: 11,
        subscriptionStatus: 'inactive',
      );

      final merged = QuotaStatus.mergeSyncResponse(
        previous: previous,
        syncJson: {
          'synced': true,
          'plan': 'free',
          'subscription_status': 'inactive',
          'quota': null,
        },
      );

      expect(merged.isPro, isFalse);
      expect(merged.remainingMinutes, 11);
      expect(merged.aiMinutesUsed, 4);
      expect(merged.limitMinutes, 15);
    });

    test('mergeSyncResponse refuses to clobber 15/15 Free credits with corrupt 0/15',
        () {
      const previous = QuotaStatus(
        plan: 'free',
        tier: 'free',
        aiMinutesUsed: 0,
        limitMinutes: 15,
        remainingMinutes: 15,
        subscriptionStatus: 'inactive',
      );

      final merged = QuotaStatus.mergeSyncResponse(
        previous: previous,
        syncJson: {
          'synced': true,
          'plan': 'free',
          'subscription_status': 'inactive',
          'quota': {
            'plan': 'free',
            'ai_minutes_used': 0,
            'limit_minutes': 15,
            'remaining_minutes': 0,
          },
        },
      );

      expect(merged.remainingMinutes, 15);
      expect(merged.limitMinutes, 15);
    });

    test('mergeSyncResponse allows genuine exhausted Free 0/15 when used == 15',
        () {
      const previous = QuotaStatus(
        plan: 'free',
        tier: 'free',
        aiMinutesUsed: 12,
        limitMinutes: 15,
        remainingMinutes: 3,
        subscriptionStatus: 'inactive',
      );

      final merged = QuotaStatus.mergeSyncResponse(
        previous: previous,
        syncJson: {
          'synced': true,
          'plan': 'free',
          'subscription_status': 'inactive',
          'quota': {
            'plan': 'free',
            'ai_minutes_used': 15,
            'limit_minutes': 15,
            'remaining_minutes': 0,
            'subscription_status': 'inactive',
          },
        },
      );

      expect(merged.aiMinutesUsed, 15);
      expect(merged.remainingMinutes, 0);
    });
  });
}
