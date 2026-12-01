# NoteGenius AI — Live Backend Contract

> **Project Ref:** `kewmlxwfgzkmpayflcxc`  
> **Base URL:** `https://kewmlxwfgzkmpayflcxc.supabase.co`  
> **Android Package / Application ID:** `com.notegenius.note_genius_ai`  
> **Source of Truth:** Live production Postgres inspection (`--read-only`) and deployed Edge Functions in [`supabase/functions/`](../supabase/functions/).

---

## 1. Environment & Client Configuration

- **Required Client `.env` Keys** (loaded via `flutter_dotenv`; never commit `.env`):
  - `SUPABASE_URL` — `https://kewmlxwfgzkmpayflcxc.supabase.co`
  - `SUPABASE_ANON_KEY` — Supabase publishable/anon key
  - `GOOGLE_WEB_CLIENT_ID` (if used by `google_sign_in` for Supabase ID token exchange)
  - `REVENUECAT_ANDROID_API_KEY` (RevenueCat public Android SDK key)
- **Authentication:**
  - All Edge Functions (except `revenuecat-webhook`) validate the user JWT via `Authorization: Bearer <access_token>` and `apikey: <anon_key>` using `supabase.auth.getUser()`.
  - Mobile clients do **not** send a browser `Origin` header. If an `Origin` header is present, Edge Functions enforce `ALLOWED_ORIGINS`:
    - `https://notegenius.ai`
    - `https://www.notegenius.ai`
    - `https://note-genius-ai.com`
    - `https://www.note-genius-ai.com`
- **Device Hash (`device_hash` / `p_device_hash`) Anti-Farming Contract:**
  - Required for **Free** tier AI credit checks and consumption.
  - Format enforced by Postgres (`consume_ai_quota`, `get_my_quota_status`) and `sync-subscription`: **64-character lowercase hexadecimal string** matching `^[0-9a-f]{64}$` (i.e., SHA-256 hex digest of Android ID).
  - Stored locally in `FlutterSecureStorage` under key `notegenius_device_hash_v1`.
  - If missing or invalid on the Free tier:
    - `consume_ai_quota` returns `allowed: false`, `code: "device_hash_required"`.
    - `get_my_quota_status` reports `ai_minutes_used: 15`, `remaining_minutes: 0` (to match `consume_ai_quota` rejection).

---

## 2. Database Schema (`public`)

All 4 tables in `public` have **Row-Level Security (RLS) enabled** (`relrowsecurity = true`, `relforcerowsecurity = false`). There are **no custom PostgreSQL enum types** in `public`; status/tier/type columns use `text` with `CHECK` constraints. There is **no `chat_messages` table**; chat history is persisted client-side and passed per request to `note-chat`.

### 2.1 `public.profiles`

| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — | **PK**, FK -> `auth.users(id) ON DELETE CASCADE` |
| `plan` | `text` | `NO` | `'free'::text` | `CHECK (plan = ANY (ARRAY['free', 'pro']))` |
| `ai_minutes_used` | `integer` (`int4`) | `NO` | `0` | `CHECK (ai_minutes_used >= 0)` |
| `ai_minutes_reset_at` | `timestamptz` | `NO` | `(date_trunc('month', now() AT TIME ZONE 'utc') + '1 mon'::interval) AT TIME ZONE 'utc'` | Monthly reset boundary (Pro) |
| `subscription_status` | `text` | `NO` | `'inactive'::text` | e.g. `inactive`, `active`, `grace_period`, `expired`, `cancelled` |
| `created_at` | `timestamptz` | `NO` | `now()` | |
| `updated_at` | `timestamptz` | `NO` | `now()` | Trigger `set_profiles_updated_at` (`handle_updated_at()`) |
| `subscription_updated_at` | `timestamptz` | `YES` | `null` | Monotonic guard against stale RC snapshots |
| `subscription_tier` | `text` | `NO` | `'free'::text` | `CHECK (subscription_tier = ANY (ARRAY['free', 'pro']))` |
| `subscription_expires_at` | `timestamptz` | `YES` | `null` | Checked by quota RPCs if non-null |
| `billing_cycle_anchor` | `timestamptz` | `YES` | `null` | Anchor timestamp for Pro monthly reset math |
| `revenuecat_app_user_id` | `text` | `YES` | `null` | Case-sensitive RC App User ID |

