import '../../../core/constants/app_constants.dart';
import '../../../core/services/device_id_service.dart';
import '../../notes/domain/note_model.dart';

class CaptureValidationException implements Exception {
  const CaptureValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Pure validation, credit calculation, storage path, and `process-note`
/// payload helpers matching `docs/BACKEND_CONTRACT.md`.
abstract final class CaptureValidation {
  static const Set<String> allowedYouTubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
  };

  static final RegExp _videoIdRegex = RegExp(r'^[A-Za-z0-9_-]{6,20}$');
  static final RegExp _safeFilenameRegex = RegExp(r'^[a-zA-Z0-9._-]+$');

  /// Audio: `max(1, ceil(duration_seconds / 60))` matching `quota.ts`.
  /// Multimodal: PDF/YouTube = 2; Image/Text/Topic = 1.
  static int estimateCredits({
    required NoteSourceType sourceType,
    int durationSeconds = 0,
  }) {
    return switch (sourceType) {
      NoteSourceType.audio =>
        durationSeconds <= 0 ? 1 : (durationSeconds / 60).ceil().clamp(1, 9999),
      NoteSourceType.pdf || NoteSourceType.youtube => 2,
      NoteSourceType.image || NoteSourceType.text || NoteSourceType.topic => 1,
    };
  }

  /// Validates audio file extension (`.m4a` or `.mp4` ONLY) and size (`<= 25 MiB`),
  /// returning the exact MIME type (`audio/mp4`).
  static String validateAudioFile({
    required String filename,
    required int byteLength,
  }) {
    final lower = filename.trim().toLowerCase();
    if (!lower.endsWith('.m4a') && !lower.endsWith('.mp4')) {
      throw const CaptureValidationException(
        'Only .m4a and .mp4 audio files are supported.',
      );
    }
    if (byteLength <= 0) {
      throw const CaptureValidationException(
        'Audio recording is empty (0 bytes).',
      );
    }
    if (byteLength > AppConstants.maxAudioBytes) {
      throw const CaptureValidationException(
        'Audio file exceeds the 25 MB limit. Please record a shorter clip.',
      );
    }
    return 'audio/mp4';
  }

  /// Validates PDF extension and size (`1 byte..15 MiB`), returning `application/pdf`.
  static String validatePdfFile({
    required String filename,
    required int byteLength,
  }) {
    final lower = filename.trim().toLowerCase();
    if (!lower.endsWith('.pdf')) {
      throw const CaptureValidationException('Please select a valid .pdf file.');
    }
    if (byteLength <= 0) {
      throw const CaptureValidationException('Selected PDF file is empty.');
    }
    if (byteLength > AppConstants.maxPdfBytes) {
      throw const CaptureValidationException(
        'PDF file exceeds the 15 MB server limit.',
      );
    }
    return 'application/pdf';
  }

  /// Validates image extension (`.jpg`, `.jpeg`, `.png`, `.webp`) and size
  /// (`1 byte..5 MiB`), returning exact MIME type.
  static ({String extension, String mimeType}) validateImageFile({
    required String filename,
    required int byteLength,
  }) {
    final lower = filename.trim().toLowerCase();
    late final String ext;
    late final String mime;
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      ext = 'jpg';
      mime = 'image/jpeg';
    } else if (lower.endsWith('.png')) {
      ext = 'png';
      mime = 'image/png';
    } else if (lower.endsWith('.webp')) {
      ext = 'webp';
      mime = 'image/webp';
    } else {
      throw const CaptureValidationException(
        'Only JPEG, PNG, and WEBP images are supported.',
      );
    }

    if (byteLength <= 0) {
      throw const CaptureValidationException('Selected image file is empty.');
    }
    if (byteLength > AppConstants.maxImageBytes) {
      throw const CaptureValidationException(
        'Image file exceeds the 5 MB server limit.',
      );
    }
    return (extension: ext, mimeType: mime);
  }

  /// Validates and canonicalizes a YouTube URL matching `multimodal.ts`.
  static String validateAndCanonicalizeYouTubeUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'https') {
      throw const CaptureValidationException(
        'Enter a valid https://youtube.com or https://youtu.be URL.',
      );
    }
    final host = uri.host.toLowerCase();
    if (!allowedYouTubeHosts.contains(host)) {
      throw const CaptureValidationException(
        'Only youtube.com and youtu.be links are supported.',
      );
    }

    String? videoId;
    if (host == 'youtu.be') {
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isNotEmpty && _videoIdRegex.hasMatch(segments.first)) {
        videoId = segments.first;
      }
    } else {
      final v = uri.queryParameters['v'];
      if (v != null && _videoIdRegex.hasMatch(v)) {
        videoId = v;
      } else {
        final match = RegExp(r'^/(?:shorts|embed|live)/([A-Za-z0-9_-]{6,20})')
            .firstMatch(uri.path);
        videoId = match?.group(1);
      }
    }

    if (videoId == null) {
      throw const CaptureValidationException(
        'Could not find a valid YouTube video ID in that link.',
      );
    }

    return 'https://www.youtube.com/watch?v=$videoId';
  }

  static String validateTextContent(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const CaptureValidationException(
        'Please paste or enter study text before submitting.',
      );
    }
    if (trimmed.length > AppConstants.maxTextChars) {
      throw const CaptureValidationException(
        'Text input must be 25,000 characters or fewer.',
      );
    }
    return trimmed;
  }

  static String validateTopic(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const CaptureValidationException(
        'Please enter a topic to generate study notes.',
      );
    }
    if (trimmed.length > AppConstants.maxTopicChars) {
      throw const CaptureValidationException(
        'Topic must be 500 characters or fewer.',
      );
    }
    return trimmed;
  }

  /// Builds `<user_id>/<note_id>.<ext>` and asserts filename matches
  /// `^[a-zA-Z0-9._-]+$` as enforced by `isValidUserStoragePath` in `process-note`.
  static String buildUserStoragePath({
    required String userId,
    required String noteId,
    required String extension,
  }) {
    final cleanExt = extension.replaceAll('.', '').trim().toLowerCase();
    final filename = '$noteId.$cleanExt';
    if (!_safeFilenameRegex.hasMatch(filename)) {
      throw const CaptureValidationException('Invalid storage filename.');
    }
    return '$userId/$filename';
  }

  /// Builds the exact `process-note` request body matching `docs/BACKEND_CONTRACT.md`.
  static Map<String, dynamic> buildProcessNotePayload({
    required String noteId,
    required String targetLanguage,
    required String deviceHash,
    required NoteSourceType inputType,
    String? storagePath,
    String? sourceUrl,
    String? textContent,
    String? topic,
  }) {
    final normalizedHash = deviceHash.trim().toLowerCase();
    if (!DeviceIdService.isValidDeviceHash(normalizedHash)) {
      throw const CaptureValidationException(
        'Invalid device_hash: expected 64-character lowercase hex string.',
      );
    }

    return <String, dynamic>{
      'note_id': noteId,
      'target_language': targetLanguage,
      'device_hash': normalizedHash,
      'input_type': inputType.name,
      if (storagePath != null && storagePath.isNotEmpty)
        'storage_path': storagePath,
      if (sourceUrl != null && sourceUrl.isNotEmpty) 'source_url': sourceUrl,
      if (textContent != null && textContent.isNotEmpty)
        'text_content': textContent,
      if (topic != null && topic.isNotEmpty) 'topic': topic,
    };
  }
}
