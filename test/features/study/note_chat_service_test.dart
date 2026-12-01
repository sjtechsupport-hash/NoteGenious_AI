import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/features/study/data/note_chat_service.dart';
import 'package:note_genius_ai/features/study/domain/study_models.dart';

void main() {
  const validHash =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  group('NoteChatService.buildNoteChatPayload', () {
    test('uses camelCase noteId and deviceHash and keeps up to 10 turns', () {
      final history = List<NoteChatMessage>.generate(
        14,
        (i) => NoteChatMessage(
          role: i.isEven ? 'user' : 'assistant',
          content: 'Turn $i',
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );

      final payload = NoteChatService.buildNoteChatPayload(
        noteId: 'note-123',
        question: 'What was discussed?',
        deviceHash: validHash.toUpperCase(),
        history: history,
      );

      expect(payload['noteId'], 'note-123');
      expect(payload['question'], 'What was discussed?');
      expect(payload['deviceHash'], validHash);
      final conv = payload['conversationHistory'] as List<Map<String, String>>;
      expect(conv.length, 10);
      expect(conv.first['content'], 'Turn 4');
    });

    test('trims oldest history items to stay within 64 KB payload limit', () {
      // 10 turns x 4,000 multi-byte UTF-8 chars (~12 KB each) = ~120 KB > 64 KB
      final multiByteMsg = 'अ' * 4000;
      final history = List<NoteChatMessage>.generate(
        10,
        (i) => NoteChatMessage(
          role: i.isEven ? 'user' : 'assistant',
          content: 'msg-$i:$multiByteMsg',
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      );

      final payload = NoteChatService.buildNoteChatPayload(
        noteId: 'note-123',
        question: 'Summarize key point',
        deviceHash: validHash,
        history: history,
      );

      final encodedBytes = utf8.encode(jsonEncode(payload)).length;
      expect(encodedBytes, lessThanOrEqualTo(NoteChatService.maxPayloadBytes));
      final conv = payload['conversationHistory'] as List<Map<String, String>>;
      expect(conv.length, lessThan(10));
    });
  });
}
