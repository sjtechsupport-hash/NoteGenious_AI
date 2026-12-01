import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/capture/data/note_creation_service.dart';

void main() {
  group('NoteCreationService.mapEdgeFunctionError', () {
    test('maps 403 quota_exceeded to quotaExceeded', () {
      final err = NoteCreationService.mapEdgeFunctionError(
        statusCode: 403,
        details: {
          'code': 'quota_exceeded',
          'error':
              "You've used all your free AI Credits. Upgrade to Pro for 300 credits/month.",
          'remaining_minutes': 0,
          'limit_minutes': 15,
        },
      );

      expect(err.kind, NoteCreationErrorKind.quotaExceeded);
      expect(err.statusCode, 403);
      expect(err.code, 'quota_exceeded');
      expect(err.message, contains('free AI Credits'));
    });

    test('maps 403 device_hash_required to quotaExceeded', () {
      final err = NoteCreationService.mapEdgeFunctionError(
        statusCode: 403,
        details: {'code': 'device_hash_required'},
      );

      expect(err.kind, NoteCreationErrorKind.quotaExceeded);
      expect(err.code, 'device_hash_required');
    });

    test('maps 429 to rateLimited', () {
      final err = NoteCreationService.mapEdgeFunctionError(
        statusCode: 429,
        details: {
          'error': 'AI rate limit reached. Please try again in a few moments.',
        },
      );

      expect(err.kind, NoteCreationErrorKind.rateLimited);
      expect(err.statusCode, 429);
      expect(err.retryAfterSeconds, 15);
    });

    test('maps 503 with retry_after to retryable', () {
      final err = NoteCreationService.mapEdgeFunctionError(
        statusCode: 503,
        details: {
          'error': 'Worker audio download memory slot busy.',
          'retry_after': 12,
        },
      );

      expect(err.kind, NoteCreationErrorKind.retryable);
      expect(err.statusCode, 503);
      expect(err.retryAfterSeconds, 12);
      expect(err.message, contains('12s'));
    });
  });
}
