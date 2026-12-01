import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';
import 'package:note_genius_ai/features/study/data/note_pdf_exporter.dart';
import 'package:note_genius_ai/features/study/domain/study_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Defensive study field parsing & Multilingual PDF export', () {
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

    test('sanitizeForPdf preserves Hindi/Devanagari and accented Latin while stripping emojis',
        () {
      final sanitized = NotePdfExporter.sanitizeForPdf(
        'Quantum Gravity 🚀 — हिंदी नोट्स & Café résumé',
      );
      expect(sanitized, contains('हिंदी नोट्स'));
      expect(sanitized, contains('Café résumé'));
      expect(sanitized, contains('Quantum Gravity'));
      expect(sanitized, isNot(contains('🚀')));
    });

    test('NotePdfExporter generates valid %PDF- bytes with Hindi, accented Latin & emojis using bundled Noto fonts',
        () async {
      final note = NoteModel.fromJson({
        'id': 'n-unicode',
        'user_id': 'u-1',
        'title': 'Quantum Gravity 🚀 — हिंदी अध्ययन नोट्स',
        'raw_transcript': 'Original text',
        'original_language_code': 'hi',
        'target_language': 'Hindi',
        'summary_markdown':
            '## सारांश\nऊर्जा संरक्षण नियम (Energy Conservation) & Café résumé 💡',
        'cheat_sheet_markdown': 'E = mc² × γ • नमस्ते — सूत्र',
        'key_takeaways': ['मुख्य बिंदु 🎯: ऊर्जा कभी नष्ट नहीं होती'],
        'action_items': [
          {'id': 'a1', 'text': 'अध्याय 3 दोहराएं ✅', 'completed': false}
        ],
        'flashcards': [
          {'id': 'f1', 'front': 'पहला प्रश्न 🧠', 'back': 'उत्तर — α ≈ 1/137'}
        ],
        'quiz_questions': [
          {
            'id': 'q1',
            'question': 'प्रकाश की गति क्या है?',
            'options': ['3×10^8 m/s', 'Mass', 'Charge', 'Spin'],
            'correct_option_index': 0,
            'explanation': 'निर्वात में प्रकाश की गति स्थिर होती है।',
          }
        ],
        'source_type': 'youtube',
        'status': 'ready',
      });

      final view = ResolvedStudyView.fromNote(note);
      final Uint8List pdfBytes = await NotePdfExporter.buildPdfBytes(view);

      // Bundled NotoSans + NotoSansDevanagari subset embedded -> significantly larger than empty Helvetica PDF
      expect(pdfBytes.length, greaterThan(5000));
      final header = ascii.decode(pdfBytes.sublist(0, 5));
      expect(header, '%PDF-');
    });
  });
}
