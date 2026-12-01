import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/device_id_service.dart';
import '../../../core/services/hive_cache_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../domain/study_models.dart';

enum NoteChatErrorKind {
  quotaExceeded,
  payloadTooLarge,
  retryable,
  failed,
}

class NoteChatException implements Exception {
  const NoteChatException({
    required this.kind,
    required this.message,
    this.statusCode,
  });

  final NoteChatErrorKind kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class NoteChatService {
  NoteChatService({
    required this.supabase,
    required this.deviceIdService,
  });

  final SupabaseClient supabase;
  final DeviceIdService deviceIdService;

  static const int maxPayloadBytes = 65536;
  static const int maxQuestionChars = 2000;
  static const int maxHistoryItems = 10;

  /// Builds the exact `note-chat` camelCase payload and trims oldest
  /// `conversationHistory` items so serialized UTF-8 bytes never exceed 64 KB.
  static Map<String, dynamic> buildNoteChatPayload({
    required String noteId,
    required String question,
    required String deviceHash,
    List<NoteChatMessage> history = const [],
  }) {
    final cleanNoteId = noteId.trim();
    final cleanQuestion = question.trim();
    if (cleanQuestion.isEmpty || cleanQuestion.length > maxQuestionChars) {
      throw const NoteChatException(
        kind: NoteChatErrorKind.failed,
        message: 'Question must be between 1 and 2,000 characters.',
      );
    }

    final normalizedHash = deviceHash.trim().toLowerCase();
    if (!DeviceIdService.isValidDeviceHash(normalizedHash)) {
      throw const NoteChatException(
        kind: NoteChatErrorKind.failed,
        message: 'Invalid device_hash for AI chat.',
      );
    }

    final recent = history.length > maxHistoryItems
        ? history.sublist(history.length - maxHistoryItems)
        : history;
    final trimmedHistory = recent
        .map((m) => m.toConversationHistoryItem())
        .toList(growable: true);

    Map<String, dynamic> buildMap() => <String, dynamic>{
          'noteId': cleanNoteId,
          'question': cleanQuestion,
          'deviceHash': normalizedHash,
          'conversationHistory': trimmedHistory,
        };

    var payload = buildMap();
    while (utf8.encode(jsonEncode(payload)).length > maxPayloadBytes &&
        trimmedHistory.isNotEmpty) {
      trimmedHistory.removeAt(0);
      payload = buildMap();
    }

    if (utf8.encode(jsonEncode(payload)).length > maxPayloadBytes) {
      throw const NoteChatException(
        kind: NoteChatErrorKind.payloadTooLarge,
        statusCode: 413,
        message: 'Question is too large for chat payload limit (64 KB).',
      );
    }

    return payload;
  }

  List<NoteChatMessage> readHistory(String noteId) {
    try {
      final raw = HiveCacheService.chatHistoryBox.get(noteId);
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => NoteChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('[NoteChatService] Failed reading history for $noteId: $e');
      return const [];
    }
  }

  Future<void> saveHistory(String noteId, List<NoteChatMessage> messages) async {
    try {
      await HiveCacheService.chatHistoryBox.put(
        noteId,
        messages.map((m) => m.toJson()).toList(),
      );
    } catch (e) {
      debugPrint('[NoteChatService] Failed saving history for $noteId: $e');
    }
  }

  Future<void> clearHistory(String noteId) async {
    try {
      await HiveCacheService.chatHistoryBox.delete(noteId);
    } catch (_) {}
  }

  Future<NoteChatMessage> askQuestion({
    required String noteId,
    required String question,
    required List<NoteChatMessage> history,
  }) async {
    final deviceHash = await deviceIdService.getDeviceHash();
    final payload = buildNoteChatPayload(
      noteId: noteId,
      question: question,
      deviceHash: deviceHash,
      history: history,
    );

    try {
      final res = await supabase.functions.invoke(
        AppConstants.fnNoteChat,
        body: payload,
      );

      if (res.status >= 400 || res.data is! Map) {
        throw _mapError(res.status, res.data);
      }

      final data = Map<String, dynamic>.from(res.data as Map);
      final answer = (data['answer'] ?? '').toString().trim();
      final rawSources = data['sources'];
      final sources = rawSources is List
          ? rawSources.map((e) => e.toString()).toList()
          : const <String>[];

      return NoteChatMessage(
        role: 'assistant',
        content: answer.isEmpty ? 'No answer returned.' : answer,
        sources: sources,
        createdAt: DateTime.now().toUtc(),
      );
    } on FunctionException catch (fe) {
      throw _mapError(fe.status, fe.details, fallback: fe.reasonPhrase);
    }
  }

  static NoteChatException _mapError(
    int statusCode,
    dynamic details, {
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

    if (statusCode == 403 &&
        (code == 'quota_exceeded' || code == 'device_hash_required')) {
      return NoteChatException(
        kind: NoteChatErrorKind.quotaExceeded,
        statusCode: 403,
        message: errMsg?.isNotEmpty == true
            ? errMsg!
            : 'Free AI credits exhausted. Upgrade to Pro to continue chatting.',
      );
    }
    if (statusCode == 413) {
      return NoteChatException(
        kind: NoteChatErrorKind.payloadTooLarge,
        statusCode: 413,
        message: errMsg ?? 'Chat request payload too large.',
      );
    }
    if (statusCode == 503) {
      return NoteChatException(
        kind: NoteChatErrorKind.retryable,
        statusCode: 503,
        message: errMsg ?? 'Unable to verify AI quota right now. Please retry.',
      );
    }
    return NoteChatException(
      kind: NoteChatErrorKind.failed,
      statusCode: statusCode,
      message: errMsg?.isNotEmpty == true
          ? errMsg!
          : (fallback ?? 'Failed to get chat response. Please retry.'),
    );
  }
}

final noteChatServiceProvider = Provider<NoteChatService>((ref) {
  return NoteChatService(
    supabase: ref.watch(supabaseClientProvider),
    deviceIdService: ref.watch(deviceIdServiceProvider),
  );
});
