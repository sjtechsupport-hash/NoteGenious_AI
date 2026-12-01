import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/device_id_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../../notes/domain/note_model.dart';
import '../../notes/presentation/notes_controller.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../domain/capture_validation.dart';

enum NoteCreationErrorKind {
  validation,
  quotaExceeded,
  rateLimited,
  retryable,
  failed,
}

class NoteCreationException implements Exception {
  const NoteCreationException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
    this.code,
  });

  final NoteCreationErrorKind kind;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  final String? code;

  @override
  String toString() => message;
}

class NoteCreationResult {
  const NoteCreationResult({
    required this.note,
    required this.isStillProcessing,
  });

  final NoteModel note;
  final bool isStillProcessing;
}

/// Orchestrates Storage upload, `public.notes` pre-insertion, `process-note`
/// Edge Function execution, bounded retry/polling, and post-submission sync.
class NoteCreationService {
  NoteCreationService({
    required this.supabase,
    required this.deviceIdService,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final SupabaseClient supabase;
  final DeviceIdService deviceIdService;
  final Uuid _uuid;

  /// Pure mapper converting HTTP status + response details into typed
  /// [NoteCreationException] matching `docs/BACKEND_CONTRACT.md`.
  static NoteCreationException mapEdgeFunctionError({
    required int statusCode,
    dynamic details,
    String? fallbackMessage,
  }) {
    Map<String, dynamic> body = const {};
    if (details is Map) {
      body = Map<String, dynamic>.from(details);
    } else if (details is String && details.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(details);
        if (decoded is Map) {
          body = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    final code = body['code']?.toString();
    final serverError = body['error']?.toString().trim();
    final retryAfter = (body['retry_after'] as num?)?.toInt();

    if (statusCode == 403 &&
        (code == 'quota_exceeded' || code == 'device_hash_required')) {
      return NoteCreationException(
        kind: NoteCreationErrorKind.quotaExceeded,
        statusCode: 403,
        code: code,
        message: serverError?.isNotEmpty == true
            ? serverError!
            : 'You have used all available AI credits. Upgrade to Pro to continue.',
      );
    }

    if (statusCode == 429) {
      return NoteCreationException(
        kind: NoteCreationErrorKind.rateLimited,
        statusCode: 429,
        code: code,
        retryAfterSeconds: retryAfter ?? 15,
        message: serverError?.isNotEmpty == true
            ? serverError!
            : 'AI servers are busy right now. Please wait a moment and retry.',
      );
    }

    if (statusCode == 503) {
      final waitSec = retryAfter ?? 5;
      return NoteCreationException(
        kind: NoteCreationErrorKind.retryable,
        statusCode: 503,
        code: code,
        retryAfterSeconds: waitSec,
        message: serverError?.isNotEmpty == true
            ? '$serverError (retry in ${waitSec}s)'
            : 'Service temporarily busy. Please retry in $waitSec seconds.',
      );
    }

    if (statusCode == 400 || statusCode == 404 || statusCode == 413) {
      return NoteCreationException(
        kind: NoteCreationErrorKind.validation,
        statusCode: statusCode,
        code: code,
        message: serverError?.isNotEmpty == true
            ? serverError!
            : (fallbackMessage ?? 'Invalid input ($statusCode).'),
      );
    }

    return NoteCreationException(
      kind: NoteCreationErrorKind.failed,
      statusCode: statusCode,
      code: code,
      message: serverError?.isNotEmpty == true
          ? serverError!
          : (fallbackMessage ?? 'Failed to process note. Please retry.'),
    );
  }

  Future<NoteCreationResult> createFromAudioFile({
    required File file,
    required int durationSeconds,
    required String targetLanguage,
    String? titleHint,
  }) async {
    final user = _requireUser();
    final bytes = await file.readAsBytes();
    final mimeType = CaptureValidation.validateAudioFile(
      filename: file.path,
      byteLength: bytes.length,
    );

    final ext = file.path.toLowerCase().endsWith('.mp4') ? 'mp4' : 'm4a';
    final noteId = _uuid.v4();
    final storagePath = CaptureValidation.buildUserStoragePath(
      userId: user.id,
      noteId: noteId,
      extension: ext,
    );

    await supabase.storage.from(AppConstants.bucketAudio).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.audio,
      targetLanguage: targetLanguage,
      title: titleHint ?? 'Audio Note',
      durationSeconds: durationSeconds <= 0 ? 1 : durationSeconds,
      audioPath: storagePath,
      cleanupBucket: AppConstants.bucketAudio,
      cleanupPath: storagePath,
    );
  }

  Future<NoteCreationResult> createFromPdfFile({
    required File file,
    required String targetLanguage,
    String? titleHint,
  }) async {
    final user = _requireUser();
    final bytes = await file.readAsBytes();
    final mimeType = CaptureValidation.validatePdfFile(
      filename: file.path,
      byteLength: bytes.length,
    );

    final noteId = _uuid.v4();
    final storagePath = CaptureValidation.buildUserStoragePath(
      userId: user.id,
      noteId: noteId,
      extension: 'pdf',
    );

    await supabase.storage.from(AppConstants.bucketNotePdfs).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.pdf,
      targetLanguage: targetLanguage,
      title: titleHint ?? 'PDF Study Note',
      sourceStoragePath: storagePath,
      storagePathForFunction: storagePath,
      cleanupBucket: AppConstants.bucketNotePdfs,
      cleanupPath: storagePath,
    );
  }

  Future<NoteCreationResult> createFromImageFile({
    required File file,
    required String targetLanguage,
    String? titleHint,
  }) async {
    final user = _requireUser();
    final bytes = await file.readAsBytes();
    final validated = CaptureValidation.validateImageFile(
      filename: file.path,
      byteLength: bytes.length,
    );

    final noteId = _uuid.v4();
    final storagePath = CaptureValidation.buildUserStoragePath(
      userId: user.id,
      noteId: noteId,
      extension: validated.extension,
    );

    await supabase.storage.from(AppConstants.bucketNoteImages).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(
            contentType: validated.mimeType,
            upsert: false,
          ),
        );

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.image,
      targetLanguage: targetLanguage,
      title: titleHint ?? 'Image Note',
      sourceStoragePath: storagePath,
      storagePathForFunction: storagePath,
      cleanupBucket: AppConstants.bucketNoteImages,
      cleanupPath: storagePath,
    );
  }