- **RLS Policies (`authenticated`):**
  - `SELECT`: `Users can view their own profile` — `(auth.uid() = id)`
  - No `INSERT`/`UPDATE`/`DELETE` policies for `authenticated` (managed by `auth.users` trigger `on_auth_user_created`, `upsert_subscription_state`, `consume_ai_quota`, `refund_ai_quota`, and `delete-account`).

### 2.2 `public.notes`

| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `id` | `uuid` | `NO` | `gen_random_uuid()` | **PK** |
| `user_id` | `uuid` | `NO` | — | FK -> `auth.users(id) ON DELETE CASCADE` |
| `title` | `text` | `NO` | — | Set initial placeholder on insert (e.g. `'Processing...'`) |
| `raw_transcript` | `text` | `NO` | — | Set `''` on initial insert before processing |
| `original_language_code` | `text` | `NO` | — | BCP-47 tag (e.g. `'en'`, `'hi'`, `'hi-Latn'`; set `'auto'` or `''` on insert) |
| `target_language` | `text` | `NO` | — | Requested output language or `'Auto'` |
| `summary_markdown` | `text` | `NO` | `''::text` | GFM executive summary |
| `key_takeaways` | `jsonb` | `NO` | `'[]'::jsonb` | `string[]` (3–6 items) |
| `action_items` | `jsonb` | `NO` | `'[]'::jsonb` | `Array<{id, text, assignee, due_date}>` |
| `flashcards` | `jsonb` | `NO` | `'[]'::jsonb` | `Array<{id, front, back}>` |
| `quiz_questions` | `jsonb` | `NO` | `'[]'::jsonb` | `Array<{id, question, options[4], correct_option_index, explanation}>` |
| `translations` | `jsonb` | `NO` | `'{}'::jsonb` | Map `<langCode>: TranslationBundle`; **client writes blocked by trigger** |
| `duration_seconds` | `integer` (`int4`) | `NO` | `0` | Audio duration in seconds (used for credit calculation) |
| `created_at` | `timestamptz` | `NO` | `now()` | |
| `updated_at` | `timestamptz` | `NO` | `now()` | Trigger `set_notes_updated_at` |
| `source_type` | `text` | `NO` | `'audio'::text` | `CHECK (source_type = ANY (ARRAY['audio', 'youtube', 'pdf', 'image', 'text', 'topic']))` |
| `source_url` | `text` | `YES` | `null` | Canonical YouTube URL for `youtube` |
| `source_storage_path` | `text` | `YES` | `null` | `<user_id>/<filename>` for `pdf` or `image` |
| `cheat_sheet_markdown` | `text` | `YES` | `null` | Concise exam cheat sheet GFM |
| `visual_elements_json` | `text` | `YES` | `null` | JSON-encoded `VisualElement[]` string (or `null`) |
| `audio_path` | `text` | `YES` | `null` | `<user_id>/<filename>` in `audio` bucket (must end in `.m4a` or `.mp4`) |
| `status` | `text` | `NO` | `'ready'::text` | `CHECK (status = ANY (ARRAY['processing', 'ready', 'failed']))` |
| `error_message` | `text` | `YES` | `null` | Holds error text on `failed`, or `lease:<uuid>:<iso>` while `processing` |

- **Indexes:**
  - `notes_pkey` (`id`)
  - `idx_notes_user_id_created_at` (`user_id`, `created_at DESC`)
  - `idx_notes_user_id_status` (`user_id`, `status`)
  - `idx_notes_user_id_audio_path_unique` (`UNIQUE (user_id, audio_path) WHERE audio_path IS NOT NULL`)
- **Triggers:**
  - `set_notes_updated_at`: `BEFORE UPDATE` -> `handle_updated_at()`
  - `trg_protect_notes_translations`: `BEFORE UPDATE` -> `protect_notes_translations_column()` — silently reverts any `translations` column mutation unless executed by `service_role`, `postgres`, or `supabase_admin`.
