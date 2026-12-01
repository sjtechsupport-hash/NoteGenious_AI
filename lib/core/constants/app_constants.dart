/// Application-wide constants aligned with `docs/BACKEND_CONTRACT.md`.
abstract final class AppConstants {
  static const String appName = 'NoteGenius AI';
  static const String packageId = 'com.notegenius.note_genius_ai';

  // FlutterSecureStorage keys
  static const String deviceHashStorageKey = 'notegenius_device_hash_v1';

  // Native platform channel
  static const String deviceMethodChannel =
      'com.notegenius.note_genius_ai/device';

  // Hive box names
  static const String entitlementsBoxName = 'entitlements_box';
  static const String notesBoxName = 'notes_box';
  static const String chatHistoryBoxName = 'chat_history_box';

  // Hive keys
  static const String cachedQuotaKey = 'cached_quota_status';
  static const String cachedNotesListKey = 'cached_notes_list';

  // Legal URLs
  static const String privacyPolicyUrl =
      'https://sjtechsupport-hash.github.io/privacy.html';
  static const String termsOfServiceUrl =
      'https://sjtechsupport-hash.github.io/terms.html';

  // Quota defaults
  static const int freeCreditLimit = 15;
  static const int proCreditLimit = 300;
  static const String proEntitlementId = 'pro';

  // Edge Function & RPC names
  static const String rpcGetMyQuotaStatus = 'get_my_quota_status';
  static const String fnSyncSubscription = 'sync-subscription';
  static const String fnDeleteAccount = 'delete-account';
  static const String fnProcessNote = 'process-note';
  static const String fnNoteChat = 'note-chat';
  static const String fnTranslateNote = 'translate-note';
  static const String fnGeneratePodcast = 'generate-podcast';
}
