import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';
import 'package:note_genius_ai/features/study/data/note_pdf_exporter.dart';
import 'package:note_genius_ai/features/study/domain/study_models.dart';

void main() {
  group('Defensive study field parsing & PDF export', () {
    test('handles malformed visual_elements_json and empty study lists safely',
        () {
      final malformed = NoteModel.fromJson({
        'id': 'n-bad',
        'user_id': 'u-1',
        'title': 'Malformed Visuals',
        'raw_transcript': '',
        'original_language_code': 'en',
        'target_language': 'English',
        'visual_elements_json': '{not valid json',
        'flashcards': null,
        'quiz_questions': [
          {
            'id': 'q1',
            'question': 'Test?',
            'options': [],
            'correct_option_index': 5,
            'explanation': 'None',
          }
        ],
        'source_type': 'text',
        'status': 'ready',
      });

      expect(malformed.visualElements, isEmpty);
      expect(malformed.flashcards, isEmpty);
      expect(malformed.quizQuestions.first.correctOptionIndex, 0);
    });

    test('NotePdfExporter generates valid %PDF- bytes even with Unicode, Hindi & emojis',
        () async {
      final note = NoteModel.fromJson({
        'id': 'n-unicode',
        'user_id': 'u-1',
        'title': 'Quantum Gravity 🚀 — हिंदी Notes',
        'raw_transcript': 'Original text',
        'original_language_code': 'en',
        'target_language': 'English',
        'summary_markdown': '## Summary\nEnergy ≥ 0 → Conserved 💡 “quote”',
        'cheat_sheet_markdown': 'E = mc² × γ • नमस्ते',
        'key_takeaways': ['Takeaway with emoji 🎯 and Hindi शब्द'],
        'action_items': [
          {'id': 'a1', 'text': 'Review chapter 3 ✅', 'completed': false}
        ],
        'flashcards': [
          {'id': 'f1', 'front': 'Front 🧠', 'back': 'Back — α ≈ 1/137'}
        ],
        'quiz_questions': [
          {
            'id': 'q1',
            'question': 'What is c?',
            'options': ['Speed of light', 'Mass', 'Charge', 'Spin'],
            'correct_option_index': 0,
            'explanation': 'c is speed of light → constant.',
          }
        ],
        'source_type': 'youtube',
        'status': 'ready',
      });

      final view = ResolvedStudyView.fromNote(note);
      final Uint8List pdfBytes = await NotePdfExporter.buildPdfBytes(view);

      expect(pdfBytes.length, greaterThan(500));
      final header = ascii.decode(pdfBytes.sublist(0, 5));
      expect(header, '%PDF-');
    });
  });
}