- **RLS Policies (`authenticated`):**
  - `SELECT`: `(auth.uid() = user_id)`
  - `INSERT`: `WITH CHECK (auth.uid() = user_id)`
  - `UPDATE`: `USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id)`
  - `DELETE`: `(auth.uid() = user_id)`
- **Realtime Publications:** None (`pg_publication_tables` is empty). Clients must poll or wait for `process-note` HTTP completion + pull-to-refresh.

### 2.3 `public.device_trials`

| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `id` | `uuid` | `NO` | `gen_random_uuid()` | **PK** |
| `user_id` | `uuid` | `YES` | `null` | FK -> `auth.users(id) ON DELETE SET NULL` |
| `device_hash` | `text` | `NO` | — | **UNIQUE** (`device_trials_device_hash_key`) |
| `free_minutes_used` | `integer` (`int4`) | `NO` | `0` | `CHECK (free_minutes_used >= 0)` |
| `free_trial_completed` | `boolean` | `NO` | `false` | `true` once `free_minutes_used >= 15` |
| `created_at` | `timestamptz` | `NO` | `now()` | |
| `updated_at` | `timestamptz` | `NO` | `now()` | Trigger `set_device_trials_updated_at` |

- **RLS Policies (`authenticated`):**
  - `SELECT`: `device_trials own read` — `(auth.uid() = user_id)`

### 2.4 `public.usage_logs`

| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `id` | `uuid` | `NO` | `gen_random_uuid()` | **PK** |
| `user_id` | `uuid` | `NO` | — | FK -> `auth.users(id) ON DELETE CASCADE` |
| `feature` | `text` | `NO` | — | `CHECK (feature = ANY (ARRAY['process-note', 'chat-note', 'note-chat', 'translate', 'podcast']))` |
| `minutes_consumed` | `integer` (`int4`) | `NO` | — | `CHECK (minutes_consumed >= 0)` |
| `note_id` | `uuid` | `YES` | `null` | FK -> `notes(id) ON DELETE SET NULL` |
| `created_at` | `timestamptz` | `NO` | `now()` | |

- **Indexes:** `usage_logs_pkey` (`id`), `idx_usage_logs_user_id_created_at` (`user_id`, `created_at DESC`)
- **RLS Policies (`authenticated`):**
  - `SELECT`: `Users can view their own usage logs` — `(auth.uid() = user_id)`

### 2.5 Auth Trigger

- `on_auth_user_created` (`AFTER INSERT ON auth.users`): calls `public.handle_new_user_profile()`, inserting `(id)` into `public.profiles` (`ON CONFLICT DO NOTHING`).

---

## 3. Custom RPC Functions (`public`)

### 3.1 `get_my_quota_status` (Client-Callable)

- **Signature:** `public.get_my_quota_status(p_device_hash text DEFAULT NULL::text) RETURNS jsonb`
- **Security:** `SECURITY DEFINER`, `SET search_path TO 'public', 'pg_temp'`
- **Execute ACL:** `postgres`, `authenticated`, `service_role`
- **Behavior:**
  - Uses `auth.uid()`; raises `'Unauthorized'` if null. Upserts `profiles(id)` if missing and locks row (`FOR UPDATE`).
  - **Pro (`(plan = 'pro' OR tier = 'pro') AND (subscription_expires_at IS NULL OR subscription_expires_at > now)`):**
    - Limit = `300` credits/month.
    - Advances `ai_minutes_reset_at` in 1-month increments from `billing_cycle_anchor` and resets `ai_minutes_used = 0` when `now >= ai_minutes_reset_at`.
  - **Free:**
    - Limit = `15` one-time credits per physical device.
    - If `p_device_hash` matches `^[0-9a-f]{64}$` (after `lower(trim(...))`): reads `device_trials` for `device_hash`:
      - Not found -> `ai_minutes_used = 0`
      - Found & `user_id = auth.uid()` -> `ai_minutes_used = free_minutes_used`
      - Found & owned by another/deleted user (`user_id != auth.uid()` or `null`) -> `ai_minutes_used = 15` (prevents trial farming and avoids leaking exact counter).
    - If `p_device_hash` is null or invalid -> `ai_minutes_used = 15`.
