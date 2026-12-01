import 'package:hive_flutter/hive_flutter.dart';

import '../constants/app_constants.dart';

/// Opens and manages Hive boxes used for offline entitlements, notes, and chat history.
class HiveCacheService {
  static Future<void> initialize() async {
    await Hive.initFlutter();
    await Future.wait([
      Hive.openBox<dynamic>(AppConstants.entitlementsBoxName),
      Hive.openBox<dynamic>(AppConstants.notesBoxName),
      Hive.openBox<dynamic>(AppConstants.chatHistoryBoxName),
      Hive.openBox<dynamic>(AppConstants.settingsBoxName),
    ]);
  }

  static Box<dynamic> get entitlementsBox =>
      Hive.box<dynamic>(AppConstants.entitlementsBoxName);

  static Box<dynamic> get notesBox =>
      Hive.box<dynamic>(AppConstants.notesBoxName);

  static Box<dynamic> get chatHistoryBox =>
      Hive.box<dynamic>(AppConstants.chatHistoryBoxName);

  static Box<dynamic> get settingsBox =>
      Hive.box<dynamic>(AppConstants.settingsBoxName);

  /// Clears user-owned caches on Sign Out or Delete Account.
  /// Intentionally never touches `FlutterSecureStorage` (`notegenius_device_hash_v1`).
  static Future<void> clearUserData() async {
    await Future.wait([
      entitlementsBox.clear(),
      notesBox.clear(),
      chatHistoryBox.clear(),
    ]);
  }
}
