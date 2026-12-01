import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_constants.dart';

const String themeModeSettingKey = 'theme_mode';

String themeModeToStorage(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'system';
  }
}

ThemeMode themeModeFromStorage(String? raw) {
  switch (raw) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    case 'system':
    default:
      return ThemeMode.system;
  }
}

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    if (!Hive.isBoxOpen(AppConstants.settingsBoxName)) {
      return ThemeMode.system;
    }
    final raw = Hive.box<dynamic>(AppConstants.settingsBoxName)
        .get(themeModeSettingKey) as String?;
    return themeModeFromStorage(raw);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    if (Hive.isBoxOpen(AppConstants.settingsBoxName)) {
      await Hive.box<dynamic>(AppConstants.settingsBoxName)
          .put(themeModeSettingKey, themeModeToStorage(mode));
    }
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);