- **Return Shape (`jsonb`):**
  ```json
  {
    "plan": "free" | "pro",
    "tier": "free" | "pro",
    "ai_minutes_used": 0,
    "limit_minutes": 15,
    "remaining_minutes": 15,
    "minutes_left": 15,
    "reset_at": null | "2026-01-01T00:00:00Z",
    "subscription_status": "inactive"
  }
  ```

### 3.2 `consume_ai_quota` (`service_role` Only)

- **Signature:** `public.consume_ai_quota(p_user_id uuid, p_feature text, p_minutes integer, p_note_id uuid DEFAULT NULL, p_device_hash text DEFAULT NULL) RETURNS jsonb`
- **Execute ACL:** `postgres`, `service_role` (NOT callable directly by `authenticated`)
- **Behavior:**
  - Pro: checks/resets 300-credit monthly quota; returns `{ "allowed": false, "code": "quota_exceeded", ... }` if insufficient; otherwise increments `profiles.ai_minutes_used` and logs to `usage_logs`.
  - Free: requires valid 64-char hex `p_device_hash` (else `{ "allowed": false, "code": "device_hash_required", ... }`). Inserts `device_trials` row on first use (`ON CONFLICT (device_hash) DO NOTHING`), then atomically updates `free_minutes_used` if `user_id = p_user_id AND free_minutes_used + p_minutes <= 15 AND NOT free_trial_completed`. Logs to `usage_logs`.

### 3.3 `refund_ai_quota` (`service_role` Only)

- **Signature:** `public.refund_ai_quota(p_user_id uuid, p_note_id uuid DEFAULT NULL, p_device_hash text DEFAULT NULL, p_minutes integer DEFAULT NULL) RETURNS jsonb`
- **Execute ACL:** `postgres`, `service_role`
- **Behavior:** Finds the most recent `usage_logs` row matching `(p_user_id, p_note_id)`, deletes it, decrements `profiles.ai_minutes_used` (if `> 0`), and if a valid `p_device_hash` is passed, decrements `device_trials.free_minutes_used` and recomputes `free_trial_completed`. Returns `{ "refunded": boolean, "credits_refunded": integer }`. *(Note: `p_minutes` parameter is accepted for signature compatibility; actual refund amount is read from `usage_logs.minutes_consumed`.)*

### 3.4 `reserve_translation_slot` (`service_role` Only)

- **Signature:** `public.reserve_translation_slot(p_note_id uuid, p_user_id uuid, p_target_lang text, p_is_pro boolean, p_force_refresh boolean DEFAULT false) RETURNS jsonb`
- **Execute ACL:** `postgres`, `service_role`
- **Behavior:** Locks `notes` row (`FOR UPDATE`). If translation already exists: returns cached unless `p_force_refresh = true AND p_is_pro = true AND _refresh_count < 2`. For new languages on Free (`NOT p_is_pro`), blocks at `>= 3` existing languages (`{ "allowed": false, "limit_reached": true }`).

### 3.5 `upsert_subscription_state` (`service_role` Only)

- **Signature:** `public.upsert_subscription_state(p_user_id uuid, p_plan text, p_subscription_status text, p_observed_at timestamptz, p_rc_app_user_id text DEFAULT NULL) RETURNS jsonb`
- **Execute ACL:** `postgres`, `service_role`
- **Behavior:** Monotonic upsert into `profiles` guarded by `subscription_updated_at IS NULL OR subscription_updated_at < excluded.subscription_updated_at`. On Free -> Pro transition, sets `billing_cycle_anchor = p_observed_at`, `ai_minutes_used = 0`, and `ai_minutes_reset_at = p_observed_at + interval '1 month'`. Returns `{ "applied": boolean, "plan": ..., "tier": ..., "subscription_status": ..., "subscription_updated_at": ... }`.

---

## 4. Storage Buckets & RLS Policies

All 4 buckets are **private** (`public = false`).

