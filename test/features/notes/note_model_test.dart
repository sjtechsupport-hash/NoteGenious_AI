import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';

void main() {
  group('NoteModel', () {
    test('deserializes full ready note with visuals, flashcards, quiz, and translations',
        () {
      final note = NoteModel.fromJson({
        'id': '11111111-1111-1111-1111-111111111111',
        'user_id': '22222222-2222-2222-2222-222222222222',
        'title': 'Thermodynamics Lecture 1',
        'raw_transcript': 'First law of thermodynamics...',
        'original_language_code': 'en',
        'target_language': 'English',
        'summary_markdown': '## Overview\nEnergy is conserved.',
        'cheat_sheet_markdown': 'dU = dQ - dW',
        'visual_elements_json': jsonEncode([
          {
            'type': 'equation',
            'payload': r'\Delta U = Q - W',
            'caption': 'First Law',
            'orderIndex': 0,
          },
        ]),
        'key_takeaways': ['Energy cannot be created or destroyed.'],
        'action_items': [
          {
            'id': 'act-1',
            'text': 'Solve problem set 2',
            'assignee': 'Alex',
            'due_date': 'Friday',
          },
        ],
        'flashcards': [
          {
            'id': 'fc-1',
            'front': 'State the first law',
            'back': 'Delta U = Q - W',
          },
        ],
        'quiz_questions': [
          {
            'id': 'q-1',
            'question': 'What is conserved?',
            'options': ['Energy', 'Entropy', 'Heat', 'Pressure'],
            'correct_option_index': 0,
            'explanation': 'Energy is conserved in an isolated system.',
          },
        ],
        'translations': {
          'hi-Latn': {
            'target_language': 'hi-Latn',
            'title': 'Thermodynamics Lecture 1 (Hinglish)',
            'summary_markdown': 'Energy hamesha conserved rehti hai.',
            'key_takeaways': ['Energy create ya destroy nahi ho sakti.'],
            'action_items': [],
            'flashcards': [],
            'quiz_questions': [],
            'translated_at': '2026-12-01T00:00:00Z',
          },
        },
        'duration_seconds': 185,
        'created_at': '2026-12-01T09:00:00Z',
        'updated_at': '2026-12-01T09:05:00Z',
        'source_type': 'audio',
        'audio_path': '22222222-2222-2222-2222-222222222222/note.m4a',
        'status': 'ready',
        'error_message': null,
      });

      expect(note.sourceType, NoteSourceType.audio);
      expect(note.status, NoteStatus.ready);
      expect(note.storageBucket, 'audio');
      expect(note.visualElements.length, 1);
      expect(note.visualElements.first.type, 'equation');
      expect(note.actionItems.first.assignee, 'Alex');
      expect(note.flashcards.first.front, 'State the first law');
      expect(note.quizQuestions.first.correctOptionIndex, 0);
      expect(note.translations.containsKey('hi-Latn'), isTrue);
    });

    test('parses all source_type and status variants cleanly', () {
      for (final type in NoteSourceType.values) {
        for (final status in NoteStatus.values) {
          final note = NoteModel.fromJson({
            'id': 'id-${type.name}-${status.name}',
            'user_id': 'u-1',
            'title': 'Sample',
            'raw_transcript': '',
            'original_language_code': 'auto',
            'target_language': 'Auto',
            'source_type': type.name,
            'status': status.name,
            'source_storage_path':
                (type == NoteSourceType.pdf || type == NoteSourceType.image)
                    ? 'u-1/file.${type == NoteSourceType.pdf ? 'pdf' : 'png'}'
                    : null,
            'audio_path': type == NoteSourceType.audio ? 'u-1/rec.m4a' : null,
          });

          expect(note.sourceType, type);
          expect(note.status, status);
        }
      }
    });
  });
}
