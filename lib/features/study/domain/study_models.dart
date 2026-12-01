import '../../notes/domain/note_model.dart';
import '../../quota/domain/quota_status.dart';

/// Resolved view of a [NoteModel], optionally overlaid with an active
/// [TranslationBundleModel].
class ResolvedStudyView {
  const ResolvedStudyView({
    required this.note,
    required this.activeLangCode,
    required this.title,
    required this.summaryMarkdown,
    required this.cheatSheetMarkdown,
    required this.keyTakeaways,
    required this.actionItems,
    required this.flashcards,
    required this.quizQuestions,
    required this.visualElements,
    required this.rawTranscript,
  });

  final NoteModel note;
  final String? activeLangCode; // null == Original
  final String title;
  final String summaryMarkdown;
  final String? cheatSheetMarkdown;
  final List<String> keyTakeaways;
  final List<ActionItemModel> actionItems;
  final List<FlashcardModel> flashcards;
  final List<QuizQuestionModel> quizQuestions;
  final List<VisualElementModel> visualElements;
  final String rawTranscript;

  bool get isTranslated => activeLangCode != null;

  factory ResolvedStudyView.fromNote(
    NoteModel note, {
    String? activeLangCode,
  }) {
    TranslationBundleModel? bundle;
    if (activeLangCode != null && activeLangCode.isNotEmpty) {
      bundle = note.translations[activeLangCode] ??
          note.translations.entries
              .where(
                (e) => e.key.toLowerCase() == activeLangCode.toLowerCase(),
              )
              .map((e) => e.value)
              .firstOrNull;
    }

    if (bundle == null) {
      return ResolvedStudyView(
        note: note,
        activeLangCode: null,
        title: note.title,
        summaryMarkdown: note.summaryMarkdown,
        cheatSheetMarkdown: note.cheatSheetMarkdown,
        keyTakeaways: note.keyTakeaways,
        actionItems: note.actionItems,
        flashcards: note.flashcards,
        quizQuestions: note.quizQuestions,
        visualElements: note.visualElements,
        rawTranscript: note.rawTranscript,
      );
    }

    // Preserve local `completed` checkbox states by matching action item ID
    final completedById = <String, bool>{
      for (final a in note.actionItems) a.id: a.completed,
    };
    final mergedActions = bundle.actionItems
        .map(
          (a) => ActionItemModel(
            id: a.id,
            text: a.text,
            assignee: a.assignee,
            dueDate: a.dueDate,
            completed: completedById[a.id] ?? a.completed,
          ),
        )
        .toList();

    return ResolvedStudyView(
      note: note,
      activeLangCode: bundle.targetLanguage.isNotEmpty
          ? bundle.targetLanguage
          : activeLangCode,
      title: bundle.title.isNotEmpty ? bundle.title : note.title,
      summaryMarkdown: bundle.summaryMarkdown.isNotEmpty
          ? bundle.summaryMarkdown
          : note.summaryMarkdown,
      cheatSheetMarkdown:
          bundle.cheatSheetMarkdown ?? note.cheatSheetMarkdown,
      keyTakeaways: bundle.keyTakeaways.isNotEmpty
          ? bundle.keyTakeaways
          : note.keyTakeaways,
      actionItems:
          mergedActions.isNotEmpty ? mergedActions : note.actionItems,
      flashcards:
          bundle.flashcards.isNotEmpty ? bundle.flashcards : note.flashcards,
      quizQuestions: bundle.quizQuestions.isNotEmpty
          ? bundle.quizQuestions
          : note.quizQuestions,
      visualElements: note.visualElements,
      rawTranscript: note.rawTranscript,
    );
  }
}

class NoteChatMessage {
  const NoteChatMessage({
    required this.role, // 'user' | 'assistant'
    required this.content,
    this.sources = const [],
    required this.createdAt,
  });

  final String role;
  final String content;
  final List<String> sources;
  final DateTime createdAt;

  bool get isUser => role == 'user';

  Map<String, String> toConversationHistoryItem() => <String, String>{
        'role': role,
        'content':
            content.length > 4000 ? content.substring(0, 4000) : content,
      };

  factory NoteChatMessage.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'];
    return NoteChatMessage(
      role: (json['role'] ?? 'assistant').toString(),
      content: (json['content'] ?? '').toString(),
      sources: rawSources is List
          ? rawSources.map((e) => e.toString()).toList()
          : const [],
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'role': role,
        'content': content,
        'sources': sources,
        'created_at': createdAt.toUtc().toIso8601String(),
      };
}

class PodcastResult {
  const PodcastResult({
    required this.noteId,
    required this.audioUrl,
    required this.script,
    required this.durationSeconds,
    required this.cached,
    this.quota,
  });

  final String noteId;
  final String audioUrl;
  final String script;
  final int durationSeconds;
  final bool cached;
  final QuotaStatus? quota;

  factory PodcastResult.fromJson(Map<String, dynamic> json) {
    final rawQuota = json['quota'];
    final parsedQuota = rawQuota is Map
        ? QuotaStatus.tryParse(Map<String, dynamic>.from(rawQuota))
        : null;

    return PodcastResult(
      noteId: (json['note_id'] ?? '').toString(),
      audioUrl: (json['audio_url'] ?? '').toString(),
      script: (json['script'] ?? '').toString(),
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 90,
      cached: json['cached'] == true,
      quota: parsedQuota,
    );
  }
}
