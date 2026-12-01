import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/study/data/podcast_service.dart';
import 'package:note_genius_ai/features/study/domain/study_models.dart';

void main() {
  group('PodcastService', () {
    test('builds snake_case generate-podcast payload and omits Auto language',
        () {
      final autoPayload = PodcastService.buildGeneratePodcastPayload(
        noteId: 'note-1',
        language: 'Auto',
      );
      expect(autoPayload, {'note_id': 'note-1'});

      final langPayload = PodcastService.buildGeneratePodcastPayload(
        noteId: 'note-1',
        language: 'hi-Latn',
      );
      expect(langPayload, {'note_id': 'note-1', 'language': 'hi-Latn'});
    });

    test('parses cached and fresh generate-podcast responses', () {
      final cached = PodcastResult.fromJson({
        'note_id': 'n-1',
        'audio_url': 'https://example.com/p.wav',
        'script': 'Hello learners',
        'duration_seconds': 90,
        'cached': true,
      });
      expect(cached.cached, isTrue);
      expect(cached.durationSeconds, 90);
      expect(cached.quota, isNull);

      final fresh = PodcastResult.fromJson({
        'note_id': 'n-1',
        'audio_url': 'https://example.com/p2.wav',
        'script': 'Welcome back',
        'duration_seconds': 74,
        'cached': false,
        'quota': {
          'plan': 'pro',
          'tier': 'pro',
          'ai_minutes_used': 6,
          'limit_minutes': 300,
          'remaining_minutes': 294,
          'subscription_status': 'active',
        },
      });
      expect(fresh.cached, isFalse);
      expect(fresh.durationSeconds, 74);
      expect(fresh.quota, isNotNull);
      expect(fresh.quota!.remainingMinutes, 294);
    });

    test('maps 403 PRO_REQUIRED and 409 generation_in_progress', () {
      final proErr = PodcastService.mapError(
        statusCode: 403,
        details: {'code': 'PRO_REQUIRED', 'error': 'Pro subscription required'},
      );
      expect(proErr.kind, PodcastErrorKind.proRequired);

      final lockErr = PodcastService.mapError(
        statusCode: 409,
        details: {
          'code': 'generation_in_progress',
          'error': 'Podcast generation is already in progress.',
        },
      );
      expect(lockErr.kind, PodcastErrorKind.generationInProgress);
    });
  });
}