| Bucket ID | Max Size | Allowed MIME Types | Path Convention | Client (`authenticated`) Policies |
| --- | --- | --- | --- | --- |
| `audio` | `26,214,400` bytes (25 MiB) | `audio/mp4`, `audio/m4a`, `audio/x-m4a`, `audio/wav`, `audio/x-wav`, `audio/mpeg`, `audio/aac` | `<user_id>/<filename>.m4a` *(must end in `.m4a` or `.mp4` for `process-note`)* | `SELECT`, `INSERT`, `UPDATE`, `DELETE` when `(storage.foldername(name))[1] = auth.uid()::text` |
| `note-images` | `5,242,880` bytes (5 MiB) | `image/jpeg`, `image/png`, `image/webp` | `<user_id>/<filename>.(jpg\|png\|webp)` | `SELECT`, `INSERT`, `UPDATE`, `DELETE` when `(storage.foldername(name))[1] = auth.uid()::text` |
| `note-pdfs` | `15,728,640` bytes (15 MiB) | `application/pdf` | `<user_id>/<filename>.pdf` | `SELECT`, `INSERT`, `UPDATE`, `DELETE` when `(storage.foldername(name))[1] = auth.uid()::text` |
| `note-podcasts` | `26,214,400` bytes (25 MiB) | `audio/mpeg`, `audio/mp3`, `audio/mp4`, `audio/wav`, `text/plain` | `<user_id>/<note_id>[_<lang>].(wav\|txt)` | `SELECT` only when `(storage.foldername(name))[1] = auth.uid()::text` (Edge Function writes via `service_role`) |

> **Important Path Validation Rule:** `process-note` validates `isValidUserStoragePath(path, user.id)`: `path` must start with `<user_id>/`, contain no `..` or `\`, and the filename segment after `<user_id>/` must match `^[a-zA-Z0-9._-]+$` (no nested subdirectories).

---

## 5. Edge Functions Contract (`/functions/v1/<name>`)

All Edge Functions respond to `OPTIONS` with `200 "ok"` + CORS headers and reject non-`POST` methods with `405`.

---

### 5.1 `process-note`

Synthesizes structured study notes from audio or multimodal inputs (`pdf`, `image`, `youtube`, `text`, `topic`).

- **Auth:** `Authorization: Bearer <jwt>` (validated via `userClient.auth.getUser()`).
- **Precondition:** Client must first insert a `notes` row owned by `user.id` (e.g. `status: 'processing'`, `source_type`, `duration_seconds`, `audio_path` or `source_storage_path` / `source_url`, `target_language`).
- **Request JSON:**
  ```json
  {
    "note_id": "uuid (required)",
    "target_language": "string (optional, defaults to note.target_language or 'Auto')",
    "device_hash": "64-char lowercase hex string (required for Free tier)",
    "input_type": "audio | pdf | image | youtube | text | topic (optional, defaults to note.source_type or 'audio')",
    "storage_path": "string (optional override for pdf/image: '<user_id>/<filename>')",
    "source_url": "string (optional override for youtube)",
    "text_content": "string (required when input_type == 'text', 1..25000 chars)",
    "topic": "string (required when input_type == 'topic', 1..500 chars)"
  }
  ```
- **Input Validation & Quota Cost:**
  - `audio`: reads `note.audio_path` (must end in `.m4a` or `.mp4`, `<= 25 MB`). Acquires atomic per-note lease (`notes.error_message = "lease:<uuid>:<iso>"`, 4-min TTL). Cost = `max(1, ceil(note.duration_seconds / 60))` credits.
  - `pdf`: downloads from `note-pdfs`, validates `%PDF-` magic bytes, `1 byte..15 MB`. Cost = `2` credits.
  - `image`: downloads from `note-images`, validates JPEG/PNG/WEBP magic bytes, `1 byte..5 MB`. Cost = `1` credit.
  - `youtube`: validates `https://` host in `{youtube.com, www.youtube.com, m.youtube.com, youtu.be}`, extracts captions or falls back to Gemini native YouTube URI. Cost = `2` credits.
  - `text`: trimmed `1..25,000` chars. Cost = `1` credit.
  - `topic`: `1..500` chars. Cost = `1` credit.
