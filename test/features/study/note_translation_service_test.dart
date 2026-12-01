import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';
import 'package:note_genius_ai/features/study/data/note_translation_service.dart';
import 'package:note_genius_ai/features/study/domain/study_models.dart';

void main() {
  NoteModel buildSampleNote() {
    return NoteModel.fromJson({
      'id': 'n-1',
      'user_id': 'u-1',
      'title': 'Original Title',
      'raw_transcript': 'Original verbatim transcript',
      'original_language_code': 'en',
      'target_language': 'English',
      'summary_markdown': 'Original summary',
      'cheat_sheet_markdown': 'Original cheat sheet',
      'key_takeaways': ['Takeaway 1'],
      'action_items': [
        {
          'id': 'a-1',
          'text': 'Original task',
          'assignee': 'Sam',
          'due_date': 'Mon',
          'completed': true,
        }
      ],
      'flashcards': [
        {'id': 'f-1', 'front': 'Original Q', 'back': 'Original A'}
      ],
      'quiz_questions': [
        {
          'id': 'q-1',
          'question': 'Original Quiz?',
          'options': ['A', 'B', 'C', 'D'],
          'correct_option_index': 2,
          'explanation': 'Because C',
        }
      ],
      'translations': {
        'hi-Latn': {
          'target_language': 'hi-Latn',
          'title': 'Hinglish Title',
          'summary_markdown': 'Hinglish summary',
          'cheat_sheet_markdown': 'Hinglish cheat sheet',
          'key_takeaways': ['Hinglish takeaway'],
          'action_items': [
            {
              'id': 'a-1',
              'text': 'Hinglish task',
              'assignee': 'Sam',
              'due_date': 'Mon',
            }
          ],
          'flashcards': [
            {'id': 'f-1', 'front': 'Hinglish Q', 'back': 'Hinglish A'}
          ],
          'quiz_questions': [
            {
              'id': 'q-1',
              'question': 'Hinglish Quiz?',
              'options': ['A1', 'B1', 'C1', 'D1'],
              'correct_option_index': 2,
              'explanation': 'Kyunki C1',
            }
          ],
          'translated_at': '2026-12-01T10:00:00Z',
        }
      },
      'source_type': 'audio',
      'status': 'ready',
    });
  }

  group('NoteTranslationService & ResolvedStudyView', () {
    test('finds cached translation case-insensitively and overlays view preserving completed flag',
        () {
      final note = buildSampleNote();

      final cached =
          NoteTranslationService.findCachedTranslation(note, 'HI-LATN');
      expect(cached, isNotNull);
      expect(cached!.title, 'Hinglish Title');

      final view = ResolvedStudyView.fromNote(note, activeLangCode: 'hi-Latn');
      expect(view.isTranslated, isTrue);
      expect(view.title, 'Hinglish Title');
      expect(view.summaryMarkdown, 'Hinglish summary');
      expect(view.actionItems.first.text, 'Hinglish task');
      expect(view.actionItems.first.completed, isTrue);
      expect(view.rawTranscript, 'Original verbatim transcript');

      final originalView = ResolvedStudyView.fromNote(note, activeLangCode: null);
      expect(originalView.isTranslated, isFalse);
      expect(originalView.title, 'Original Title');
    });

    test('maps 403 translation_limit_reached to limitReached', () {
      final err = NoteTranslationService.mapError(
        statusCode: 403,
        details: {
          'code': 'translation_limit_reached',
          'error':
              'Free plan supports up to 3 translated languages per note.',
        },
      );

      expect(err.kind, TranslationErrorKind.limitReached);
      expect(err.statusCode, 403);
      expect(err.code, 'translation_limit_reached');
    });
  });
}
