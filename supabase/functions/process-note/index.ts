// index.ts
// Supabase Deno Edge Function: process-note
// Transcribes audio and synthesizes structured study materials using Gemini 2.5 Flash

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.48.1";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import {
  GeminiError,
  GeminiQuotaError,
  GeminiValidationError,
  processAudioWithGemini,
  processMultimodalWithGemini,
} from "./gemini.ts";
import {
  detectImageMimeFromMagicBytes,
  fetchYouTubeCaptions,
  getCanonicalYouTubeUrl,
  validatePdfMagicBytes,
  wrapUntrustedUserContent,
} from "./multimodal.ts";
import {
  QuotaCheckResult,
  buildQuotaExceededBody,
  estimateAudioMinutes,
} from "./quota.ts";

export const ALLOWED_ORIGINS = [
  "https://notegenius.ai",
  "https://www.notegenius.ai",
  "https://note-genius-ai.com",
  "https://www.note-genius-ai.com",
];

function isOriginDisallowed(req: Request): boolean {
  const origin = req.headers.get("Origin");
  return Boolean(origin && !ALLOWED_ORIGINS.includes(origin));
}

function buildCorsHeaders(req?: Request): Record<string, string> {
  const origin = req?.headers.get("Origin");
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
  if (origin && ALLOWED_ORIGINS.includes(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  return headers;
}

function jsonResponse(
  data: Record<string, unknown>,
  status = 200,
  req?: Request,
): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...buildCorsHeaders(req),
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

function redactDiagnostic(text: string): string {
  return text
    .replace(/AIza[0-9A-Za-z\-_]{20,}/g, "AIza***")
    .replace(/key=[^&\s"']+/gi, "key=***")
    .replace(/Bearer\s+[^\s"']+/gi, "Bearer ***");
}

function isValidUserStoragePath(path: string, userId: string): boolean {
  if (!path || path.includes("..") || path.includes("\\")) return false;
  const prefix = `${userId}/`;
  if (!path.startsWith(prefix)) return false;
  const filename = path.slice(prefix.length);
  return /^[a-zA-Z0-9._-]+$/.test(filename);
}

function buildDebugReason(error: unknown): string {
  if (error instanceof GeminiQuotaError) {
    return `[GEMINI_HTTP_429:RESOURCE_EXHAUSTED] ${redactDiagnostic(error.message).slice(0, 160)}`;
  }
  if (error instanceof GeminiValidationError) {
    return `[VALIDATOR_FAIL] ${redactDiagnostic(error.errors.slice(0, 3).join("; ")).slice(0, 180)}`;
  }
  if (error instanceof GeminiError) {
    const clean = redactDiagnostic(error.message);
    return clean.startsWith("[GEMINI_HTTP_")
      ? clean.slice(0, 200)
      : `[GEMINI_HTTP_${error.statusCode ?? "ERR"}] ${clean.slice(0, 180)}`;
  }
  if (error instanceof Error) {
    return `[UNEXPECTED] ${error.name}: ${redactDiagnostic(error.message).slice(0, 180)}`;
  }
  return `[UNEXPECTED] ${redactDiagnostic(String(error)).slice(0, 180)}`;
}

function sanitizeErrorMessage(error: unknown): string {
  if (error instanceof GeminiQuotaError) {
    return "AI rate limit reached. Please try again in a few moments.";
  }
  if (error instanceof GeminiValidationError) {
    return "AI note formatting error. Please retry.";
  }
  if (error instanceof GeminiError) {
    const redacted = error.message.replace(/key=[^&\s]+/gi, "key=***");
    console.error(`[process-note] GeminiError (${error.statusCode ?? "unknown"}): ${redacted}`);
    if (error.statusCode && error.statusCode >= 500) {
      return "AI servers are briefly busy. Your credits were not used — please try again in a moment.";
    }
    return "AI generation service error. Please retry.";
  }
  if (error instanceof Error) {
    const redacted = error.message.replace(/key=[^&\s]+/gi, "key=***");
    console.error(`[process-note] Internal error diagnostic: ${redacted}`);
    if (
      redacted.includes("exceeded maximum allowed limit of 40MB") ||
      redacted.includes("without Content-Length exceeded")
    ) {
      return "Audio recording without Content-Length exceeds the 25 MB buffer limit. Please provide a shorter recording.";
    }
    if (
      redacted.includes("exceeds maximum allowed memory") ||
      redacted.includes("exceeded maximum allowed limit") ||
      redacted.toLowerCase().includes("maximum allowed limit of 80mb")
    ) {
      return "Audio recording exceeds the 25 MB limit. Please provide a shorter recording.";
    }
    if (redacted.toLowerCase().includes("network") || redacted.toLowerCase().includes("fetch")) {
      return "Network error connecting to AI service. Please retry.";
    }
    return "An error occurred while processing the note. Please retry.";
  }
  return "An unexpected error occurred during note processing.";
}

// Worker-wide concurrency gate for audio downloads to keep peak memory within 256MB isolate limit
let activeAudioDownloads = 0;
const MAX_CONCURRENT_AUDIO_DOWNLOADS = 1;
const downloadWaiters: Array<() => void> = [];

async function acquireDownloadSlot(signal?: AbortSignal): Promise<() => void> {
  if (activeAudioDownloads < MAX_CONCURRENT_AUDIO_DOWNLOADS) {
    activeAudioDownloads++;
    let released = false;
    return () => {
      if (!released) {
        released = true;
        activeAudioDownloads--;
        const next = downloadWaiters.shift();
        if (next) next();
      }
    };
  }

  return new Promise<() => void>((resolve, reject) => {
    let resolved = false;
    const onAbort = () => {
      if (!resolved) {
        resolved = true;
        const idx = downloadWaiters.indexOf(tryAcquire);
        if (idx !== -1) downloadWaiters.splice(idx, 1);
        reject(new Error("Audio download aborted while waiting for memory slot"));
      }
    };
    if (signal?.aborted) {
      return reject(new Error("Audio download aborted while waiting for memory slot"));
    }
    signal?.addEventListener("abort", onAbort, { once: true });

    function tryAcquire() {
      if (resolved) return;
      resolved = true;
      signal?.removeEventListener("abort", onAbort);
      activeAudioDownloads++;
      let released = false;
      resolve(() => {
        if (!released) {
          released = true;
          activeAudioDownloads--;
          const next = downloadWaiters.shift();
          if (next) next();
        }
      });
    }

    downloadWaiters.push(tryAcquire);
  });
}

async function readBodyWithLimit(
  response: Response,
  maxBytes: number,
  signal?: AbortSignal,
): Promise<ArrayBuffer> {
  let knownSize: number | null = null;
  const contentLength = response.headers.get("content-length");
  if (contentLength) {
    const size = parseInt(contentLength, 10);
    if (!isNaN(size)) {
      if (size > maxBytes) {
        if (response.body) {
          try {
            await response.body.cancel("Exceeded maximum allowed memory buffer limit");
          } catch (_) {}
        }
        throw new Error(
          `Audio recording size (${(size / (1024 * 1024)).toFixed(1)}MB) exceeds maximum allowed memory buffer limit (${(maxBytes / (1024 * 1024)).toFixed(0)}MB)`,
        );
      }
      knownSize = size;
    }
  }

  if (!response.body) {
    return new ArrayBuffer(0);
  }

  const reader = response.body.getReader();

  // If content-length is known, preallocate the exact buffer upfront to avoid duplicate memory allocation
  if (knownSize !== null) {
    const preallocated = new Uint8Array(knownSize);
    let offset = 0;
    try {
      while (true) {
        if (signal?.aborted) {
          await reader.cancel("Aborted");
          throw new Error("Audio download aborted");
        }
        const { done, value } = await reader.read();
        if (done) break;
        if (value) {
          if (offset + value.byteLength > knownSize || offset + value.byteLength > maxBytes) {
            await reader.cancel("Size limit exceeded");
            throw new Error(
              `Audio recording size exceeded maximum allowed limit of ${(maxBytes / (1024 * 1024)).toFixed(0)}MB while streaming body`,
            );
          }
          preallocated.set(value, offset);
          offset += value.byteLength;
        }
      }
    } catch (err) {
      reader.releaseLock();
      throw err;
    }
    if (offset !== knownSize) {
      // Return exact slice if server sent fewer bytes than claimed in content-length
      return preallocated.slice(0, offset).buffer;
    }
    return preallocated.buffer;
  }

  // If content-length is unknown, enforce a conservative limit (40MB) to preserve worker memory headroom
  // during chunk retention, contiguous buffer allocation, and subsequent Gemini upload.
  const maxChunkedBytes = Math.min(maxBytes, 40 * 1024 * 1024);
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;

  try {
    while (true) {
      if (signal?.aborted) {
        await reader.cancel("Aborted");
        throw new Error("Audio download aborted");
      }
      const { done, value } = await reader.read();
      if (done) break;
      if (value) {
        totalBytes += value.byteLength;
        if (totalBytes > maxChunkedBytes) {
          await reader.cancel("Size limit exceeded");
          throw new Error(
            `Audio recording size without Content-Length exceeded maximum allowed limit of ${(maxChunkedBytes / (1024 * 1024)).toFixed(0)}MB while streaming body`,
          );
        }
        chunks.push(value);
      }
    }
  } catch (err) {
    reader.releaseLock();
    throw err;
  }

  const result = new Uint8Array(totalBytes);
  let offset = 0;
  while (chunks.length > 0) {
    const chunk = chunks.shift()!;
    result.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return result.buffer;
}

Deno.serve(async (req: Request) => {
  const requestStartTime = Date.now();
  const TOTAL_BUDGET_MS = 145000;
  const RESERVED_PERSISTENCE_MS = 25000;
  const RESERVED_RECOVERY_MS = 12000;
  const MIN_INFERENCE_BUDGET_MS = 15000;
  const MAX_AUDIO_BUFFER_BYTES = 25 * 1024 * 1024; // 25 MB server-side audio size cap

  function remainingBudgetMs(): number {
    return Math.max(0, TOTAL_BUDGET_MS - (Date.now() - requestStartTime));
  }

  if (isOriginDisallowed(req)) {
    return jsonResponse({ error: "origin_not_allowed" }, 403);
  }
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: buildCorsHeaders(req) });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const geminiApiKey = Deno.env.get("GEMINI_API_KEY") ?? "";

  if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceKey) {
    return jsonResponse(
      { error: "Server configuration error: missing database settings." },
      500,
    );
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return jsonResponse({ error: "Missing Authorization header" }, 401);
  }

  // 1. Authenticate caller using anon client with user's JWT, bounded by request budget
  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const authBudgetMs = Math.min(10000, Math.max(2000, remainingBudgetMs() - 30000));
  let user: { id: string } | null = null;
  let authError: unknown = null;
  try {
    const authPromise = userClient.auth.getUser();
    const timeoutPromise = new Promise<never>((_, reject) =>
      setTimeout(() => reject(new Error("Auth verification timeout")), authBudgetMs),
    );
    const res = await Promise.race([authPromise, timeoutPromise]);
    user = res.data.user;
    authError = res.error;
  } catch (e) {
    authError = e;
  }

  if (authError || !user) {
    const authErrorObj = authError as any;
    const isTransientAuthError =
      authError instanceof Error &&
      (authError.name === "AuthRetryableFetchError" ||
        authErrorObj?.status === 503 ||
        authErrorObj?.status === 502 ||
        authErrorObj?.status === 504 ||
        authError.message.toLowerCase().includes("timeout") ||
        authError.message.toLowerCase().includes("fetch") ||
        authError.message.toLowerCase().includes("network") ||
        authError.message.toLowerCase().includes("retryable"));
    if (isTransientAuthError) {
      return jsonResponse(
        { error: "Authentication service temporarily unavailable. Please retry in a few moments." },
        503,
      );
    }
    return jsonResponse({ error: "Unauthorized: Invalid or expired token" }, 401);
  }

  const rateLimitClient = createClient(supabaseUrl, supabaseServiceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const rateLimitResp = await enforceRateLimit(
    rateLimitClient,
    user.id,
    "process-note",
    10,
    60,
    buildCorsHeaders(req),
  );
  if (rateLimitResp) return rateLimitResp;

  // 2. Parse request parameters
  let noteId = "";
  let requestedTargetLanguage = "";
  let deviceHash = "";
  let requestedInputType = "";
  let requestedStoragePath = "";
  let requestedSourceUrl = "";
  let requestedTextContent = "";
  let requestedTopic = "";
  try {
    const body = await req.json();
    noteId = typeof body.note_id === "string" ? body.note_id.trim() : "";
    requestedTargetLanguage =
      typeof body.target_language === "string" ? body.target_language.trim() : "";
    deviceHash = typeof body.device_hash === "string" ? body.device_hash.trim() : "";
    requestedInputType =
      typeof body.input_type === "string" ? body.input_type.trim().toLowerCase() : "";
    requestedStoragePath =
      typeof body.storage_path === "string" ? body.storage_path.trim() : "";
    requestedSourceUrl =
      typeof body.source_url === "string" ? body.source_url.trim() : "";
    requestedTextContent =
      typeof body.text_content === "string" ? body.text_content : "";
    requestedTopic =
      typeof body.topic === "string" ? body.topic.trim() : "";
  } catch {
    return jsonResponse({ error: "Invalid JSON request body" }, 400);
  }

  if (!noteId) {
    return jsonResponse({ error: "Missing required parameter: note_id" }, 400);
  }

  // 3. Admin client for privileged row inspection and status updates
  const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 4. Fetch and verify note ownership, bounded by request budget
  const lookupBudgetMs = Math.min(10000, Math.max(2000, remainingBudgetMs() - 30000));
  const lookupController = new AbortController();
  const lookupTimeoutId = setTimeout(() => lookupController.abort(), lookupBudgetMs);
  let note: any = null;
  let fetchError: unknown = null;
  try {
    const res = await adminClient
      .from("notes")
      .select("*")
      .eq("id", noteId)
      .eq("user_id", user.id)
      .abortSignal(lookupController.signal)
      .maybeSingle();
    note = res.data;
    fetchError = res.error;
  } catch (e) {
    fetchError = e;
  } finally {
    clearTimeout(lookupTimeoutId);
  }

  if (fetchError) {
    console.error("[process-note] adminClient note lookup error:", fetchError);
    // Fallback to user-scoped RLS client in case adminClient lookup errored
    try {
      const fallbackRes = await userClient
        .from("notes")
        .select("*")
        .eq("id", noteId)
        .eq("user_id", user.id)
        .maybeSingle();
      if (!fallbackRes.error) {
        note = fallbackRes.data;
        fetchError = null;
      } else {
        console.error("[process-note] userClient fallback lookup error:", fallbackRes.error);
      }
    } catch (fallbackErr) {
      console.error("[process-note] userClient fallback exception:", fallbackErr);
    }
  }

  if (fetchError) {
    return jsonResponse(
      { error: "Database error retrieving note. Please retry in a few moments." },
      503,
    );
  }

  if (!note) {
    return jsonResponse({ error: "Note not found" }, 404);
  }

  const observedStatus: string = note.status;
  const observedErrorMessage: string | null = note.error_message;
  const observedUpdatedAt: string | null = note.updated_at;

  // 5. Idempotency check: If already ready, return immediately
  if (note.status === "ready") {
    return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
  }

  // Check if an unexpired lease is already held by another active worker
  const now = new Date();
  if (
    note.status === "processing" &&
    typeof note.error_message === "string" &&
    note.error_message.startsWith("lease:")
  ) {
    const parts = note.error_message.split(":");
    if (parts.length >= 3) {
      const existingExpiresAt = new Date(parts.slice(2).join(":"));
      if (existingExpiresAt.getTime() > now.getTime()) {
        // Active lease in flight: duplicate request reconciles with active lease owner
        return jsonResponse({
          status: "processing",
          note_id: noteId,
          message: "Note synthesis in progress by active worker.",
        });
      }
    }
  }

  // Resolve one effective target language for both inference and persistence
  const effectiveTargetLanguage =
    requestedTargetLanguage ||
    (typeof note.target_language === "string" && note.target_language.trim().length > 0
      ? note.target_language.trim()
      : "Auto");

  async function refundQuotaBestEffort(credits: number): Promise<void> {
    if (credits <= 0) return;
    try {
      const { error: refundErr } = await adminClient.rpc("refund_ai_quota", {
        p_user_id: user.id,
        p_note_id: noteId,
        p_device_hash: deviceHash || null,
        p_minutes: credits,
      });
      if (refundErr) {
        console.error("[process-note] refund_ai_quota RPC error:", refundErr);
      }
    } catch (e) {
      console.error("[process-note] refund_ai_quota exception:", e);
    }
  }

  async function recordEarlyFailure(
    err: string,
    statusCode: number,
    debugReason?: string,
  ): Promise<Response> {
    const writeBudgetMs = Math.min(8000, Math.max(2000, remainingBudgetMs() - 10000));
    const writeController = new AbortController();
    const writeTimeoutId = setTimeout(() => writeController.abort(), writeBudgetMs);

    let query = adminClient
      .from("notes")
      .update({
        status: "failed",
        error_message: err,
        updated_at: new Date().toISOString(),
      })
      .eq("id", noteId)
      .eq("status", observedStatus);

    if (observedErrorMessage === null) {
      query = query.is("error_message", null);
    } else {
      query = query.eq("error_message", observedErrorMessage);
    }
    if (observedUpdatedAt) {
      query = query.eq("updated_at", observedUpdatedAt);
    }

    let updateData: any = null;
    let updateErr: any = null;
    try {
      const res = await query
        .select("id, status")
        .abortSignal(writeController.signal);
      updateData = res.data;
      updateErr = res.error;
    } catch (e) {
      updateErr = e;
    } finally {
      clearTimeout(writeTimeoutId);
    }

    if (!updateErr && updateData && updateData.length > 0) {
      return jsonResponse(
        {
          status: "failed",
          note_id: noteId,
          error: err,
          ...(debugReason ? { debug_reason: debugReason } : {}),
        },
        statusCode,
      );
    }

    // Reconcile current state if conditional update didn't affect a row or timed out
    const reconcileBudgetMs = Math.min(5000, Math.max(1000, remainingBudgetMs() - 2000));
    const reconcileController = new AbortController();
    const reconcileTimeoutId = setTimeout(() => reconcileController.abort(), reconcileBudgetMs);
    let current: any = null;
    try {
      const res = await adminClient
        .from("notes")
        .select("status, error_message, audio_path, updated_at")
        .eq("id", noteId)
        .abortSignal(reconcileController.signal)
        .maybeSingle();
      current = res.data;
    } catch (_) {
      // Reconcile timeout
    } finally {
      clearTimeout(reconcileTimeoutId);
    }

    if (current?.status === "ready") {
      return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
    }
    if (
      current?.status === "processing" &&
      typeof current.error_message === "string" &&
      current.error_message.startsWith("lease:")
    ) {
      const parts = current.error_message.split(":");
      if (parts.length >= 3) {
        const expiresAt = new Date(parts.slice(2).join(":"));
        if (expiresAt.getTime() > Date.now()) {
          return jsonResponse({
            status: "processing",
            note_id: noteId,
            message: "Note synthesis in progress by active worker.",
          });
        }
      }
    }
    if (current?.status === "failed") {
      // Confirm that this request's failure write committed before returning its terminal result.
      // If the note was already failed prior to this attempt, matching error text alone does not
      // prove the new write committed; updated_at must also differ from the prior row's timestamp.
      const isConfirmedWrite =
        (observedStatus !== "failed" && current.error_message === err) ||
        (observedStatus === "failed" &&
          Boolean(observedUpdatedAt) &&
          current.updated_at !== observedUpdatedAt &&
          current.error_message === err);

      if (isConfirmedWrite) {
        return jsonResponse(
          {
            status: "failed",
            note_id: noteId,
            error: err,
            ...(debugReason ? { debug_reason: debugReason } : {}),
          },
          statusCode,
        );
      }
      // Row contains an earlier unchanged failure or could not be confirmed: return retryable 503 instead
      return jsonResponse(
        {
          error: "Could not persist failure state; please retry in a few moments.",
          note_id: noteId,
          retry_after: 5,
        },
        503,
      );
    }
    return jsonResponse(
      {
        error: "Could not persist failure state; please retry in a few moments.",
        note_id: noteId,
        retry_after: 5,
      },
      503,
    );
  }

  // 5b. Multimodal dispatch for pdf, image, youtube, text, topic (audio continues below)
  const inputType = requestedInputType ||
    (typeof note.source_type === "string" && note.source_type.trim().length > 0
      ? note.source_type.trim().toLowerCase()
      : "audio");

  if (inputType !== "audio") {
    if (!geminiApiKey) {
      return await recordEarlyFailure("AI service is not configured on the server.", 500);
    }

    const allowedMultiTypes = new Set(["pdf", "image", "youtube", "text", "topic"]);
    if (!allowedMultiTypes.has(inputType)) {
      return await recordEarlyFailure(`Unsupported input_type: ${inputType}`, 400);
    }

    let inlineBytes: ArrayBuffer | undefined;
    let inlineMimeType: string | undefined;
    let wrappedText: string | undefined;
    let youtubeFileUri: string | undefined;
    let quotaMinutes = 1;
    let resolvedSourceUrl: string | null = note.source_url ?? null;
    let resolvedStoragePath: string | null = note.source_storage_path ?? null;

    try {
      if (inputType === "pdf") {
        const storagePath = requestedStoragePath || resolvedStoragePath || "";
        if (!isValidUserStoragePath(storagePath, user.id)) {
          return await recordEarlyFailure("Security violation: PDF path does not match user identity.", 403);
        }
        const { data: pdfBlob, error: dlErr } = await adminClient.storage
          .from("note-pdfs")
          .download(storagePath);
        if (dlErr || !pdfBlob) {
          return await recordEarlyFailure("Unable to download uploaded PDF.", 404);
        }
        const buf = await pdfBlob.arrayBuffer();
        if (buf.byteLength === 0 || buf.byteLength > 15 * 1024 * 1024) {
          return await recordEarlyFailure("PDF file must be between 1 byte and 15 MB.", 400);
        }
        if (!validatePdfMagicBytes(buf)) {
          return await recordEarlyFailure("Invalid PDF file signature.", 400);
        }
        inlineBytes = buf;
        inlineMimeType = "application/pdf";
        resolvedStoragePath = storagePath;
        quotaMinutes = 2;
      } else if (inputType === "image") {
        const storagePath = requestedStoragePath || resolvedStoragePath || "";
        if (!isValidUserStoragePath(storagePath, user.id)) {
          return await recordEarlyFailure("Security violation: Image path does not match user identity.", 403);
        }
        const { data: imgBlob, error: dlErr } = await adminClient.storage
          .from("note-images")
          .download(storagePath);
        if (dlErr || !imgBlob) {
          return await recordEarlyFailure("Unable to download uploaded image.", 404);
        }
        const buf = await imgBlob.arrayBuffer();
        if (buf.byteLength === 0 || buf.byteLength > 5 * 1024 * 1024) {
          return await recordEarlyFailure("Image file must be between 1 byte and 5 MB.", 400);
        }
        const detectedMime = detectImageMimeFromMagicBytes(buf);
        if (!detectedMime) {
          return await recordEarlyFailure("Unsupported image format. Only JPEG, PNG, and WEBP are accepted.", 400);
        }
        inlineBytes = buf;
        inlineMimeType = detectedMime;
        resolvedStoragePath = storagePath;
        quotaMinutes = 1;
      } else if (inputType === "youtube") {
        const ytUrl = requestedSourceUrl || resolvedSourceUrl || "";
        const canonicalYtUrl = getCanonicalYouTubeUrl(ytUrl);
        resolvedSourceUrl = canonicalYtUrl;
        try {
          const ytData = await fetchYouTubeCaptions(canonicalYtUrl);
          wrappedText = wrapUntrustedUserContent(
            `${ytData.titleHint ? `Video Title: ${ytData.titleHint}\n\n` : ""}${ytData.transcript}`,
          );
        } catch (ytErr) {
          console.warn(
            `[process-note] YouTube caption scrape failed, falling back to Gemini native YouTube URL: ${ytErr instanceof Error ? ytErr.message : ytErr}`,
          );
          youtubeFileUri = canonicalYtUrl;
        }
        quotaMinutes = 2;
      } else if (inputType === "text") {
        const trimmedText = requestedTextContent.trim();
        if (!trimmedText || trimmedText.length > 25000) {
          return await recordEarlyFailure("Text input must be between 1 and 25,000 characters.", 400);
        }
        wrappedText = wrapUntrustedUserContent(trimmedText);
        quotaMinutes = 1;
      } else if (inputType === "topic") {
        if (!requestedTopic || requestedTopic.length > 500) {
          return await recordEarlyFailure("Topic must be between 1 and 500 characters.", 400);
        }
        wrappedText = wrapUntrustedUserContent(requestedTopic);
        quotaMinutes = 1;
      }
    } catch (prepErr) {
      const msg = prepErr instanceof Error ? prepErr.message : "Failed to prepare input.";
      return await recordEarlyFailure(msg, 400);
    }

    // Mandatory atomic quota enforcement BEFORE calling Gemini
    const { data: quotaData, error: quotaErr } = await adminClient.rpc(
      "consume_ai_quota",
      {
        p_user_id: user.id,
        p_feature: "process-note",
        p_minutes: quotaMinutes,
        p_note_id: noteId,
        p_device_hash: deviceHash || null,
      },
    );
    if (quotaErr) {
      console.error("[process-note] Multimodal quota RPC error:", quotaErr);
      return jsonResponse({ error: "Unable to verify AI quota. Please retry." }, 503);
    }
    if (!quotaData || quotaData.allowed !== true) {
      return jsonResponse(buildQuotaExceededBody(quotaData ?? {}), 403);
    }

    try {
      const structured = await processMultimodalWithGemini({
        apiKey: geminiApiKey,
        inputType: inputType as "pdf" | "image" | "youtube" | "text" | "topic",
        targetLanguage: effectiveTargetLanguage,
        wrappedText,
        inlineBytes,
        inlineMimeType,
        youtubeUrl: youtubeFileUri,
        deadlineMs: remainingBudgetMs() - RESERVED_PERSISTENCE_MS,
      });

      const resolvedTargetLang =
        effectiveTargetLanguage.toLowerCase() === "auto"
          ? structured.original_language_code
          : effectiveTargetLanguage;

      const { error: saveErr } = await adminClient
        .from("notes")
        .update({
          title: structured.title,
          raw_transcript: structured.raw_transcript,
          original_language_code: structured.original_language_code,
          target_language: resolvedTargetLang,
          summary_markdown: structured.summary_markdown,
          cheat_sheet_markdown: structured.cheat_sheet_markdown ?? null,
          visual_elements_json: structured.visual_elements?.length
            ? JSON.stringify(structured.visual_elements)
            : null,
          key_takeaways: structured.key_takeaways,
          action_items: structured.action_items,
          flashcards: structured.flashcards,
          quiz_questions: structured.quiz_questions,
          source_type: inputType,
          source_url: resolvedSourceUrl,
          source_storage_path: resolvedStoragePath,
          status: "ready",
          error_message: null,
          updated_at: new Date().toISOString(),
        })
        .eq("id", noteId)
        .eq("user_id", user.id);

      if (saveErr) {
        await refundQuotaBestEffort(quotaMinutes);
        await adminClient
          .from("notes")
          .delete()
          .eq("id", noteId)
          .eq("user_id", user.id)
          .eq("status", "processing");
        return jsonResponse(
          { status: "failed", note_id: noteId, error: "Failed to save generated note." },
          500,
        );
      }

      return jsonResponse({
        status: "ready",
        note_id: noteId,
        source_type: inputType,
        title: structured.title,
        raw_transcript: structured.raw_transcript,
        original_language_code: structured.original_language_code,
        target_language: resolvedTargetLang,
        summary_markdown: structured.summary_markdown,
        cheat_sheet_markdown: structured.cheat_sheet_markdown ?? null,
        visual_elements: structured.visual_elements ?? [],
        key_takeaways: structured.key_takeaways,
        action_items: structured.action_items,
        flashcards: structured.flashcards,
        quiz_questions: structured.quiz_questions,
      });
    } catch (aiErr) {
      await refundQuotaBestEffort(quotaMinutes);
      await adminClient
        .from("notes")
        .delete()
        .eq("id", noteId)
        .eq("user_id", user.id)
        .eq("status", "processing");
      const msg = sanitizeErrorMessage(aiErr);
      const debugReason = buildDebugReason(aiErr);
      console.error(`[process-note] Multimodal failure ${debugReason}`);
      return jsonResponse(
        {
          status: "failed",
          note_id: noteId,
          error: msg,
          debug_reason: debugReason,
        },
        aiErr instanceof GeminiQuotaError ? 429 : 500,
      );
    }
  }

  // 6. Validate audio path and ownership prefix
  const audioPath: string | null = note.audio_path;
  if (!audioPath) {
    return await recordEarlyFailure("No audio file associated with this note.", 400);
  }

  if (!isValidUserStoragePath(audioPath, user.id)) {
    return await recordEarlyFailure(
      "Security violation: audio path does not match user identity.",
      403,
    );
  }

  // Enforce server-side audio format (.m4a / .mp4) before downloading or calling Gemini
  const lowerAudioPath = audioPath.toLowerCase();
  if (!lowerAudioPath.endsWith(".m4a") && !lowerAudioPath.endsWith(".mp4")) {
    return await recordEarlyFailure(
      "Unsupported audio format. Only .m4a / audio-mp4 recordings are accepted.",
      400,
    );
  }

  // 7. Verify Gemini API key configuration
  if (!geminiApiKey) {
    return await recordEarlyFailure(
      "Server configuration error: GEMINI_API_KEY secret is missing.",
      500,
    );
  }

  // 8. Acquire exclusive atomic per-note lease before inference
  const leaseId = crypto.randomUUID();
  const leaseExpiresAt = new Date(now.getTime() + 4 * 60 * 1000).toISOString();
  const leaseTag = `lease:${leaseId}:${leaseExpiresAt}`;

  let claimQuery = adminClient
    .from("notes")
    .update({
      status: "processing",
      error_message: leaseTag,
      updated_at: now.toISOString(),
    })
    .eq("id", noteId)
    .in("status", ["processing", "failed"]);

  if (observedErrorMessage === null) {
    claimQuery = claimQuery.is("error_message", null);
  } else {
    claimQuery = claimQuery.eq("error_message", observedErrorMessage);
  }
  if (observedUpdatedAt) {
    claimQuery = claimQuery.eq("updated_at", observedUpdatedAt);
  }

  // Bound the lease claim by remaining request budget (up to 10s)
  const claimBudgetMs = Math.min(
    10000,
    Math.max(2000, remainingBudgetMs() - 30000),
  );
  const claimController = new AbortController();
  const claimTimeoutId = setTimeout(() => claimController.abort(), claimBudgetMs);

  let claimRows: any[] | null = null;
  let claimError: any = null;
  try {
    const res = await claimQuery
      .abortSignal(claimController.signal)
      .select("id, status, error_message");
    claimRows = res.data;
    claimError = res.error;
  } catch (err) {
    claimError = err;
  } finally {
    clearTimeout(claimTimeoutId);
  }

  let claimAcquired = !claimError && claimRows && claimRows.length > 0;

  if (!claimAcquired) {
    // Reconcile: inspect latest DB state with a bounded budget
    let latest: { status: string; error_message: string | null } | null = null;
    const reconcileBudgetMs = Math.min(5000, Math.max(1000, remainingBudgetMs() - 25000));
    const reconcileController = new AbortController();
    const reconcileTimeoutId = setTimeout(() => reconcileController.abort(), reconcileBudgetMs);
    try {
      const res = await adminClient
        .from("notes")
        .select("status, error_message")
        .eq("id", noteId)
        .abortSignal(reconcileController.signal)
        .maybeSingle();
      latest = res.data;
    } catch (_) {
      // Ambiguous timeout during reconciliation read
    } finally {
      clearTimeout(reconcileTimeoutId);
    }

    if (latest?.status === "ready") {
      return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
    }

    // Check if this request's leaseTag was actually committed despite the claim timeout/error
    if (latest?.error_message === leaseTag) {
      const remainingForInference = remainingBudgetMs();
      if (remainingForInference >= RESERVED_PERSISTENCE_MS + MIN_INFERENCE_BUDGET_MS) {
        // Sufficient budget remains; proceed with inference under the committed lease
        claimAcquired = true;
      } else {
        // Budget exhausted: release our committed lease before returning retryable error, bounded by deadline
        const releaseBudgetMs = Math.min(5000, Math.max(1000, remainingBudgetMs() - 1000));
        const releaseController = new AbortController();
        const releaseTimeoutId = setTimeout(() => releaseController.abort(), releaseBudgetMs);
        try {
          await adminClient
            .from("notes")
            .update({
              status: "processing",
              error_message: null,
              updated_at: new Date().toISOString(),
            })
            .eq("id", noteId)
            .eq("error_message", leaseTag)
            .abortSignal(releaseController.signal);
        } catch (_) {
        } finally {
          clearTimeout(releaseTimeoutId);
        }
        return jsonResponse(
          {
            error: "Lease claim timed out; please retry in a few moments.",
            note_id: noteId,
            retry_after: 5,
          },
          503,
        );
      }
    }

    if (!claimAcquired) {
      // Check if another worker actually holds a live unexpired lease
      if (
        latest?.status === "processing" &&
        typeof latest.error_message === "string" &&
        latest.error_message.startsWith("lease:")
      ) {
        const parts = latest.error_message.split(":");
        if (parts.length >= 3) {
          const expiresAt = new Date(parts.slice(2).join(":"));
          if (expiresAt.getTime() > Date.now()) {
            return jsonResponse({
              status: "processing",
              note_id: noteId,
              message: "Note synthesis in progress by active worker.",
            });
          }
        }
      }

      // Return retryable server error when reconciliation cannot confirm ready or live lease
      let retryAfter = 5;
      if (
        typeof latest?.error_message === "string" &&
        latest.error_message.startsWith("lease:")
      ) {
        const parts = latest.error_message.split(":");
        if (parts.length >= 3) {
          const exp = new Date(parts.slice(2).join(":"));
          const remainingSec = Math.ceil((exp.getTime() - Date.now()) / 1000);
          if (remainingSec > 0) {
            retryAfter = Math.min(240, remainingSec);
          }
        }
      }

      return jsonResponse(
        {
          error: "Note synthesis is unresolved or busy. Please retry in a few moments.",
          note_id: noteId,
          retry_after: retryAfter,
        },
        503,
      );
    }
  }

  let audioQuotaDeducted = false;
  let audioQuotaMinutes = 1;
  try {
    // 8b. Enforce atomic server-side monthly AI minute quota before downloading audio or calling Gemini
    const requiredMinutes = estimateAudioMinutes(note.duration_seconds);
    audioQuotaMinutes = requiredMinutes;
    const quotaBudgetMs = Math.min(8000, Math.max(2000, remainingBudgetMs() - 25000));
    const quotaController = new AbortController();
    const quotaTimeoutId = setTimeout(() => quotaController.abort(), quotaBudgetMs);

    let quotaData: QuotaCheckResult | null = null;
    let quotaError: unknown = null;
    try {
      const res = await adminClient
        .rpc("consume_ai_quota", {
          p_user_id: user.id,
          p_feature: "process-note",
          p_minutes: requiredMinutes,
          p_note_id: noteId,
          p_device_hash: deviceHash || null,
        })
        .abortSignal(quotaController.signal);
      quotaData = res.data as QuotaCheckResult | null;
      quotaError = res.error;
    } catch (e) {
      quotaError = e;
    } finally {
      clearTimeout(quotaTimeoutId);
    }

    if (quotaError || !quotaData) {
      console.error("[process-note] Quota RPC check failed:", quotaError);
      // Release exclusive lease without failing permanently so user can retry
      try {
        await adminClient
          .from("notes")
          .update({
            status: "processing",
            error_message: null,
            updated_at: new Date().toISOString(),
          })
          .eq("id", noteId)
          .eq("error_message", leaseTag)
          .abortSignal(AbortSignal.timeout(3000));
      } catch (_) {}

      return jsonResponse(
        {
          error: "Unable to verify monthly AI quota right now. Please retry.",
          note_id: noteId,
          retry_after: 5,
        },
        503,
      );
    }

    if (!quotaData.allowed) {
      const quotaPayload = buildQuotaExceededBody(quotaData, noteId);
      const quotaFailMsg = String(quotaPayload.error);
      let failRows: any[] | null = null;
      let failErr: any = null;
      try {
        const res = await adminClient
          .from("notes")
          .update({
            status: "failed",
            error_message: quotaFailMsg,
            updated_at: new Date().toISOString(),
          })
          .eq("id", noteId)
          .eq("error_message", leaseTag)
          .select("id, status")
          .abortSignal(AbortSignal.timeout(3000));
        failRows = res.data;
        failErr = res.error;
      } catch (e) {
        failErr = e;
      }

      if (!failErr && failRows && failRows.length > 0) {
        return jsonResponse(quotaPayload, 403);
      }

      // Reconcile note state before returning a terminal quota response if write was uncertain
      try {
        const { data: current } = await adminClient
          .from("notes")
          .select("status, error_message")
          .eq("id", noteId)
          .abortSignal(AbortSignal.timeout(2000))
          .maybeSingle();

        if (current?.status === "ready") {
          return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
        }
        if (current?.status === "failed" && current.error_message === quotaFailMsg) {
          return jsonResponse(quotaPayload, 403);
        }
      } catch (_) {}

      return jsonResponse(
        {
          error: "Could not confirm quota failure persistence; please retry.",
          note_id: noteId,
          retry_after: 5,
        },
        503,
      );
    }

    audioQuotaDeducted = true;

    // 9. Download audio from private Storage bucket
    let audioBuffer: ArrayBuffer | null = null;
    let structuredOutput: any = null;
    const downloadDeadline =
      requestStartTime + TOTAL_BUDGET_MS - RESERVED_PERSISTENCE_MS - MIN_INFERENCE_BUDGET_MS;
    const totalDownloadBudgetMs = Math.max(0, downloadDeadline - Date.now());
    const downloadSlotController = new AbortController();
    const slotTimeoutId = setTimeout(
      () => downloadSlotController.abort(),
      totalDownloadBudgetMs,
    );
    let releaseDownloadSlot: (() => void) | null = null;
    try {
      releaseDownloadSlot = await acquireDownloadSlot(downloadSlotController.signal);
    } catch (_) {
      // Worker audio download concurrency limit reached: release our lease so note is immediately retryable
      // and return a retryable 503 with retry_after without marking the note failed
      const releaseController = new AbortController();
      const releaseTimeoutId = setTimeout(() => releaseController.abort(), 3000);
      let leaseCleared = false;
      try {
        const { error: releaseErr } = await adminClient
          .from("notes")
          .update({
            status: "processing",
            error_message: null,
            updated_at: new Date().toISOString(),
          })
          .eq("id", noteId)
          .eq("status", "processing")
          .eq("error_message", leaseTag)
          .abortSignal(releaseController.signal);
        if (!releaseErr) {
          leaseCleared = true;
        }
      } catch (_) {} finally {
        clearTimeout(releaseTimeoutId);
      }

      return jsonResponse(
        {
          note_id: noteId,
          error: "Worker audio download memory slot busy. Please retry in a few moments.",
          retry_after: leaseCleared ? 5 : 30,
        },
        503,
      );
    } finally {
      clearTimeout(slotTimeoutId);
    }

    try {
      // Recalculate remaining download budget strictly after acquiring the memory slot
      const elapsedAfterSlot = Date.now() - requestStartTime;
      const remainingForDownload =
        TOTAL_BUDGET_MS - elapsedAfterSlot - RESERVED_PERSISTENCE_MS - MIN_INFERENCE_BUDGET_MS;
      if (remainingForDownload < 3000) {
        if (releaseDownloadSlot) {
          releaseDownloadSlot();
          releaseDownloadSlot = null;
        }

        const releaseController = new AbortController();
        const releaseTimeoutId = setTimeout(() => releaseController.abort(), 3000);
        let leaseCleared = false;
        try {
          const { error: releaseErr } = await adminClient
            .from("notes")
            .update({
              status: "processing",
              error_message: null,
              updated_at: new Date().toISOString(),
            })
            .eq("id", noteId)
            .eq("status", "processing")
            .eq("error_message", leaseTag)
            .abortSignal(releaseController.signal);
          if (!releaseErr) {
            leaseCleared = true;
          }
        } catch (_) {} finally {
          clearTimeout(releaseTimeoutId);
        }

        return jsonResponse(
          {
            note_id: noteId,
            error: "Worker audio download memory slot busy. Please retry in a few moments.",
            retry_after: leaseCleared ? 5 : 30,
          },
          503,
        );
      }

      // Create signed URL strictly after acquiring the memory slot, including signing time in budget
      const MAX_SIGNING_BUDGET_MS = 5000;
      const signingBudgetMs = Math.min(
        MAX_SIGNING_BUDGET_MS,
        Math.max(2000, Math.floor(remainingForDownload * 0.2)),
      );
      const signedUrlPromise = adminClient.storage.from("audio").createSignedUrl(audioPath, 60);
      const signedUrlTimeout = new Promise<{ data: null; error: Error }>((_, reject) => {
        const id = setTimeout(() => reject(new Error("Signed URL creation timed out")), signingBudgetMs);
        signedUrlPromise.then(() => clearTimeout(id), () => clearTimeout(id));
      });
      const { data: signedData, error: signedError } = await Promise.race([
        signedUrlPromise,
        signedUrlTimeout,
      ]).catch((err) => ({ data: null, error: err instanceof Error ? err : new Error("Signing timed out") }));

      const elapsedAfterSigning = Date.now() - requestStartTime;
      const remainingAfterSigning =
        TOTAL_BUDGET_MS - elapsedAfterSigning - RESERVED_PERSISTENCE_MS - MIN_INFERENCE_BUDGET_MS;
      const recalculatedSignedBudgetMs = Math.max(2000, Math.floor(remainingAfterSigning * 0.6));

      if (signedData?.signedUrl) {
        try {
          const downloadResponse = await fetch(signedData.signedUrl, {
            signal: AbortSignal.timeout(recalculatedSignedBudgetMs),
          });
          if (downloadResponse.ok) {
            audioBuffer = await readBodyWithLimit(downloadResponse, MAX_AUDIO_BUFFER_BYTES);
          } else {
            if (downloadResponse.body) {
              try {
                await downloadResponse.body.cancel();
              } catch (_) {}
            }
            console.warn(
              `[Storage] Signed download returned HTTP ${downloadResponse.status}; attempting authenticated fallback`,
            );
          }
        } catch (signedFetchErr) {
          if (signedFetchErr instanceof Error && (signedFetchErr.message.includes("exceeds maximum allowed memory") || signedFetchErr.message.includes("exceeded maximum allowed limit"))) {
            throw signedFetchErr;
          }
          const errType = signedFetchErr instanceof Error ? signedFetchErr.name : typeof signedFetchErr;
          console.warn(
            `[Storage] Signed fetch failed (${errType}); attempting authenticated fallback`,
          );
        }
      }

      if (!audioBuffer) {
        // Fallback path if signed URL creation or signed download failed
        const currentRemaining =
          TOTAL_BUDGET_MS -
          (Date.now() - requestStartTime) -
          RESERVED_PERSISTENCE_MS -
          MIN_INFERENCE_BUDGET_MS;
        if (currentRemaining < 3000) {
          if (releaseDownloadSlot) {
            releaseDownloadSlot();
            releaseDownloadSlot = null;
          }
          const releaseController = new AbortController();
          const releaseTimeoutId = setTimeout(() => releaseController.abort(), 3000);
          let leaseCleared = false;
          try {
            const { error: releaseErr } = await adminClient
              .from("notes")
              .update({
                status: "processing",
                error_message: null,
                updated_at: new Date().toISOString(),
              })
              .eq("id", noteId)
              .eq("status", "processing")
              .eq("error_message", leaseTag)
              .abortSignal(releaseController.signal);
            if (!releaseErr) {
              leaseCleared = true;
            }
          } catch (_) {} finally {
            clearTimeout(releaseTimeoutId);
          }
          return jsonResponse(
            {
              note_id: noteId,
              error:
                "Audio download budget exhausted during signed download; retry requested.",
              retry_after: leaseCleared ? 5 : 240,
            },
            503,
          );
        }
        const downloadAllowanceMs = Math.max(3000, currentRemaining);
        const fallbackController = new AbortController();
        const fallbackTimeoutId = setTimeout(() => fallbackController.abort(), downloadAllowanceMs);

        try {
          const fallbackUrl = `${supabaseUrl}/storage/v1/object/authenticated/audio/${audioPath}`;
          const fallbackResponse = await fetch(fallbackUrl, {
            headers: {
              Authorization: `Bearer ${supabaseServiceKey}`,
              apikey: supabaseServiceKey,
            },
            signal: fallbackController.signal,
          });

          if (!fallbackResponse.ok) {
            if (fallbackResponse.body) {
              try {
                await fallbackResponse.body.cancel();
              } catch (_) {}
            }
            throw new Error(
              `Failed to download audio file via fallback (HTTP ${fallbackResponse.status}): ${signedError?.message ?? "unknown storage error"}`,
            );
          }

          audioBuffer = await readBodyWithLimit(fallbackResponse, MAX_AUDIO_BUFFER_BYTES, fallbackController.signal);
        } catch (fallbackErr) {
          if (fallbackController.signal.aborted) {
            if (releaseDownloadSlot) {
              releaseDownloadSlot();
              releaseDownloadSlot = null;
            }
            const releaseController = new AbortController();
            const releaseTimeoutId = setTimeout(() => releaseController.abort(), 3000);
            let leaseCleared = false;
            try {
              const { error: releaseErr } = await adminClient
                .from("notes")
                .update({
                  status: "processing",
                  error_message: null,
                  updated_at: new Date().toISOString(),
                })
                .eq("id", noteId)
                .eq("status", "processing")
                .eq("error_message", leaseTag)
                .abortSignal(releaseController.signal);
              if (!releaseErr) {
                leaseCleared = true;
              }
            } catch (_) {} finally {
              clearTimeout(releaseTimeoutId);
            }
            return jsonResponse(
              {
                note_id: noteId,
                error:
                  "Audio download budget exhausted during fallback download; retry requested.",
                retry_after: leaseCleared ? 5 : 240,
              },
              503,
            );
          }
          throw fallbackErr;
        } finally {
          clearTimeout(fallbackTimeoutId);
        }
      }

      // Recalculate remaining inference deadline strictly after download completes
      const elapsedAfterDownload = Date.now() - requestStartTime;
      const remainingInferenceBudgetMs =
        TOTAL_BUDGET_MS - elapsedAfterDownload - RESERVED_PERSISTENCE_MS;

      if (remainingInferenceBudgetMs < MIN_INFERENCE_BUDGET_MS) {
        if (releaseDownloadSlot) {
          releaseDownloadSlot();
          releaseDownloadSlot = null;
        }

        const releaseController = new AbortController();
        const releaseTimeoutId = setTimeout(() => releaseController.abort(), 3000);
        let leaseCleared = false;
        try {
          const { error: releaseErr } = await adminClient
            .from("notes")
            .update({
              status: "processing",
              error_message: null,
              updated_at: new Date().toISOString(),
            })
            .eq("id", noteId)
            .eq("status", "processing")
            .eq("error_message", leaseTag)
            .abortSignal(releaseController.signal);
          if (!releaseErr) {
            leaseCleared = true;
          }
        } catch (_) {} finally {
          clearTimeout(releaseTimeoutId);
        }

        return jsonResponse(
          {
            note_id: noteId,
            error: "Worker audio download memory slot busy. Please retry in a few moments.",
            retry_after: leaseCleared ? 5 : 30,
          },
          503,
        );
      }

      // 10. Process audio with Gemini bounded by remaining request deadline
      if (audioBuffer.byteLength === 0) {
        throw new Error("Recorded audio file is empty (0 bytes). Please make a new recording.");
      }

      // Keep memory reservation active until Gemini finishes reading audioBuffer
      structuredOutput = await processAudioWithGemini({
        apiKey: geminiApiKey,
        audioBuffer,
        audioPath,
        targetLanguage: effectiveTargetLanguage,
        deadlineMs: remainingInferenceBudgetMs,
      });
    } finally {
      releaseDownloadSlot?.();
    }

    // 11. Persist synthesized note to database (guarded by status == 'processing' and error_message == leaseTag)
    const remainingPersistenceMs = Math.max(
      3000,
      TOTAL_BUDGET_MS - (Date.now() - requestStartTime) - RESERVED_RECOVERY_MS,
    );
    const persistenceController = new AbortController();
    const persistenceTimeoutId = setTimeout(
      () => persistenceController.abort(),
      remainingPersistenceMs,
    );

    let updatedRows: any[] | null = null;
    let updateError: any = null;
    try {
      const res = await adminClient
        .from("notes")
        .update({
          title: structuredOutput.title,
          raw_transcript: structuredOutput.raw_transcript,
          original_language_code: structuredOutput.original_language_code,
          target_language: effectiveTargetLanguage,
          summary_markdown: structuredOutput.summary_markdown,
          visual_elements_json: structuredOutput.visual_elements?.length
            ? JSON.stringify(structuredOutput.visual_elements)
            : null,
          key_takeaways: structuredOutput.key_takeaways,
          action_items: structuredOutput.action_items,
          flashcards: structuredOutput.flashcards,
          quiz_questions: structuredOutput.quiz_questions,
          status: "ready",
          error_message: null,
          updated_at: new Date().toISOString(),
        })
        .eq("id", noteId)
        .eq("status", "processing")
        .eq("error_message", leaseTag)
        .select("id, status")
        .abortSignal(persistenceController.signal);
      updatedRows = res.data;
      updateError = res.error;
    } catch (e) {
      updateError = e;
    } finally {
      clearTimeout(persistenceTimeoutId);
    }

    if (updateError) {
      throw new Error(`Failed to save note updates: ${updateError.message ?? updateError}`);
    }

    if (!updatedRows || updatedRows.length === 0) {
      // 0 rows updated: another worker may have updated the note status. Reconcile with DB.
      let latestNote: any = null;
      const remainingReconcileMs = Math.max(
        1000,
        TOTAL_BUDGET_MS - (Date.now() - requestStartTime) - 1000,
      );
      const reconcileController = new AbortController();
      const reconcileTimeoutId = setTimeout(
        () => reconcileController.abort(),
        remainingReconcileMs,
      );
      try {
        const res = await adminClient
          .from("notes")
          .select("status, error_message")
          .eq("id", noteId)
          .abortSignal(reconcileController.signal)
          .maybeSingle();
        latestNote = res.data;
      } catch (_) {
      } finally {
        clearTimeout(reconcileTimeoutId);
      }

      if (latestNote?.status === "ready") {
        return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
      }

      if (
        latestNote?.status === "processing" &&
        typeof latestNote.error_message === "string" &&
        latestNote.error_message.startsWith("lease:")
      ) {
        const parts = latestNote.error_message.split(":");
        if (parts.length >= 3) {
          const exp = new Date(parts.slice(2).join(":"));
          if (exp.getTime() > Date.now()) {
            return jsonResponse({
              status: "processing",
              note_id: noteId,
              message: "Synthesis in progress by another worker.",
            });
          }
        }
      }

      throw new Error(
        `Failed to claim note completion: status is '${latestNote?.status ?? "unknown"}' instead of 'processing'`,
      );
    }

    return jsonResponse({ status: "ready", note_id: noteId });
  } catch (err) {
    if (audioQuotaDeducted) {
      await refundQuotaBestEffort(audioQuotaMinutes);
    }
    const safeMsg = sanitizeErrorMessage(err);
    const RESERVED_RESPONSE_MS = 500;
    const recoveryDeadline = requestStartTime + TOTAL_BUDGET_MS - RESERVED_RESPONSE_MS;

    const remainingCatchMs = Math.min(8000, recoveryDeadline - Date.now());
    if (remainingCatchMs <= 0) {
      return jsonResponse(
        {
          note_id: noteId,
          error: "Note synthesis is unresolved or busy. Please retry in a few moments.",
          retry_after: 5,
        },
        503,
      );
    }
    const failController = new AbortController();
    const failTimeoutId = setTimeout(() => failController.abort(), remainingCatchMs);

    let failRows: any[] | null = null;
    let failError: any = null;
    try {
      const res = await adminClient
        .from("notes")
        .update({
          status: "failed",
          error_message: safeMsg,
          updated_at: new Date().toISOString(),
        })
        .eq("id", noteId)
        .eq("status", "processing")
        .eq("error_message", leaseTag)
        .select("id, status")
        .abortSignal(failController.signal);
      failRows = res.data;
      failError = res.error;
    } catch (e) {
      failError = e;
    } finally {
      clearTimeout(failTimeoutId);
    }

    if (failError || !failRows || failRows.length === 0) {
      // Failure update failed or lease was lost. Reconcile current row.
      const remainingReconcileMs = recoveryDeadline - Date.now();
      if (remainingReconcileMs <= 0) {
        return jsonResponse(
          {
            note_id: noteId,
            error: "Note synthesis is unresolved or busy. Please retry in a few moments.",
            retry_after: 5,
          },
          503,
        );
      }
      let currentNote: any = null;
      const reconcileController = new AbortController();
      const reconcileTimeoutId = setTimeout(
        () => reconcileController.abort(),
        remainingReconcileMs,
      );
      try {
        const res = await adminClient
          .from("notes")
          .select("status, error_message")
          .eq("id", noteId)
          .abortSignal(reconcileController.signal)
          .maybeSingle();
        currentNote = res.data;
      } catch (_) {
      } finally {
        clearTimeout(reconcileTimeoutId);
      }

      if (currentNote?.status === "ready") {
        return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
      }

      if (currentNote?.status === "failed") {
        return jsonResponse(
          {
            status: "failed",
            note_id: noteId,
            error: currentNote.error_message ?? safeMsg,
          },
          200,
        );
      }

      // If our own lease is still on the row, release it so future requests can claim it immediately
      let leaseStillHeld = true;
      if (currentNote?.error_message === leaseTag) {
        const remainingReleaseMs = recoveryDeadline - Date.now();
        if (remainingReleaseMs <= 0) {
          return jsonResponse(
            {
              note_id: noteId,
              error: "Note synthesis is unresolved or busy. Please retry in a few moments.",
              retry_after: 5,
            },
            503,
          );
        }
        const releaseController = new AbortController();
        const releaseTimeoutId = setTimeout(
          () => releaseController.abort(),
          remainingReleaseMs,
        );
        try {
          const { data: releaseRows, error: releaseErr } = await adminClient
            .from("notes")
            .update({
              status: "failed",
              error_message: safeMsg,
              updated_at: new Date().toISOString(),
            })
            .eq("id", noteId)
            .eq("error_message", leaseTag)
            .select("id")
            .abortSignal(releaseController.signal);
          if (!releaseErr && releaseRows && releaseRows.length > 0) {
            return jsonResponse(
              {
                status: "failed",
                note_id: noteId,
                error: safeMsg,
                debug_reason: buildDebugReason(err),
              },
              200,
            );
          }
        } catch (_) {
        } finally {
          clearTimeout(releaseTimeoutId);
        }
      } else if (
        currentNote?.status === "processing" &&
        typeof currentNote.error_message === "string" &&
        currentNote.error_message.startsWith("lease:")
      ) {
        // Return processing only when the stored lease belongs to a different worker and is still unexpired
        const parts = currentNote.error_message.split(":");
        if (parts.length >= 3) {
          const exp = new Date(parts.slice(2).join(":"));
          if (exp.getTime() > Date.now()) {
            return jsonResponse({
              status: "processing",
              note_id: noteId,
              message: "Failure not persisted; another worker is currently active.",
            });
          }
        }
      }

      // Re-read row if budget permits to determine if lease is genuinely still active
      let retrySeconds = 5;
      if (remainingBudgetMs() > 1500) {
        try {
          const { data: freshNote } = await adminClient
            .from("notes")
            .select("status, error_message")
            .eq("id", noteId)
            .abortSignal(AbortSignal.timeout(1000))
            .maybeSingle();
          if (freshNote?.status === "ready") {
            return jsonResponse({ status: "ready", note_id: noteId, idempotent: true });
          }
          if (freshNote?.status === "failed") {
            return jsonResponse(
              { status: "failed", note_id: noteId, error: freshNote.error_message || safeMsg },
              200,
            );
          }
          if (
            freshNote?.status === "processing" &&
            typeof freshNote?.error_message === "string" &&
            freshNote.error_message.startsWith("lease:")
          ) {
            const parts = freshNote.error_message.split(":");
            if (parts.length >= 3) {
              const exp = new Date(parts.slice(2).join(":"));
              const remainingSec = Math.ceil((exp.getTime() - Date.now()) / 1000);
              if (remainingSec > 0) {
                retrySeconds = remainingSec;
              }
            }
          }
        } catch (_) {}
      }

      return jsonResponse(
        {
          error: `Note processing status unresolved. Please retry in ${retrySeconds} seconds.`,
          note_id: noteId,
          retry_after: retrySeconds,
        },
        503,
      );
    }

    return jsonResponse({ status: "failed", note_id: noteId, error: safeMsg }, 200);
  }
});