- **Success Responses (`200`):**
  - Already ready (idempotent): `{ "status": "ready", "note_id": "...", "idempotent": true }`
  - Active lease in flight (audio): `{ "status": "processing", "note_id": "...", "message": "Note synthesis in progress by active worker." }`
  - Audio completed: `{ "status": "ready", "note_id": "..." }` (full fields persisted in `public.notes`)
  - Multimodal completed:
    ```json
    {
      "status": "ready",
      "note_id": "...",
      "source_type": "pdf|image|youtube|text|topic",
      "title": "...",
      "raw_transcript": "...",
      "original_language_code": "en",
      "target_language": "English",
      "summary_markdown": "...",
      "cheat_sheet_markdown": "... | null",
      "visual_elements": [
        { "type": "equation|graph|diagram", "payload": "...", "caption": "...", "orderIndex": 0 }
      ],
      "key_takeaways": ["..."],
      "action_items": [{ "id": "uuid", "text": "...", "assignee": null, "due_date": null }],
      "flashcards": [{ "id": "uuid", "front": "...", "back": "..." }],
      "quiz_questions": [{ "id": "uuid", "question": "...", "options": ["a","b","c","d"], "correct_option_index": 0, "explanation": "..." }]
    }
    ```
  > **Note:** On audio synthesis, `notes.cheat_sheet_markdown` is not written in the audio update query (only `visual_elements_json`, `summary_markdown`, etc.), whereas multimodal writes both `cheat_sheet_markdown` and `visual_elements_json`.
- **Error & Failure Behavior:**
  - `400`: Invalid JSON, missing `note_id`, unsupported `input_type`, invalid file/text/topic/YouTube URL.
  - `401`: Invalid/expired JWT.
  - `403`: `origin_not_allowed`, path ownership violation, or quota exceeded (`code: "quota_exceeded"`, `tier`, `plan`, `minutes_left`, `remaining_minutes`, `limit_minutes`, `reset_at`, optional `note_id`).
  - `404`: Note or uploaded PDF/image not found.
  - `429`: Multimodal Gemini rate limit (`GeminiQuotaError`).
  - `500` / `503`: DB/Auth/memory-slot transient failure (`503` includes `retry_after: 5..240`).
  - **Failure Persistence:**
    - Audio failure after quota deduction calls `refund_ai_quota` and updates `notes` row to `status: 'failed'`, `error_message: safeMsg` (note: audio catch returns HTTP `200` `{ "status": "failed", "note_id": "...", "error": "..." }` if DB update commits, or `503` if unresolved).
    - Multimodal AI/save failure after quota deduction calls `refund_ai_quota` and **deletes** the `processing` row from `notes`, returning `500`/`429` `{ "status": "failed", "note_id": "...", "error": "...", "debug_reason": "..." }`.

---

### 5.2 `note-chat`

Grounded RAG Q&A over a single note using `gemini-embedding-001` top-4 chunks.

- **Auth:** `Authorization: Bearer <jwt>`
- **Payload Limit:** `65,536` bytes.
- **Request JSON:**
  ```json
  {
    "noteId": "uuid (required, camelCase)",
    "question": "string (required, 1..2000 chars)",
    "deviceHash": "64-char hex (or snake_case 'device_hash'; required for Free tier)",
    "conversationHistory": [
      { "role": "user | assistant | system", "content": "string (truncated to 4000 chars, max last 10 items)" }
    ]
  }
  ```
- **Quota Cost:** `1` AI credit (`p_feature: "chat-note"`), **not refunded** if Gemini fails.
- **Success Response (`200`):**
  ```json
  {
    "answer": "Grounded answer string",
    "sources": ["Excerpt or section title supporting answer"]
  }
  ```
  If note has no text chunks: returns `200` `{ "answer": "This note has no text content available to query.", "sources": [] }` without consuming quota.
- **Error Responses:**
  - `400`: Invalid JSON / missing `noteId` / invalid `question` length.
  - `401`: Missing or invalid JWT.
  - `403`: `code: "quota_exceeded"` (includes `tier`, `plan`, `minutes_left`, `remaining_minutes`, `limit_minutes`, `reset_at`).
  - `404`: Note not found or RLS denied.
  - `413`: Request payload > 64 KB.
  - `500` / `503`: Gemini error / quota RPC unavailable.

---

### 5.3 `translate-note`

Translates a note's study content and persists it atomically into `public.notes.translations`.

