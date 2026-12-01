import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/device_id_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../../notes/domain/note_model.dart';

enum TranslationErrorKind {
  limitReached,
  conflict,
  retryable,
  failed,
}

class NoteTranslationException implements Exception {
  const NoteTranslationException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.code,
  });

  final TranslationErrorKind kind;
  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

class TranslationResult {
  const TranslationResult({
    required this.targetLanguage,
    required this.bundle,
    required this.allTranslations,
    required this.fromCache,
  });

  final String targetLanguage;
  final TranslationBundleModel bundle;
  final Map<String, TranslationBundleModel> allTranslations;
  final bool fromCache;
}

/// Manages `translate-note` Edge Function calls and local cache hits.
/// Never performs client-side `UPDATE` on `public.notes.translations` (blocked by trigger).
class NoteTranslationService {
  NoteTranslationService({
    required this.supabase,
    required this.deviceIdService,
  });

  final SupabaseClient supabase;
  final DeviceIdService deviceIdService;

  static TranslationBundleModel? findCachedTranslation(
    NoteModel note,
    String targetLangCode,
  ) {
    final norm = targetLangCode.trim().toLowerCase();
    for (final entry in note.translations.entries) {
      if (entry.key.toLowerCase() == norm) {
        return entry.value;
      }
    }
    return null;
  }

  static Map<String, dynamic> buildTranslatePayload({
    required String noteId,
    required String targetLanguage,
    required bool forceRefresh,
    required String deviceHash,
  }) {
    return <String, dynamic>{
      'noteId': noteId.trim(),
      'targetLanguage': targetLanguage.trim(),
      'forceRefresh': forceRefresh,
      'deviceHash': deviceHash.trim().toLowerCase(),
    };
  }

  static NoteTranslationException mapError({
    required int statusCode,
    dynamic details,
    String? fallback,
  }) {
    Map<String, dynamic> body = const {};
    if (details is Map) {
      body = Map<String, dynamic>.from(details);
    } else if (details is String && details.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(details);
        if (decoded is Map) body = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    final code = body['code']?.toString();
    final errMsg = body['error']?.toString().trim();

    if (statusCode == 403 && code == 'translation_limit_reached') {
      return NoteTranslationException(
        kind: TranslationErrorKind.limitReached,
        statusCode: 403,
        code: code,
        message: errMsg?.isNotEmpty == true
            ? errMsg!
            : 'Free plan supports up to 3 translated languages per note. Upgrade to Pro for unlimited languages.',
      );
    }
    if (statusCode == 409) {
      return NoteTranslationException(
        kind: TranslationErrorKind.conflict,
        statusCode: 409,
        code: code,
        message: errMsg ?? 'Source note changed during translation. Please retry.',
      );
    }
    if (statusCode == 503) {
      return NoteTranslationException(
        kind: TranslationErrorKind.retryable,
        statusCode: 503,
        code: code,
        message: errMsg ?? 'Translation service temporarily busy. Please retry.',
      );
    }

    return NoteTranslationException(
      kind: TranslationErrorKind.failed,
      statusCode: statusCode,
      code: code,
      message: errMsg?.isNotEmpty == true
          ? errMsg!
          : (fallback ?? 'Translation failed. Please retry.'),
    );
  }

  Future<TranslationResult> translateNote({
    required NoteModel note,
    required String targetLanguage,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = findCachedTranslation(note, targetLanguage);
      if (cached != null) {
        return TranslationResult(
          targetLanguage: cached.targetLanguage.isNotEmpty
              ? cached.targetLanguage
              : targetLanguage,
          bundle: cached,
          allTranslations: note.translations,
          fromCache: true,
        );
      }
    }

    final deviceHash = await deviceIdService.getDeviceHash();
    final payload = buildTranslatePayload(
      noteId: note.id,
      targetLanguage: targetLanguage,
      forceRefresh: forceRefresh,
      deviceHash: deviceHash,
    );

    try {
      final res = await supabase.functions.invoke(
        AppConstants.fnTranslateNote,
        body: payload,
      );

      if (res.status >= 400 || res.data is! Map) {
        throw mapError(statusCode: res.status, details: res.data);
      }

      return parseResponse(
        Map<String, dynamic>.from(res.data as Map),
        fallbackLang: targetLanguage,
        existingTranslations: note.translations,
      );
    } on FunctionException catch (fe) {
      throw mapError(
        statusCode: fe.status,
        details: fe.details,
        fallback: fe.reasonPhrase,
      );
    }
  }

  static TranslationResult parseResponse(
    Map<String, dynamic> data, {
    required String fallbackLang,
    Map<String, TranslationBundleModel> existingTranslations = const {},
  }) {
    final resolvedLang = (data['targetLanguage'] ?? fallbackLang).toString();
    final rawBundle = data['translation'];
    if (rawBundle is! Map) {
      throw const NoteTranslationException(
        kind: TranslationErrorKind.failed,
        message: 'Malformed translation response from server.',
      );
    }

    final bundle = TranslationBundleModel.fromJson(
      Map<String, dynamic>.from(rawBundle),
    );

    final merged = Map<String, TranslationBundleModel>.from(existingTranslations);
    final rawAll = data['translations'];
    if (rawAll is Map) {
      for (final entry in rawAll.entries) {
        if (entry.value is Map) {
          merged[entry.key.toString()] = TranslationBundleModel.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    merged[resolvedLang] = bundle;

    return TranslationResult(
      targetLanguage: resolvedLang,
      bundle: bundle,
      allTranslations: merged,
      fromCache: data['cached'] == true,
    );
  }
}

final noteTranslationServiceProvider = Provider<NoteTranslationService>((ref) {
  return NoteTranslationService(
    supabase: ref.watch(supabaseClientProvider),
    deviceIdService: ref.watch(deviceIdServiceProvider),
  );
});
