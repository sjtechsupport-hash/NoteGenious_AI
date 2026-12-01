// index.ts
// Supabase Deno Edge Function: translate-note
// Multilingual translation pipeline for NoteGenius AI study notes

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.48.1";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import { isValidLanguageCode, normalizeLanguageCode } from "./languages.ts";
import { translateNoteWithGemini } from "./gemini.ts";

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

Deno.serve(async (req: Request) => {
  if (isOriginDisallowed(req)) {
    return jsonResponse({ error: "origin_not_allowed" }, 403);
  }
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: buildCorsHeaders(req) });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed. Use POST." }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader || !authHeader.startsWith("Bearer ")) {
      return jsonResponse({ error: "Unauthorized: Missing Authorization header" }, 401);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const geminiApiKey = Deno.env.get("GEMINI_API_KEY");

    if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceKey) {
      return jsonResponse(
        { error: "Server configuration error: missing Supabase credentials" },
        500,
      );
    }

    let body: Record<string, unknown>;
    try {
      const rawBody = await req.text();
      if (new TextEncoder().encode(rawBody).byteLength > 65536) {
        return jsonResponse({ error: "Request payload too large" }, 413, req);
      }
      const parsed = JSON.parse(rawBody);
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return jsonResponse({ error: "Request body must be a JSON object" }, 400, req);
      }
      body = parsed as Record<string, unknown>;
    } catch (_e) {
      return jsonResponse({ error: "Invalid JSON in request body" }, 400, req);
    }

    const noteId = body.noteId;
    if (typeof noteId !== "string" || noteId.trim().length === 0) {
      return jsonResponse({ error: "Missing or invalid 'noteId' field" }, 400);
    }

    // Support single targetLanguage or targetLanguages array (defaulting to 'en' when omitted)
    let requestedLang = "en";
    if (typeof body.targetLanguage === "string" && body.targetLanguage.trim().length > 0) {
      requestedLang = body.targetLanguage.trim();
    } else if (Array.isArray(body.targetLanguages) && body.targetLanguages.length > 0) {
      requestedLang = String(body.targetLanguages[0]).trim();
    } else if (body.targetLanguage !== undefined || body.targetLanguages !== undefined) {
      return jsonResponse(
        { error: "Invalid 'targetLanguage' or 'targetLanguages' field" },
        400,
      );
    }

    if (!isValidLanguageCode(requestedLang)) {
      return jsonResponse(
        { error: `Invalid or unsupported target language: "${requestedLang}"` },
        400,
      );
    }

    const targetLang = normalizeLanguageCode(requestedLang);
    const forceRefresh = Boolean(body.forceRefresh);
    const rawDeviceHash =
      typeof body.deviceHash === "string"
        ? body.deviceHash
        : typeof body.device_hash === "string"
        ? body.device_hash
        : "";
    const deviceHash = rawDeviceHash.trim();

    // Authenticated Supabase client
    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: {
        headers: { Authorization: authHeader },
      },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    });

    const { data: userData, error: userErr } = await supabase.auth.getUser();
    if (userErr || !userData?.user) {
      return jsonResponse({ error: "Unauthorized: Invalid or expired token" }, 401);
    }
    const userId = userData.user.id;

    const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const rateLimitResp = await enforceRateLimit(
      adminClient,
      userId,
      "translate-note",
      12,
      60,
      buildCorsHeaders(req),
    );
    if (rateLimitResp) return rateLimitResp;

    // Fetch Note
    const { data: note, error: noteError } = await supabase
      .from("notes")
      .select(
        "id, user_id, title, summary_markdown, cheat_sheet_markdown, key_takeaways, action_items, flashcards, quiz_questions, translations, updated_at",
      )
      .eq("id", noteId.trim())
      .single();

    if (noteError || !note) {
      return jsonResponse(
        { error: `Note not found or access denied for ID: ${noteId}` },
        404,
      );
    }

    const existingTranslations =
      (note.translations as Record<string, unknown>) || {};

    // Zero-credit translation: lightweight anti-abuse guard (max 3 unique languages per note on Free tier; unlimited on Pro)
    const { data: profile } = await adminClient
      .from("profiles")
      .select("plan, subscription_tier")
      .eq("id", userId)
      .maybeSingle();

    const isPro =
      profile?.plan === "pro" || profile?.subscription_tier === "pro";

    // F-01 & F-04: Atomic server-side slot & refresh reservation via service_role RPC
    const { data: slotData, error: slotErr } = await adminClient.rpc(
      "reserve_translation_slot",
      {
        p_note_id: noteId.trim(),
        p_user_id: userId,
        p_target_lang: targetLang,
        p_is_pro: isPro,
        p_force_refresh: forceRefresh,
      },
    );

    if (slotErr || !slotData) {
      console.error("[translate-note] reserve_translation_slot failed:", slotErr);
      return jsonResponse(
        { error: "Unable to verify translation eligibility. Please retry." },
        503,
        req,
      );
    }

    if (slotData.not_found) {
      return jsonResponse(
        { error: `Note not found or access denied for ID: ${noteId}` },
        404,
        req,
      );
    }

    if (slotData.cached) {
      return jsonResponse({
        success: true,
        cached: true,
        targetLanguage: targetLang,
        translation: slotData.translation,
        translations: slotData.translations ?? existingTranslations,
      }, 200, req);
    }

    if (slotData.limit_reached) {
      return jsonResponse(
        {
          error:
            "Free plan supports up to 3 translated languages per note. Upgrade to Pro for unlimited languages.",
          code: "translation_limit_reached",
        },
        403,
        req,
      );
    }

    const reservedRefreshCount = Number(slotData.refresh_count ?? 0);

    // Execute translation pipeline with Gemini
    const translatedBundle = await translateNoteWithGemini(
      note,
      targetLang,
      geminiApiKey,
    );
    const persistedBundle = {
      ...translatedBundle,
      _refresh_count: reservedRefreshCount,
    };

    // Atomically merge translatedBundle into public.notes.translations
    // Fetch latest translations and updated_at for optimistic CAS concurrency
    let persistSuccess = false;
    let mergedTranslations: Record<string, unknown> = {
      ...existingTranslations,
      [targetLang]: persistedBundle,
    };

    const maxRetries = 3;
    for (let attempt = 0; attempt < maxRetries; attempt++) {
      const { data: freshRow, error: fetchFreshError } = await supabase
        .from("notes")
        .select(
          "title, summary_markdown, key_takeaways, action_items, flashcards, quiz_questions, translations, updated_at",
        )
        .eq("id", noteId.trim())
        .single();

      if (fetchFreshError || !freshRow) {
        continue;
      }

      // Reject saving translation if any source note content changed during translation
      const isEquivalent = (a: unknown, b: unknown) =>
        JSON.stringify(a ?? null) === JSON.stringify(b ?? null);

      if (
        freshRow.title !== note.title ||
        freshRow.summary_markdown !== note.summary_markdown ||
        !isEquivalent(freshRow.key_takeaways, note.key_takeaways) ||
        !isEquivalent(freshRow.action_items, note.action_items) ||
        !isEquivalent(freshRow.flashcards, note.flashcards) ||
        !isEquivalent(freshRow.quiz_questions, note.quiz_questions)
      ) {
        return jsonResponse(
          {
            error:
              "Source note content was modified during translation. Please retry with the latest note.",
          },
          409,
        );
      }

      const currentDbTranslations =
        freshRow.translations && typeof freshRow.translations === "object"
          ? (freshRow.translations as Record<string, unknown>)
          : {};

      mergedTranslations = {
        ...currentDbTranslations,
        [targetLang]: persistedBundle,
      };

      const newTimestamp = new Date().toISOString();
      const updateQuery = adminClient
        .from("notes")
        .update({
          translations: mergedTranslations,
          updated_at: newTimestamp,
        })
        .eq("id", noteId.trim())
        .eq("user_id", userId);

      if (freshRow.updated_at) {
        updateQuery.eq("updated_at", freshRow.updated_at);
      }

      const { data: updatedRows, error: updateError } = await updateQuery.select("id");

      if (!updateError && updatedRows && updatedRows.length > 0) {
        persistSuccess = true;
        break;
      }
    }

    if (!persistSuccess) {
      console.error(
        `[translate-note] Failed to persist translation atomically after ${maxRetries} attempts`,
      );
      return jsonResponse(
        {
          error:
            "Failed to persist translation due to concurrent write conflict. Please retry.",
        },
        500,
      );
    }

    return jsonResponse({
      success: true,
      cached: false,
      targetLanguage: targetLang,
      translation: translatedBundle,
      translations: mergedTranslations,
    });
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    console.error(`[translate-note] Error: ${message}`);

    const safeMessage = message.includes("rate limit")
      ? "AI rate limit reached. Please wait a moment and try again."
      : "Failed to translate note. Please retry.";

    return jsonResponse({ error: safeMessage }, 500);
  }
});