- **Auth:** `Authorization: Bearer <jwt>`
- **Payload Limit:** `65,536` bytes.
- **Request JSON:**
  ```json
  {
    "noteId": "uuid (required, camelCase)",
    "targetLanguage": "string (optional, defaults to 'en'; or targetLanguages: string[])",
    "forceRefresh": false,
    "deviceHash": "string (optional; accepted as deviceHash or device_hash)"
  }
  ```
- **Supported Language Codes:**
  - Built-in map: `en`, `hi`, `hi-Latn`, `mr`, `ta`, `es`, `fr`, `de`, `ar`, `ja`, `zh`, `pt`, `it`, `ru`, `ko`.
  - Any valid BCP-47 matching `/^[a-z]{2,3}(-[A-Za-z0-9]+)?$/i` (normalized lowercase, except `hi-Latn`).
- **Quota & Limits:**
  - **Zero AI credits** consumed.
  - **Free tier:** max **3** unique translated languages per note; `forceRefresh` is ignored (returns cached if present).
  - **Pro tier:** unlimited languages; `forceRefresh: true` allowed up to **2** refreshes per `(note, language)`.
- **Success Response (`200`):**
  ```json
  {
    "success": true,
    "cached": false,
    "targetLanguage": "hi-Latn",
    "translation": {
      "target_language": "hi-Latn",
      "title": "...",
      "summary_markdown": "...",
      "cheat_sheet_markdown": "...",
      "key_takeaways": ["..."],
      "action_items": [{ "id": "...", "text": "...", "assignee": "...", "due_date": "..." }],
      "flashcards": [{ "id": "...", "front": "...", "back": "..." }],
      "quiz_questions": [{ "id": "...", "question": "...", "options": ["..."], "correct_option_index": 0, "explanation": "..." }],
      "translated_at": "2026-12-01T00:00:00.000Z"
    },
    "translations": { "hi-Latn": { "...": "..." } }
  }
  ```
- **Error Responses:**
  - `400`: Invalid `noteId`, invalid `targetLanguage` / `targetLanguages`, unsupported code.
  - `401`: Invalid JWT.
  - `403`: `{ "error": "...", "code": "translation_limit_reached" }` (Free > 3 languages).
  - `404`: Note not found.
  - `409`: Source note content changed during translation.
  - `413`: Payload > 64 KB.
  - `500` / `503`: Persistence conflict or RPC error.

---

### 5.4 `generate-podcast`

Generates & caches a 60–80 second spoken AI revision podcast (WAV audio + plain text script) in `note-podcasts` bucket. **Pro only.**

- **Auth:** `Authorization: Bearer <jwt>`
- **Payload Limit:** `65,536` bytes.
- **Request JSON:**
  ```json
  {
    "note_id": "uuid (required, snake_case)",
    "language": "string (optional, defaults to note.target_language or 'en')"
  }
  ```
- **Quota & Locking:**
  - Checks `profiles` for `plan === 'pro' || subscription_tier === 'pro'`. Non-Pro -> `403` `PRO_REQUIRED`.
  - Storage path: `<user_id>/<note_id>[_<safeLangTag>].wav` and `.txt`.
  - If already cached in `note-podcasts`: returns `200` immediately with 1-hour `audio_url` signed URL, `script`, `duration_seconds: 90`, `cached: true` (no quota consumed).
  - Acquires storage lock `<user_id>/<note_id>[_<safeLangTag>].lock` (3-min stale eviction); concurrent request -> `409` `generation_in_progress`.
  - Consumes `2` AI credits (`p_feature: "podcast"`, `p_device_hash: null`); automatically calls `refund_ai_quota` on script/TTS/upload failure.
- **Success Response (`200`):**
  - Fresh generation:
    ```json
    {
      "note_id": "uuid",
      "audio_url": "https://.../storage/v1/object/sign/note-podcasts/...",
      "script": "Plain spoken prose...",
      "duration_seconds": 72,
      "cached": false,
      "quota": {
        "plan": "pro",
        "tier": "pro",
        "ai_minutes_used": 2,
        "limit_minutes": 300,
        "remaining_minutes": 298,
        "reset_at": "2026-12-31T00:00:00Z",
        "subscription_status": "active"
      }
    }
    ```
  - Cached hit: `{ "note_id", "audio_url", "script", "duration_seconds": 90, "cached": true }` (`quota` omitted).