  Future<NoteCreationResult> createFromYouTube({
    required String url,
    required String targetLanguage,
  }) async {
    final user = _requireUser();
    final canonicalUrl =
        CaptureValidation.validateAndCanonicalizeYouTubeUrl(url);
    final noteId = _uuid.v4();

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.youtube,
      targetLanguage: targetLanguage,
      title: 'YouTube Study Note',
      sourceUrl: canonicalUrl,
    );
  }

  Future<NoteCreationResult> createFromText({
    required String textContent,
    required String targetLanguage,
  }) async {
    final user = _requireUser();
    final trimmed = CaptureValidation.validateTextContent(textContent);
    final noteId = _uuid.v4();

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.text,
      targetLanguage: targetLanguage,
      title: 'Text Study Note',
      textContent: trimmed,
    );
  }

  Future<NoteCreationResult> createFromTopic({
    required String topic,
    required String targetLanguage,
  }) async {
    final user = _requireUser();
    final trimmed = CaptureValidation.validateTopic(topic);
    final noteId = _uuid.v4();

    return _insertAndProcess(
      userId: user.id,
      noteId: noteId,
      sourceType: NoteSourceType.topic,
      targetLanguage: targetLanguage,
      title: trimmed.length > 60 ? '${trimmed.substring(0, 57)}...' : trimmed,
      topic: trimmed,
    );
  }

  /// Retries `process-note` on an existing failed/processing audio note.
  Future<NoteCreationResult> retryExistingNote(NoteModel note) async {
    final deviceHash = await deviceIdService.getDeviceHash();
    final payload = CaptureValidation.buildProcessNotePayload(
      noteId: note.id,
      targetLanguage: note.targetLanguage,
      deviceHash: deviceHash,
      inputType: note.sourceType,
      storagePath: note.sourceStoragePath,
      sourceUrl: note.sourceUrl,
    );
    return _invokeAndReconcile(
      noteId: note.id,
      userId: note.userId,
      sourceType: note.sourceType,
      payload: payload,
    );
  }

  User _requireUser() {
    final user = supabase.auth.currentUser;
    if (user == null) {
      throw const NoteCreationException(
        kind: NoteCreationErrorKind.failed,
        message: 'You must be signed in to create notes.',
      );
    }
    return user;
  }

  Future<NoteCreationResult> _insertAndProcess({
    required String userId,
    required String noteId,
    required NoteSourceType sourceType,
    required String targetLanguage,
    required String title,
    int durationSeconds = 0,
    String? audioPath,
    String? sourceStoragePath,
    String? storagePathForFunction,
    String? sourceUrl,
    String? textContent,
    String? topic,
    String? cleanupBucket,
    String? cleanupPath,
  }) async {
    try {
      await supabase.from('notes').insert(<String, dynamic>{
        'id': noteId,
        'user_id': userId,
        'title': title,
        'raw_transcript': '',
        'original_language_code': 'auto',
        'target_language': targetLanguage,
        'source_type': sourceType.name,
        'duration_seconds': durationSeconds,
        'audio_path': ?audioPath,
        'source_storage_path': ?sourceStoragePath,
        'source_url': ?sourceUrl,
        'status': 'processing',
      });
    } catch (e) {
      // Clean up uploaded object if DB pre-insert fails
      if (cleanupBucket != null && cleanupPath != null) {
        try {
          await supabase.storage.from(cleanupBucket).remove([cleanupPath]);
        } catch (_) {}
      }
      throw NoteCreationException(
        kind: NoteCreationErrorKind.failed,
        message: 'Could not initialize note record: $e',
      );
    }

    final deviceHash = await deviceIdService.getDeviceHash();
    final payload = CaptureValidation.buildProcessNotePayload(
      noteId: noteId,
      targetLanguage: targetLanguage,
      deviceHash: deviceHash,
      inputType: sourceType,
      storagePath: storagePathForFunction,
      sourceUrl: sourceUrl,
      textContent: textContent,
      topic: topic,
    );

    return _invokeAndReconcile(
      noteId: noteId,
      userId: userId,
      sourceType: sourceType,
      payload: payload,
      cleanupBucket: cleanupBucket,
      cleanupPath: cleanupPath,
    );
  }

  Future<NoteCreationResult> _invokeAndReconcile({
    required String noteId,
    required String userId,
    required NoteSourceType sourceType,
    required Map<String, dynamic> payload,
    String? cleanupBucket,
    String? cleanupPath,
  }) async {
    const maxAttempts = 5;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final response = await supabase.functions.invoke(
          AppConstants.fnProcessNote,
          body: payload,
        );

        final data = response.data is Map
            ? Map<String, dynamic>.from(response.data as Map)
            : const <String, dynamic>{};

        if (response.status >= 400) {
          throw mapEdgeFunctionError(
            statusCode: response.status,
            details: data,
          );
        }

        final status = data['status']?.toString().toLowerCase();
        if (status == 'ready') {
          final freshNote = await _fetchSingleNote(noteId, userId);
          return NoteCreationResult(note: freshNote, isStillProcessing: false);
        }

        if (status == 'failed') {
          throw NoteCreationException(
            kind: NoteCreationErrorKind.failed,
            message: data['error']?.toString() ??
                'Note processing failed. You can retry from your Library.',
          );
        }

        // status == 'processing': wait briefly and poll DB / re-check
        if (attempt < maxAttempts - 1) {
          await Future<void>.delayed(const Duration(seconds: 4));
          final polled = await _tryFetchNote(noteId, userId);
          if (polled != null && polled.status == NoteStatus.ready) {
            return NoteCreationResult(note: polled, isStillProcessing: false);
          }
          if (polled != null && polled.status == NoteStatus.failed) {
            throw NoteCreationException(
              kind: NoteCreationErrorKind.failed,
              message: polled.errorMessage ?? 'Note processing failed.',
            );
          }
          continue;
        }

        final latest = await _fetchSingleNote(noteId, userId);
        return NoteCreationResult(
          note: latest,
          isStillProcessing: latest.status == NoteStatus.processing,
        );
      } on FunctionException catch (fe) {
        final mapped = mapEdgeFunctionError(
          statusCode: fe.status,
          details: fe.details,
          fallbackMessage: fe.reasonPhrase,
        );

        if (mapped.kind == NoteCreationErrorKind.retryable &&
            attempt < maxAttempts - 1) {
          final delaySec = (mapped.retryAfterSeconds ?? 5).clamp(2, 15);
          await Future<void>.delayed(Duration(seconds: delaySec));
          continue;
        }

        if (mapped.kind == NoteCreationErrorKind.quotaExceeded) {
          await _cleanupOrphanOnQuotaReject(
            noteId: noteId,
            userId: userId,
            sourceType: sourceType,
            cleanupBucket: cleanupBucket,
            cleanupPath: cleanupPath,
          );
        } else if (sourceType != NoteSourceType.audio &&
            cleanupBucket != null &&
            cleanupPath != null) {
          // Multimodal failures delete the processing row server-side; clean up storage too.
          try {
            await supabase.storage.from(cleanupBucket).remove([cleanupPath]);
          } catch (_) {}
        }
        rethrowIfMapped(mapped);
      }
    }

    final fallback = await _fetchSingleNote(noteId, userId);
    return NoteCreationResult(
      note: fallback,
      isStillProcessing: fallback.status == NoteStatus.processing,
    );
  }

  Never rethrowIfMapped(NoteCreationException mapped) {
    throw mapped;
  }

  Future<void> _cleanupOrphanOnQuotaReject({
    required String noteId,
    required String userId,
    required NoteSourceType sourceType,
    String? cleanupBucket,
    String? cleanupPath,
  }) async {
    // For multimodal modes, delete the pre-inserted processing row & uploaded asset.
    // For audio, keep the row/file if user wants to retry after upgrading, or if still processing remove orphan.
    if (sourceType == NoteSourceType.audio) return;
    try {
      await supabase
          .from('notes')
          .delete()
          .eq('id', noteId)
          .eq('user_id', userId)
          .eq('status', 'processing');
    } catch (e) {
      debugPrint('[NoteCreationService] Cleanup note warning: $e');
    }
    if (cleanupBucket != null && cleanupPath != null) {
      try {
        await supabase.storage.from(cleanupBucket).remove([cleanupPath]);
      } catch (_) {}
    }
  }

  Future<NoteModel?> _tryFetchNote(String noteId, String userId) async {
    try {
      final row = await supabase
          .from('notes')
          .select()
          .eq('id', noteId)
          .eq('user_id', userId)
          .maybeSingle();
      if (row == null) return null;
      return NoteModel.fromJson(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<NoteModel> _fetchSingleNote(String noteId, String userId) async {
    final note = await _tryFetchNote(noteId, userId);
    if (note == null) {
      throw const NoteCreationException(
        kind: NoteCreationErrorKind.failed,
        message: 'Created note could not be loaded.',
      );
    }
    return note;
  }
}

final noteCreationServiceProvider = Provider<NoteCreationService>((ref) {
  return NoteCreationService(
    supabase: ref.watch(supabaseClientProvider),
    deviceIdService: ref.watch(deviceIdServiceProvider),
  );
});

/// Helper to execute a creation call while automatically syncing
/// `NotesController` and `QuotaNotifier` afterwards (even on failure/refund).
class CaptureSubmissionNotifier extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<NoteCreationResult> run(
    Future<NoteCreationResult> Function(NoteCreationService service) action,
  ) async {
    state = const AsyncLoading();
    final service = ref.read(noteCreationServiceProvider);
    try {
      final result = await action(service);
      state = const AsyncData(null);
      await Future.wait([
        ref.read(notesControllerProvider.notifier).refresh(),
        ref.read(quotaNotifierProvider.notifier).refreshQuota(),
      ]);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      await Future.wait([
        ref.read(notesControllerProvider.notifier).refresh(),
        ref.read(quotaNotifierProvider.notifier).refreshQuota(),
      ]);
      rethrow;
    }
  }
}

final captureSubmissionProvider =
    NotifierProvider<CaptureSubmissionNotifier, AsyncValue<void>>(
  CaptureSubmissionNotifier.new,
);
