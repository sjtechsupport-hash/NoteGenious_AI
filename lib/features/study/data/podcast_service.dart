import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../domain/study_models.dart';

enum PodcastErrorKind {
  proRequired,
  quotaExceeded,
  generationInProgress,
  emptyContent,
  failed,
}

class PodcastException implements Exception {
  const PodcastException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.code,
  });

  final PodcastErrorKind kind;
  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

class PodcastService {
  PodcastService({required this.supabase});

  final SupabaseClient supabase;

  static Map<String, dynamic> buildGeneratePodcastPayload({
    required String noteId,
    String? language,
  }) {
    final cleanLang = language?.trim();
    return <String, dynamic>{
      'note_id': noteId.trim(),
      if (cleanLang != null &&
          cleanLang.isNotEmpty &&
          cleanLang.toLowerCase() != 'auto')
        'language': cleanLang,
    };
  }

  static PodcastException mapError({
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

    if (statusCode == 403 && code == 'PRO_REQUIRED') {
      return PodcastException(
        kind: PodcastErrorKind.proRequired,
        statusCode: 403,
        code: code,
        message: errMsg ?? 'AI Revision Podcasts require NoteGenius Pro.',
      );
    }
    if (statusCode == 403 && code == 'quota_exceeded') {
      return PodcastException(
        kind: PodcastErrorKind.quotaExceeded,
        statusCode: 403,
        code: code,
        message: errMsg ?? 'AI credit quota exhausted for this billing cycle.',
      );
    }
    if (statusCode == 409 || code == 'generation_in_progress') {
      return PodcastException(
        kind: PodcastErrorKind.generationInProgress,
        statusCode: 409,
        code: code,
        message: errMsg ??
            'Podcast generation is already in progress. Please wait a few seconds and retry.',
      );
    }
    if (statusCode == 400 && code == 'EMPTY_NOTE_CONTENT') {
      return PodcastException(
        kind: PodcastErrorKind.emptyContent,
        statusCode: 400,
        code: code,
        message: errMsg ?? 'This note has no readable content for a podcast.',
      );
    }

    return PodcastException(
      kind: PodcastErrorKind.failed,
      statusCode: statusCode,
      code: code,
      message: errMsg?.isNotEmpty == true
          ? errMsg!
          : (fallback ?? 'Podcast generation failed. Please retry.'),
    );
  }

  Future<PodcastResult> generateOrFetchPodcast({
    required String noteId,
    String? language,
  }) async {
    final payload = buildGeneratePodcastPayload(
      noteId: noteId,
      language: language,
    );

    try {
      final res = await supabase.functions.invoke(
        AppConstants.fnGeneratePodcast,
        body: payload,
      );

      if (res.status >= 400 || res.data is! Map) {
        throw mapError(statusCode: res.status, details: res.data);
      }

      return PodcastResult.fromJson(
        Map<String, dynamic>.from(res.data as Map),
      );
    } on FunctionException catch (fe) {
      throw mapError(
        statusCode: fe.status,
        details: fe.details,
        fallback: fe.reasonPhrase,
      );
    }
  }
}

final podcastServiceProvider = Provider<PodcastService>((ref) {
  return PodcastService(supabase: ref.watch(supabaseClientProvider));
});