- **Error Responses:** `400` (`EMPTY_NOTE_CONTENT`, missing `note_id`), `401`, `403` (`PRO_REQUIRED`, `quota_exceeded`), `404` (`NOTE_NOT_FOUND`), `409` (`generation_in_progress`), `413`, `500`, `502` (`SCRIPT_*`, `TTS_*`, `AUDIO_TOO_SHORT`), `503` (`QUOTA_RPC_ERROR*`), `504` (`REQUEST_TIMEOUT`).

---

### 5.5 `sync-subscription`

Server-verified subscription reconciliation against RevenueCat REST API v1.

- **Auth:** `Authorization: Bearer <jwt>`
- **Request JSON (optional, `<= 4096` bytes):**
  ```json
  {
    "force": false,
    "device_hash": "64-char hex (or camelCase 'deviceHash', optional)"
  }
  ```
- **Behavior:**
  - Enforces a **15-second per-user cooldown** via `profiles.subscription_updated_at` unless `force: true` (`cached: true`).
  - Queries RevenueCat `GET /v1/subscribers/{revenuecat_app_user_id || user.id}` using `REVENUECAT_SECRET_API_KEY`.
  - Evaluates `subscriber.entitlements.pro` (`expires_date === null` -> lifetime `active`; `expires_date > now` -> `active`; `grace_period_expires_date > now` -> `grace_period`; else `expired`/`inactive`).
  - Persists monotonically via `upsert_subscription_state`.
  - Calls `get_my_quota_status(p_device_hash)` (omits `quota` if `plan !== 'pro'` and no valid `device_hash` was provided, so client does not overwrite cached quota with `0/15`).
- **Success Response (`200`):**
  ```json
  {
    "synced": true,
    "cached": false,
    "plan": "free" | "pro",
    "subscription_status": "inactive" | "active" | "grace_period" | "expired",
    "quota": { "...": "QuotaStatus or null" }
  }
  ```
- **Error Responses:** `401`, `405`, `500`, `501` (`synced: false` if RC server key unset), `502` (`REVENUECAT_HTTP_*`), `503` (`PROFILE_READ_FAILED`).

---

### 5.6 `revenuecat-webhook`

Server-to-server RevenueCat webhook handler (not called by Flutter client).

- **Auth:** `Authorization` header constant-time matched against `REVENUECAT_WEBHOOK_AUTH_HEADER` or `Bearer <REVENUECAT_WEBHOOK_AUTH_HEADER>`.
- **Behavior:** Extracts Supabase UUIDs from `TRANSFER` (`transferred_from` / `transferred_to`) or `app_user_id`, `original_app_user_id`, `aliases`; fetches authoritative state from RevenueCat v1 REST API; calls `upsert_subscription_state` (skips deleted auth users on FK `23503`).
- **Response (`200`):** `{ "ok": true, "eventType": "...", "results": [...] }` or `{ "ignored": true, "reason": "No Supabase UUID found in user identifiers", "eventType": "..." }`.

---

### 5.7 `delete-account`

Permanently deletes a user account while preserving anti-farming `device_trials` consumption records.

- **Auth:** `Authorization: Bearer <jwt>`
- **Request Body:** None required (empty `{}` or empty body via `POST`).
- **Execution Order:**
  1. Lists & removes all objects under `<user_id>/` in `audio`, `note-pdfs`, `note-images`, `note-podcasts`.
  2. Sets `device_trials.user_id = null` where `user_id = <user_id>` (preserves `device_hash`, `free_minutes_used`, `free_trial_completed`!).
  3. Deletes rows in `notes` and `usage_logs` where `user_id = <user_id>`.
  4. Deletes row in `profiles` where `id = <user_id>`.
  5. Calls `supabaseAdmin.auth.admin.deleteUser(userId)`.
- **Success Response (`200`):** `{ "success": true }`
- **Error Responses:** `401`, `405`, `500` (if any DB/Auth deletion step fails).
