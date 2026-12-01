import 'dart:convert';

enum NoteSourceType {
  audio,
  youtube,
  pdf,
  image,
  text,
  topic;

  static NoteSourceType fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'youtube':
        return NoteSourceType.youtube;
      case 'pdf':
        return NoteSourceType.pdf;
      case 'image':
        return NoteSourceType.image;
      case 'text':
        return NoteSourceType.text;
      case 'topic':
        return NoteSourceType.topic;
      case 'audio':
      default:
        return NoteSourceType.audio;
    }
  }

  String get label => switch (this) {
        NoteSourceType.audio => 'Audio',
        NoteSourceType.youtube => 'YouTube',
        NoteSourceType.pdf => 'PDF',
        NoteSourceType.image => 'Image',
        NoteSourceType.text => 'Text',
        NoteSourceType.topic => 'Topic',
      };
}

enum NoteStatus {
  processing,
  ready,
  failed;

  static NoteStatus fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'processing':
        return NoteStatus.processing;
      case 'failed':
        return NoteStatus.failed;
      case 'ready':
      default:
        return NoteStatus.ready;
    }
  }

  String get label => switch (this) {
        NoteStatus.processing => 'Processing',
        NoteStatus.ready => 'Ready',
        NoteStatus.failed => 'Failed',
      };
}

class ActionItemModel {
  const ActionItemModel({
    required this.id,
    required this.text,
    this.assignee,
    this.dueDate,
    this.completed = false,
  });

  final String id;
  final String text;
  final String? assignee;
  final String? dueDate;
  final bool completed;

