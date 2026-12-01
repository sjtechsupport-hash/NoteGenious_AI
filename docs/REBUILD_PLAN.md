# NoteGenius AI — Flutter Frontend Rebuild Plan

> **Package ID:** `com.notegenius.note_genius_ai`  
> **Target Backend:** Live production Supabase (`kewmlxwfgzkmpayflcxc`) — **no schema or Edge Function modifications required**  
> **Contract Reference:** [`docs/BACKEND_CONTRACT.md`](./BACKEND_CONTRACT.md)

---

## Architecture & Technical Decisions

- **Pattern:** Clean feature-first layered architecture (`core/`, `features/auth/`, `features/quota/`, `features/notes/`, `features/capture/`, `features/study/`, `features/subscription/`, `features/settings/`).
- **State Management:** **Riverpod** (`flutter_riverpod` / `riverpod_annotation` or pure `AsyncNotifier` / `Notifier` providers for deterministic testing and zero magic).
- **Offline Storage (Hive):**
  - `entitlements_box` — caches latest `QuotaStatus` (`plan`, `subscription_status`, `ai_minutes_used`, `limit_minutes`, `remaining_minutes`, `reset_at`, `last_synced_at`) so the app renders entitlement & credit state instantaneously offline and on cold boot.
  - `notes_box` — caches serialized `NoteModel` objects (including `translations`, `visual_elements_json`, `cheat_sheet_markdown`, flashcards, quizzes) keyed by `note.id` for full offline reading and pending upload/retry state.
  - `chat_history_box` — persists per-note `note-chat` Q&A threads locally keyed by `note.id` (since live Postgres has no `chat_messages` table).
- **Device Anti-Farming Identity (`FlutterSecureStorage`):**
  - Key: `notegenius_device_hash_v1`.
  - Value: 64-char lowercase hex `SHA-256` of Android `Settings.Secure.ANDROID_ID` (via `android_id` package; fallback UUID persisted in `FlutterSecureStorage` on non-Android/simulator if Android ID unavailable, hashed with SHA-256 so it always satisfies `^[0-9a-f]{64}$`).
  - Sent on `get_my_quota_status`, `process-note` (`device_hash`), `note-chat` (`deviceHash`), and `sync-subscription` (`device_hash`).
- **Critical Payload Field-Name Caveats (from Backend Contract):**
  - `process-note` & `generate-podcast` expect **snake_case** `note_id` (and `process-note` expects `device_hash`).
  - `note-chat` & `translate-note` expect **camelCase** `noteId` (`note-chat` accepts `deviceHash` or `device_hash`).
  - `notes.translations` is protected by Postgres trigger `trg_protect_notes_translations` — never send `translations` in client `.update()` calls; always call `translate-note` Edge Function and refresh the note row.
  - `audio` bucket uploads **must** end in `.m4a` or `.mp4` and sit directly at `<user_id>/<filename>.m4a` (no nested subfolders).
  - Live DB has **no Realtime publication** on `notes`; poll/await `process-note` HTTP response and re-fetch `notes` on resume or pull-to-refresh.
- **Security & Secret Hygiene:**
  - `.env` stays gitignored and is loaded via `flutter_dotenv` (bundled or passed securely at build time); never commit `.env`, `android/key.properties`, `*.jks`, or `*.keystore`.

---

## Phased Delivery Plan

### Phase 1: Core Foundation, Auth, Device Identity & Offline Storage

**Goal:** Bootstrapped Flutter app with Riverpod, `.env` configuration, Supabase Auth (Google Sign-In + session persistence), `notegenius_device_hash_v1`, Hive `entitlements_box` + `notes_box`, quota fetching, and account deletion.

