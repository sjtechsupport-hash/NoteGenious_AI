import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/hive_cache_service.dart';

class TargetLanguageOption {
  const TargetLanguageOption({
    required this.code,
    required this.valueForProcessNote,
    required this.label,
    required this.nativeLabel,
  });

  final String code;
  final String valueForProcessNote;
  final String label;
  final String nativeLabel;

  /// Matches `Auto` + all 15 `SUPPORTED_LANGUAGES` from
  /// `supabase/functions/translate-note/languages.ts`.
  static const List<TargetLanguageOption> all = [
    TargetLanguageOption(
      code: 'Auto',
      valueForProcessNote: 'Auto',
      label: 'Auto-detect Language',
      nativeLabel: 'Match source language',
    ),
    TargetLanguageOption(
      code: 'en',
      valueForProcessNote: 'English',
      label: 'English',
      nativeLabel: 'English',
    ),
    TargetLanguageOption(
      code: 'hi',
      valueForProcessNote: 'Hindi',
      label: 'Hindi',
      nativeLabel: 'हिंदी',
    ),
    TargetLanguageOption(
      code: 'hi-Latn',
      valueForProcessNote: 'Hinglish',
      label: 'Hinglish',
      nativeLabel: 'Hindi in Latin script',
    ),
    TargetLanguageOption(
      code: 'mr',
      valueForProcessNote: 'Marathi',
      label: 'Marathi',
      nativeLabel: 'मराठी',
    ),
    TargetLanguageOption(
      code: 'ta',
      valueForProcessNote: 'Tamil',
      label: 'Tamil',
      nativeLabel: 'தமிழ்',
    ),
    TargetLanguageOption(
      code: 'es',
      valueForProcessNote: 'Spanish',
      label: 'Spanish',
      nativeLabel: 'Español',
    ),
    TargetLanguageOption(
      code: 'fr',
      valueForProcessNote: 'French',
      label: 'French',
      nativeLabel: 'Français',
    ),
    TargetLanguageOption(
      code: 'de',
      valueForProcessNote: 'German',
      label: 'German',
      nativeLabel: 'Deutsch',
    ),
    TargetLanguageOption(
      code: 'ar',
      valueForProcessNote: 'Arabic',
      label: 'Arabic',
      nativeLabel: 'العربية',
    ),
    TargetLanguageOption(
      code: 'ja',
      valueForProcessNote: 'Japanese',
      label: 'Japanese',
      nativeLabel: '日本語',
    ),
    TargetLanguageOption(
      code: 'zh',
      valueForProcessNote: 'Chinese',
      label: 'Chinese',
      nativeLabel: '中文',
    ),
    TargetLanguageOption(
      code: 'pt',
      valueForProcessNote: 'Portuguese',
      label: 'Portuguese',
      nativeLabel: 'Português',
    ),
    TargetLanguageOption(
      code: 'it',
      valueForProcessNote: 'Italian',
      label: 'Italian',
      nativeLabel: 'Italiano',
    ),
    TargetLanguageOption(
      code: 'ru',
      valueForProcessNote: 'Russian',
      label: 'Russian',
      nativeLabel: 'Русский',
    ),
    TargetLanguageOption(
      code: 'ko',
      valueForProcessNote: 'Korean',
      label: 'Korean',
      nativeLabel: '한국어',
    ),
  ];

  static TargetLanguageOption byCodeOrValue(String? raw) {
    if (raw == null || raw.trim().isEmpty) return all.first;
    final norm = raw.trim().toLowerCase();
    for (final opt in all) {
      if (opt.code.toLowerCase() == norm ||
          opt.valueForProcessNote.toLowerCase() == norm) {
        return opt;
      }
    }
    return all.first;
  }
}

class TargetLanguageNotifier extends Notifier<TargetLanguageOption> {
  @override
  TargetLanguageOption build() {
    try {
      final saved = HiveCacheService.settingsBox
          .get(AppConstants.preferredLanguageKey) as String?;
      return TargetLanguageOption.byCodeOrValue(saved);
    } catch (_) {
      return TargetLanguageOption.all.first;
    }
  }

  Future<void> setLanguage(TargetLanguageOption option) async {
    state = option;
    try {
      await HiveCacheService.settingsBox
          .put(AppConstants.preferredLanguageKey, option.code);
    } catch (_) {}
  }
}

final targetLanguageProvider =
    NotifierProvider<TargetLanguageNotifier, TargetLanguageOption>(
  TargetLanguageNotifier.new,
);
