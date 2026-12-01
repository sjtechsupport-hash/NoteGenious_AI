import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/core/constants/app_constants.dart';
import 'package:note_genius_ai/core/services/device_id_service.dart';
import 'package:note_genius_ai/features/capture/domain/capture_validation.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';

void main() {
  const validDeviceHash =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  group('CaptureValidation - File Size & MIME', () {
    test('audio accepts .m4a and .mp4 up to 25 MiB and rejects others', () {
      expect(
        CaptureValidation.validateAudioFile(
          filename: 'lecture.m4a',
          byteLength: AppConstants.maxAudioBytes,
        ),
        'audio/mp4',
      );
      expect(
        CaptureValidation.validateAudioFile(
          filename: 'meeting.MP4',
          byteLength: 1024,
        ),
        'audio/mp4',
      );

      expect(
        () => CaptureValidation.validateAudioFile(
          filename: 'voice.mp3',
          byteLength: 1024,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validateAudioFile(
          filename: 'voice.wav',
          byteLength: 1024,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validateAudioFile(
          filename: 'empty.m4a',
          byteLength: 0,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validateAudioFile(
          filename: 'too_big.m4a',
          byteLength: AppConstants.maxAudioBytes + 1,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
    });

    test('pdf accepts .pdf up to 15 MiB and rejects oversized or non-pdf', () {
      expect(
        CaptureValidation.validatePdfFile(
          filename: 'slides.pdf',
          byteLength: AppConstants.maxPdfBytes,
        ),
        'application/pdf',
      );
      expect(
        () => CaptureValidation.validatePdfFile(
          filename: 'slides.docx',
          byteLength: 1000,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validatePdfFile(
          filename: 'huge.pdf',
          byteLength: AppConstants.maxPdfBytes + 1,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
    });

    test('image accepts jpeg/png/webp up to 5 MiB and rejects others', () {
      final jpg = CaptureValidation.validateImageFile(
        filename: 'board.JPEG',
        byteLength: AppConstants.maxImageBytes,
      );
      expect(jpg.extension, 'jpg');
      expect(jpg.mimeType, 'image/jpeg');

      final png = CaptureValidation.validateImageFile(
        filename: 'diagram.png',
        byteLength: 4096,
      );
      expect(png.extension, 'png');
      expect(png.mimeType, 'image/png');

      final webp = CaptureValidation.validateImageFile(
        filename: 'slide.webp',
        byteLength: 4096,
      );
      expect(webp.extension, 'webp');
      expect(webp.mimeType, 'image/webp');

      expect(
        () => CaptureValidation.validateImageFile(
          filename: 'anim.gif',
          byteLength: 1024,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validateImageFile(
          filename: 'huge.png',
          byteLength: AppConstants.maxImageBytes + 1,
        ),
        throwsA(isA<CaptureValidationException>()),
      );
    });
  });

  group('CaptureValidation - Credit Calculation', () {
    test('calculates audio credits as max(1, ceil(duration_seconds / 60))', () {
      expect(
        CaptureValidation.estimateCredits(
          sourceType: NoteSourceType.audio,
          durationSeconds: 0,
        ),
        1,
      );
      expect(
        CaptureValidation.estimateCredits(
          sourceType: NoteSourceType.audio,
          durationSeconds: 1,
        ),
        1,
      );
      expect(
        CaptureValidation.estimateCredits(
          sourceType: NoteSourceType.audio,
          durationSeconds: 60,
        ),
        1,
      );
      expect(
        CaptureValidation.estimateCredits(
          sourceType: NoteSourceType.audio,
          durationSeconds: 61,
        ),
        2,
      );
      expect(
        CaptureValidation.estimateCredits(
          sourceType: NoteSourceType.audio,
          durationSeconds: 185,
        ),
        4,
      );
    });

    test('returns fixed multimodal credit costs matching live backend', () {
      expect(
        CaptureValidation.estimateCredits(sourceType: NoteSourceType.pdf),
        2,
      );
      expect(
        CaptureValidation.estimateCredits(sourceType: NoteSourceType.youtube),
        2,
      );
      expect(
        CaptureValidation.estimateCredits(sourceType: NoteSourceType.image),
        1,
      );
      expect(
        CaptureValidation.estimateCredits(sourceType: NoteSourceType.text),
        1,
      );
      expect(
        CaptureValidation.estimateCredits(sourceType: NoteSourceType.topic),
        1,
      );
    });
  });

  group('CaptureValidation - process-note Payloads & URLs', () {
    test('serializes process-note payload for all 6 source_type modes with 64-char hex device_hash',
        () {
      const noteId = '11111111-1111-1111-1111-111111111111';

      final audioPayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'Auto',
        deviceHash: validDeviceHash.toUpperCase(),
        inputType: NoteSourceType.audio,
      );
      expect(audioPayload['note_id'], noteId);
      expect(audioPayload['input_type'], 'audio');
      expect(
        DeviceIdService.isValidDeviceHash(audioPayload['device_hash'] as String),
        isTrue,
      );

      final pdfPayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'English',
        deviceHash: validDeviceHash,
        inputType: NoteSourceType.pdf,
        storagePath: 'user-1/$noteId.pdf',
      );
      expect(pdfPayload['input_type'], 'pdf');
      expect(pdfPayload['storage_path'], 'user-1/$noteId.pdf');

      final imagePayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'Hindi',
        deviceHash: validDeviceHash,
        inputType: NoteSourceType.image,
        storagePath: 'user-1/$noteId.jpg',
      );
      expect(imagePayload['input_type'], 'image');
      expect(imagePayload['storage_path'], 'user-1/$noteId.jpg');

      final ytPayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'Auto',
        deviceHash: validDeviceHash,
        inputType: NoteSourceType.youtube,
        sourceUrl: 'https://www.youtube.com/watch?v=YrnFimwe84I',
      );
      expect(ytPayload['input_type'], 'youtube');
      expect(
        ytPayload['source_url'],
        'https://www.youtube.com/watch?v=YrnFimwe84I',
      );

      final textPayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'Spanish',
        deviceHash: validDeviceHash,
        inputType: NoteSourceType.text,
        textContent: 'Lecture notes body',
      );
      expect(textPayload['input_type'], 'text');
      expect(textPayload['text_content'], 'Lecture notes body');

      final topicPayload = CaptureValidation.buildProcessNotePayload(
        noteId: noteId,
        targetLanguage: 'Auto',
        deviceHash: validDeviceHash,
        inputType: NoteSourceType.topic,
        topic: 'Quantum Gravity',
      );
      expect(topicPayload['input_type'], 'topic');
      expect(topicPayload['topic'], 'Quantum Gravity');
    });

    test('rejects invalid device_hash in buildProcessNotePayload', () {
      expect(
        () => CaptureValidation.buildProcessNotePayload(
          noteId: 'n-1',
          targetLanguage: 'Auto',
          deviceHash: 'too-short',
          inputType: NoteSourceType.topic,
          topic: 'Physics',
        ),
        throwsA(isA<CaptureValidationException>()),
      );
    });

    test('canonicalizes YouTube URLs and blocks non-https / non-YouTube hosts',
        () {
      expect(
        CaptureValidation.validateAndCanonicalizeYouTubeUrl(
          'https://youtu.be/YrnFimwe84I?t=12',
        ),
        'https://www.youtube.com/watch?v=YrnFimwe84I',
      );
      expect(
        CaptureValidation.validateAndCanonicalizeYouTubeUrl(
          'https://m.youtube.com/shorts/AbCdEf12345',
        ),
        'https://www.youtube.com/watch?v=AbCdEf12345',
      );
      expect(
        () => CaptureValidation.validateAndCanonicalizeYouTubeUrl(
          'http://youtube.com/watch?v=YrnFimwe84I',
        ),
        throwsA(isA<CaptureValidationException>()),
      );
      expect(
        () => CaptureValidation.validateAndCanonicalizeYouTubeUrl(
          'https://evil.example.com/watch?v=YrnFimwe84I',
        ),
        throwsA(isA<CaptureValidationException>()),
      );
    });
  });
}