- **Dependencies & Configuration:**
  - Add core packages to `pubspec.yaml`: `flutter_riverpod`, `supabase_flutter`, `google_sign_in`, `hive_flutter`, `flutter_secure_storage`, `flutter_dotenv`, `crypto`, `android_id`, `uuid`, `intl`.
  - Initialize `dotenv`, `Supabase.initialize(...)`, and `Hive.initFlutter()` (`entitlements_box`, `notes_box`, `chat_history_box`) in `main.dart` / `bootstrap.dart`.
- **Device Hash Service (`DeviceIdentityService`):**
  - Read `notegenius_device_hash_v1` from `FlutterSecureStorage`.
  - If absent, fetch `AndroidId().getId()`, compute lowercase `sha256` hex (`^[0-9a-f]{64}$`), and persist in `FlutterSecureStorage`.
- **Auth Feature (`AuthRepository` + `AuthController`):**
  - Google Sign-In (`google_sign_in`) exchanging ID token via `supabase.auth.signInWithIdToken(provider: OAuthProvider.google, idToken: ..., accessToken: ...)`.
  - Email/password fallback sign-in/sign-up if needed, plus auth state stream routing (`SignInScreen` <-> `HomeShell`).
  - `deleteAccount()` invoking `delete-account` Edge Function, clearing Hive boxes (`entitlements_box`, `notes_box`, `chat_history_box`), signing out Google/Supabase, while keeping `notegenius_device_hash_v1` intact in `FlutterSecureStorage`.
- **Quota & Entitlement Foundation (`QuotaRepository` + `QuotaNotifier`):**
  - Hydrate immediately from Hive `entitlements_box`.
  - Call `supabase.rpc('get_my_quota_status', params: {'p_device_hash': deviceHash})` and persist to `entitlements_box`.
  - Handle `QuotaStatus` model (`plan`, `tier`, `aiMinutesUsed`, `limitMinutes`, `remainingMinutes`, `resetAt`, `subscriptionStatus`).
- **Verification / Exit Criteria:**
  - Unit tests for `DeviceIdentityService` (64-char lowercase hex invariant & secure storage caching), `QuotaStatus.fromJson` (free & pro shapes), and `entitlements_box` cache hydration.
  - Widget test for Auth gate routing and Settings delete-account confirmation flow (with mocked `SupabaseClient`).
  - `flutter analyze` and `flutter test` pass with zero errors.

---

### Phase 2: Foreground Audio Recording, Multimodal Upload & Note Creation

**Goal:** End-to-end capture pipeline supporting background-safe microphone recording, PDF/Image/YouTube/Text/Topic ingestion, Storage upload, `process-note` execution, and error/quota reconciliation.

- **Android Manifest & Foreground Mic Service:**
  - Configure `android/app/src/main/AndroidManifest.xml` with:
    - `RECORD_AUDIO`, `INTERNET`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `POST_NOTIFICATIONS` (Android 13+), `WAKE_LOCK`.
    - Service declaration (`android:foregroundServiceType="microphone"`) for `flutter_foreground_task` / `record`.
  - Configure `minSdk` compatibility in `android/app/build.gradle.kts` as required by audio/RevenueCat/secure-storage plugins.
- **Audio Recording Pipeline (`AudioRecorderController`):**
  - Record AAC-LC `.m4a` (`AudioEncoder.aacLc`, 44.1 kHz, ~64–96 kbps to keep long lectures well under the 25 MB server limit).
  - Start/update/stop foreground notification during active recording so OS does not kill mic capture when screen locks or app backgrounds.
  - Track elapsed `duration_seconds` accurately; enforce client-side 25 MB pre-upload check.
- **Multimodal Capture & Storage Upload (`CaptureRepository`):**
  - **Audio:** upload `<userId>/<noteId>.m4a` to `audio` bucket.
  - **PDF:** `file_picker` (`application/pdf`, `<= 15 MB`), upload `<userId>/<noteId>.pdf` to `note-pdfs` bucket.
  - **Image:** `image_picker` (`jpg`/`png`/`webp`, `<= 5 MB`), upload `<userId>/<noteId>.<ext>` to `note-images` bucket.
  - **YouTube:** client URL validation (`youtube.com` / `youtu.be`), canonical check.
  - **Text (`1..25,000` chars) & Topic (`1..500` chars):** validated inline before submission.