  factory ActionItemModel.fromJson(Map<String, dynamic> json) {
    return ActionItemModel(
      id: (json['id'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
      assignee: json['assignee'] as String?,
      dueDate: json['due_date'] as String? ?? json['dueDate'] as String?,
      completed: json['completed'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'text': text,
        'assignee': assignee,
        'due_date': dueDate,
        'completed': completed,
      };
}

class FlashcardModel {
  const FlashcardModel({
    required this.id,
    required this.front,
    required this.back,
  });

  final String id;
  final String front;
  final String back;

  factory FlashcardModel.fromJson(Map<String, dynamic> json) {
    return FlashcardModel(
      id: (json['id'] ?? '').toString(),
      front: (json['front'] ?? '').toString(),
      back: (json['back'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'front': front,
        'back': back,
      };
}

class QuizQuestionModel {
  const QuizQuestionModel({
    required this.id,
    required this.question,
    required this.options,
    required this.correctOptionIndex,
    required this.explanation,
  });

  final String id;
  final String question;
  final List<String> options;
  final int correctOptionIndex;
  final String explanation;

  factory QuizQuestionModel.fromJson(Map<String, dynamic> json) {
    final rawOpts = json['options'];
    final opts = rawOpts is List
        ? rawOpts.map((e) => e.toString()).toList()
        : const <String>[];
    final idx = (json['correct_option_index'] as num?)?.toInt() ??
        (json['correctOptionIndex'] as num?)?.toInt() ??
        0;

    return QuizQuestionModel(
      id: (json['id'] ?? '').toString(),
      question: (json['question'] ?? '').toString(),
      options: opts,
      correctOptionIndex: idx.clamp(0, opts.isEmpty ? 0 : opts.length - 1),
      explanation: (json['explanation'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'question': question,
        'options': options,
        'correct_option_index': correctOptionIndex,
        'explanation': explanation,
      };
}

class VisualElementModel {
  const VisualElementModel({
    required this.type,
    required this.payload,
    required this.caption,
    required this.orderIndex,
  });

  final String type; // 'equation' | 'graph' | 'diagram'
  final String payload;
  final String caption;
  final int orderIndex;

  factory VisualElementModel.fromJson(Map<String, dynamic> json) {
    return VisualElementModel(
      type: (json['type'] ?? '').toString(),
      payload: (json['payload'] ?? '').toString(),
      caption: (json['caption'] ?? '').toString(),
      orderIndex: (json['orderIndex'] as num?)?.toInt() ??
          (json['order_index'] as num?)?.toInt() ??
          0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type,
        'payload': payload,
        'caption': caption,
        'orderIndex': orderIndex,
      };
}

class TranslationBundleModel {
  const TranslationBundleModel({
    required this.targetLanguage,
    required this.title,
    required this.summaryMarkdown,
    this.cheatSheetMarkdown,
    required this.keyTakeaways,
    required this.actionItems,
    required this.flashcards,
    required this.quizQuestions,
    this.translatedAt,
  });

  final String targetLanguage;
  final String title;
  final String summaryMarkdown;
  final String? cheatSheetMarkdown;
  final List<String> keyTakeaways;
  final List<ActionItemModel> actionItems;
  final List<FlashcardModel> flashcards;
  final List<QuizQuestionModel> quizQuestions;
  final DateTime? translatedAt;

  factory TranslationBundleModel.fromJson(Map<String, dynamic> json) {
    return TranslationBundleModel(
      targetLanguage: (json['target_language'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      summaryMarkdown: (json['summary_markdown'] ?? '').toString(),
      cheatSheetMarkdown: json['cheat_sheet_markdown'] as String?,
      keyTakeaways: _parseStringList(json['key_takeaways']),
      actionItems: _parseObjectList(json['action_items'], ActionItemModel.fromJson),
      flashcards: _parseObjectList(json['flashcards'], FlashcardModel.fromJson),
      quizQuestions:
          _parseObjectList(json['quiz_questions'], QuizQuestionModel.fromJson),
      translatedAt: json['translated_at'] is String
          ? DateTime.tryParse(json['translated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'target_language': targetLanguage,
        'title': title,
        'summary_markdown': summaryMarkdown,
        if (cheatSheetMarkdown != null)
          'cheat_sheet_markdown': cheatSheetMarkdown,
        'key_takeaways': keyTakeaways,
        'action_items': actionItems.map((e) => e.toJson()).toList(),
        'flashcards': flashcards.map((e) => e.toJson()).toList(),
        'quiz_questions': quizQuestions.map((e) => e.toJson()).toList(),
        'translated_at': translatedAt?.toUtc().toIso8601String(),
      };
}

/// Immutable domain model matching `public.notes` in `docs/BACKEND_CONTRACT.md`.
class NoteModel {
  const NoteModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.rawTranscript,
    required this.originalLanguageCode,
    required this.targetLanguage,
    required this.summaryMarkdown,
    required this.keyTakeaways,
    required this.actionItems,
    required this.flashcards,
    required this.quizQuestions,
    required this.translations,
    required this.durationSeconds,
    required this.createdAt,
    required this.updatedAt,
    required this.sourceType,
    required this.status,
    this.sourceUrl,
    this.sourceStoragePath,
    this.cheatSheetMarkdown,
    this.visualElementsJson,
    this.audioPath,
    this.errorMessage,
  });

  final String id;
  final String userId;
  final String title;
  final String rawTranscript;
  final String originalLanguageCode;
  final String targetLanguage;
  final String summaryMarkdown;
  final List<String> keyTakeaways;
  final List<ActionItemModel> actionItems;
  final List<FlashcardModel> flashcards;
  final List<QuizQuestionModel> quizQuestions;
  final Map<String, TranslationBundleModel> translations;
  final int durationSeconds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final NoteSourceType sourceType;
  final NoteStatus status;
  final String? sourceUrl;
  final String? sourceStoragePath;
  final String? cheatSheetMarkdown;
  final String? visualElementsJson;
  final String? audioPath;
  final String? errorMessage;

  List<VisualElementModel> get visualElements {
    final raw = visualElementsJson;
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => VisualElementModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Returns the storage bucket name associated with this note's uploaded media, if any.
  String? get storageBucket => switch (sourceType) {
        NoteSourceType.audio => audioPath != null ? 'audio' : null,
        NoteSourceType.pdf => sourceStoragePath != null ? 'note-pdfs' : null,
        NoteSourceType.image =>
          sourceStoragePath != null ? 'note-images' : null,
        _ => null,
      };

  String? get storageObjectPath =>
      sourceType == NoteSourceType.audio ? audioPath : sourceStoragePath;

  factory NoteModel.fromJson(Map<String, dynamic> json) {
    final rawTranslations = json['translations'];
    final translations = <String, TranslationBundleModel>{};
    if (rawTranslations is Map) {
      for (final entry in rawTranslations.entries) {
        if (entry.value is Map) {
          translations[entry.key.toString()] = TranslationBundleModel.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    String? visualJson;
    final rawVisuals = json['visual_elements_json'];
    if (rawVisuals is String) {
      visualJson = rawVisuals;
    } else if (json['visual_elements'] is List) {
      visualJson = jsonEncode(json['visual_elements']);
    }

    return NoteModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      title: (json['title'] ?? 'Untitled Note').toString(),
      rawTranscript: (json['raw_transcript'] ?? '').toString(),
      originalLanguageCode: (json['original_language_code'] ?? '').toString(),
      targetLanguage: (json['target_language'] ?? 'Auto').toString(),
      summaryMarkdown: (json['summary_markdown'] ?? '').toString(),
      keyTakeaways: _parseStringList(json['key_takeaways']),
      actionItems: _parseObjectList(json['action_items'], ActionItemModel.fromJson),
      flashcards: _parseObjectList(json['flashcards'], FlashcardModel.fromJson),
      quizQuestions:
          _parseObjectList(json['quiz_questions'], QuizQuestionModel.fromJson),
      translations: translations,
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      sourceType: NoteSourceType.fromString(json['source_type'] as String?),
      status: NoteStatus.fromString(json['status'] as String?),
      sourceUrl: json['source_url'] as String?,
      sourceStoragePath: json['source_storage_path'] as String?,
      cheatSheetMarkdown: json['cheat_sheet_markdown'] as String?,
      visualElementsJson: visualJson,
      audioPath: json['audio_path'] as String?,
      errorMessage: json['error_message'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'user_id': userId,
        'title': title,
        'raw_transcript': rawTranscript,
        'original_language_code': originalLanguageCode,
        'target_language': targetLanguage,
        'summary_markdown': summaryMarkdown,
        'key_takeaways': keyTakeaways,
        'action_items': actionItems.map((e) => e.toJson()).toList(),
        'flashcards': flashcards.map((e) => e.toJson()).toList(),
        'quiz_questions': quizQuestions.map((e) => e.toJson()).toList(),
        'translations':
            translations.map((k, v) => MapEntry<String, dynamic>(k, v.toJson())),
        'duration_seconds': durationSeconds,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'source_type': sourceType.name,
        'status': status.name,
        'source_url': sourceUrl,
        'source_storage_path': sourceStoragePath,
        'cheat_sheet_markdown': cheatSheetMarkdown,
        'visual_elements_json': visualElementsJson,
        'audio_path': audioPath,
        'error_message': errorMessage,
      };

  NoteModel copyWith({
    String? title,
    List<ActionItemModel>? actionItems,
    Map<String, TranslationBundleModel>? translations,
    NoteStatus? status,
    String? errorMessage,
  }) {
    return NoteModel(
      id: id,
      userId: userId,
      title: title ?? this.title,
      rawTranscript: rawTranscript,
      originalLanguageCode: originalLanguageCode,
      targetLanguage: targetLanguage,
      summaryMarkdown: summaryMarkdown,
      keyTakeaways: keyTakeaways,
      actionItems: actionItems ?? this.actionItems,
      flashcards: flashcards,
      quizQuestions: quizQuestions,
      translations: translations ?? this.translations,
      durationSeconds: durationSeconds,
      createdAt: createdAt,
      updatedAt: DateTime.now().toUtc(),
      sourceType: sourceType,
      status: status ?? this.status,
      sourceUrl: sourceUrl,
      sourceStoragePath: sourceStoragePath,
      cheatSheetMarkdown: cheatSheetMarkdown,
      visualElementsJson: visualElementsJson,
      audioPath: audioPath,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

List<String> _parseStringList(dynamic raw) {
  if (raw is! List) return const [];
  return raw.map((e) => e.toString()).toList();
}

List<T> _parseObjectList<T>(
  dynamic raw,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => fromJson(Map<String, dynamic>.from(e)))
      .toList();
}