- **Note Creation & `process-note` Orchestration:**
  - Pre-insert `notes` row with `id` (UUID), `user_id`, `title: 'Generating note...'`, `raw_transcript: ''`, `original_language_code: 'auto'`, `target_language`, `source_type`, `duration_seconds`, `audio_path` / `source_storage_path` / `source_url`, `status: 'processing'`.
  - Invoke `process-note` with `note_id`, `device_hash`, `input_type`, `target_language`, and type-specific fields (`storage_path`, `source_url`, `text_content`, `topic`).
  - Handle responses cleanly:
    - `200` `status: "ready"` -> fetch full `notes` row, cache in `notes_box`, refresh `QuotaNotifier`.
    - `200` `status: "processing"` or `503` with `retry_after` -> schedule bounded backoff poll/retry.
    - `403` `code: "quota_exceeded"` or `"device_hash_required"` -> surface paywall trigger / clear message; clean up orphaned `processing` row if needed.
    - Audio `status: "failed"` -> keep failed note with "Retry Processing" action (audio already in `audio` bucket).
    - Multimodal failure -> backend deletes `processing` row and refunds quota; offer immediate retry from local draft state.
- **Verification / Exit Criteria:**
  - Unit tests for `NoteCreationRequest` serialization (verifying `note_id`, `device_hash`, filename regex `^[a-zA-Z0-9._-]+$`, 25 MB / 15 MB / 5 MB size guards).
  - Unit tests for `process-note` retry/503/403 state transitions.
  - Widget tests for Capture sheet (Audio, PDF, Image, YouTube, Text, Topic tabs) and recording timer/foreground state UI.

---

### Phase 3: Study Workspace, Offline Note Sync, AI Chat, Translation & PDF Export

**Goal:** Complete offline-first study experience: library list, rich note detail (Summary + LaTeX/Graph/SVG Visuals, Cheat Sheet, Takeaways, Action Items, Flashcards, Quiz), grounded AI chat, multilingual translation, and PDF export.

- **Offline-First `NotesRepository` & Sync:**
  - Read `notes_box` immediately on app start; background-sync `supabase.from('notes').select().order('created_at', ascending: false)`.
  - Parse `visual_elements_json` (`jsonDecode` -> `List<VisualElement>`), `key_takeaways`, `action_items`, `flashcards`, `quiz_questions`, `translations`.
  - Support local search/filtering, delete note (`supabase.from('notes').delete()` + storage cleanup if applicable + `notes_box` removal), and action-item completion toggle persisted via `notes` `UPDATE` (without touching `translations`).
- **Note Detail & Study Tabs:**
  - **Summary Tab:** `flutter_markdown` / `gpt_markdown` + `flutter_math_fork` for LaTeX equations, `fl_chart` for `graph` visual elements, and `flutter_svg` for sanitized inline SVG `diagram` elements.
  - **Cheat Sheet Tab:** renders `cheat_sheet_markdown` (or translated bundle's `cheat_sheet_markdown`).
  - **Takeaways & Action Items Tab:** bulleted takeaways + checkable action items with `assignee` and `due_date`.
  - **Flashcards Tab:** interactive flip-card deck with mastery tracking.
  - **Quiz Tab:** 4-option MCQ flow validating `correct_option_index` (`0..3`) and showing `explanation` + score summary.
  - **Transcript Tab:** verbatim `raw_transcript` with copy/search.
- **AI Note Chat (`NoteChatController`):**
  - Load/save `ChatMessage` history per `note.id` in Hive `chat_history_box`.
  - Call `note-chat` with camelCase `noteId`, `question`, `deviceHash`, and last 10 `conversationHistory` turns.
  - Display grounded `answer` + expandable `sources` chips; decrement/refresh quota on success and handle `403 quota_exceeded` by opening paywall.
- **Multilingual Translation (`TranslationController`):**
  - Language picker supporting all 15 `SUPPORTED_LANGUAGES` (`en`, `hi`, `hi-Latn`, `mr`, `ta`, `es`, `fr`, `de`, `ar`, `ja`, `zh`, `pt`, `it`, `ru`, `ko`).
  - Call `translate-note` with camelCase `noteId`, `targetLanguage`, optional `forceRefresh` (Pro only).
  - Switch active view between Original and any cached/newly translated language; merge returned `translations` map into `notes_box`.
  - Handle `403 translation_limit_reached` cleanly with Pro upgrade prompt.
- **PDF Export (`PdfExportService`):**
  - Generate formatted multi-section study PDF (`pdf` + `printing` / `share_plus`) containing active language Title, Summary, Cheat Sheet, Key Takeaways, Action Items, Flashcards, and Quiz Q&A, plus share/save sheet.
- **Verification / Exit Criteria:**
  - Unit tests for `NoteModel` / `TranslationBundle` / `VisualElement` JSON parsing, `note-chat` request/response mapping, and `PdfExportService` non-empty PDF byte generation.
  - Widget tests for Flashcard flip, Quiz answer evaluation, Language switcher, and Chat message rendering.

---

### Phase 4: RevenueCat Paywall, Pro Revision Podcasts, Polish & Release Readiness

**Goal:** Monetization via RevenueCat (`purchases_flutter`), Pro AI Revision Podcast player (`generate-podcast`), UX/accessibility polish, and Android release verification.

- **RevenueCat Integration (`SubscriptionRepository`):**
  - Configure `purchases_flutter` at login with `PurchasesConfiguration(apiKey)..appUserID = supabaseUser.id` (critical: RevenueCat `appUserID` must match Supabase UUID so `revenuecat-webhook` and `sync-subscription` reconcile to the right user).
  - Listen to `Purchases.addCustomerInfoUpdateListener` -> trigger `sync-subscription` Edge Function (`{ "force": true, "device_hash": deviceHash }`) on entitlement change and update `entitlements_box` + `QuotaNotifier`.
  - Respect backend 15s cooldown for passive foreground syncs (`force: false`).
  - Build Paywall UI (Pro benefits: 300 AI credits/month, unlimited translation languages, AI Revision Podcasts, translation refresh) + Restore Purchases button.
- **AI Revision Podcast Player (`PodcastController`):**
  - Pro-gated UI on Note Detail (upsells to Paywall for Free users without wasting a network call, while still honoring server `403 PRO_REQUIRED`).
  - Call `generate-podcast` with snake_case `note_id` and active `language`.
  - Handle `409 generation_in_progress` with friendly wait/retry banner.
  - Stream/download `audio_url` (1-hour signed WAV URL) via `just_audio` with play/pause, scrub, playback speed (`1.0x`, `1.25x`, `1.5x`), and synchronized/expandable spoken `script` viewer.
  - Update `QuotaNotifier` from returned `quota` object on fresh generation (or refresh RPC on cache hit).
- **Polish, Accessibility & Release Checks:**
  - Empty/loading/offline/error states across all screens, semantic labels, 48dp touch targets, dark/light Material 3 theming.
  - Verify `flutter analyze` zero warnings/errors, full unit + widget test suite passing.
  - Verify Android release build configuration (`com.notegenius.note_genius_ai`, ProGuard rules if needed, signing config referencing gitignored `key.properties` only locally).
- **Verification / Exit Criteria:**
  - Unit tests for `SubscriptionRepository` (sync payload, cooldown behavior, `entitlements_box` persistence) and `PodcastController` (`403 PRO_REQUIRED`, `409 generation_in_progress`, `200` cached vs fresh state).
  - Full `flutter test` & `flutter analyze` green before any APK/AAB build.
