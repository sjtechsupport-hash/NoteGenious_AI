// index.ts
// Supabase Deno Edge Function: note-chat
// Semantic grounded conversational Q&A over NoteGenius AI notes

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.48.1";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import {
  chunkNote,
  generateEmbedding,
  rankChunks,
} from "./embeddings.ts";
import {
  ChatHistoryItem,
  askGeminiAboutNote,
} from "./gemini.ts";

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

// Module-level in-memory cache for chunk embeddings across questions on the same note revision
const chunkEmbeddingCache = new Map<string, number[]>();
const MAX_CACHE_SIZE = 1000;

function getCachedChunkEmbedding(key: string): number[] | undefined {
  return chunkEmbeddingCache.get(key);
}

function setCachedChunkEmbedding(key: string, vector: number[]) {
  if (chunkEmbeddingCache.size >= MAX_CACHE_SIZE) {
    const firstKey = chunkEmbeddingCache.keys().next().value;
    if (firstKey) chunkEmbeddingCache.delete(firstKey);
  }
  chunkEmbeddingCache.set(key, vector);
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
      return jsonResponse({ error: "Server configuration error: missing Supabase credentials" }, 500);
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
      return jsonResponse({ error: "Missing or invalid 'noteId' field" }, 400, req);
    }

    const question = body.question;
    if (
      typeof question !== "string" ||
      question.trim().length === 0 ||
      question.trim().length > 2000
    ) {
      return jsonResponse(
        { error: "Question must be between 1 and 2000 characters" },
        400,
        req,
      );
    }

    const rawDeviceHash =
      typeof body.deviceHash === "string"
        ? body.deviceHash
        : typeof body.device_hash === "string"
        ? body.device_hash
        : "";
    const deviceHash = rawDeviceHash.trim();

    const conversationHistory: ChatHistoryItem[] = [];
    if (Array.isArray(body.conversationHistory)) {
      for (const item of body.conversationHistory.slice(-10)) {
        if (
          item &&
          typeof item === "object" &&
          (item.role === "user" || item.role === "assistant" || item.role === "system") &&
          typeof item.content === "string"
        ) {
          conversationHistory.push({
            role: item.role,
            content: item.content.slice(0, 4000),
          });
        }
      }
    }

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

    // Verify caller identity explicitly
    const { data: userData, error: userError } = await supabase.auth.getUser();
    if (userError || !userData?.user) {
      return jsonResponse({ error: "Unauthorized: Invalid or expired token" }, 401);
    }
    const userId = userData.user.id;

    const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const rateLimitResp = await enforceRateLimit(
      adminClient,
      userId,
      "note-chat",
      20,
      60,
      buildCorsHeaders(req),
    );
    if (rateLimitResp) return rateLimitResp;

    // Fetch Note
    const { data: note, error: noteError } = await supabase
      .from("notes")
      .select("id, user_id, title, summary_markdown, key_takeaways, action_items, raw_transcript, flashcards, quiz_questions, updated_at")
      .eq("id", noteId.trim())
      .single();

    if (noteError || !note) {
      return jsonResponse(
        { error: `Note not found or access denied for ID: ${noteId}` },
        404,
      );
    }

    // Chunk Note Content
    const chunks = chunkNote(note);
    if (chunks.length === 0) {
      return jsonResponse({
        answer: "This note has no text content available to query.",
        sources: [],
      });
    }

    // Enforce atomic server-side device/billing-cycle AI minute quota (1 minute per chat call) before calling Gemini
    const { data: quotaData, error: quotaError } = await adminClient.rpc(
      "consume_ai_quota",
      {
        p_user_id: userId,
        p_feature: "chat-note",
        p_minutes: 1,
        p_note_id: noteId.trim(),
        p_device_hash: deviceHash || null,
      },
    );

    if (quotaError || !quotaData) {
      console.error("[note-chat] Quota check failed:", quotaError);
      return jsonResponse(
        { error: "Unable to verify AI quota right now. Please retry." },
        503,
      );
    }

    if (!quotaData.allowed) {
      const tier = quotaData.plan === "pro" ? "pro" : "free";
      return jsonResponse(
        {
          error: tier === "pro"
            ? "Pro AI minute quota exhausted for this billing cycle."
            : "Free 15-minute device trial exhausted. Upgrade to Pro for 300 minutes/month.",
          code: "quota_exceeded",
          tier,
          plan: tier,
          minutes_left: quotaData.remaining_minutes ?? 0,
          remaining_minutes: quotaData.remaining_minutes ?? 0,
          limit_minutes: quotaData.limit_minutes ?? 15,
          reset_at: quotaData.reset_at ?? null,
        },
        403,
      );
    }

    // Build retrieval query including context from recent turns for follow-up questions
    const recentHistory = conversationHistory
      .slice(-2)
      .map((m) => `${m.role}: ${m.content}`)
      .join("\n");
    const retrievalQuery = recentHistory
      ? `${recentHistory}\nuser: ${question.trim()}`
      : question.trim();

    const questionEmbedding = await generateEmbedding(retrievalQuery, geminiApiKey);

    // Embed chunks concurrently, reusing cached vectors for the same note revision
    const noteRev = String(note.updated_at || "v1");
    await Promise.all(
      chunks.map(async (chunk) => {
        const cacheKey = `${note.id}:${noteRev}:${chunk.section}:${chunk.text}`;
        const cached = getCachedChunkEmbedding(cacheKey);
        if (cached) {
          chunk.embedding = cached;
        } else {
          const vec = await generateEmbedding(chunk.text, geminiApiKey);
          chunk.embedding = vec;
          setCachedChunkEmbedding(cacheKey, vec);
        }
      }),
    );

    const topChunks = rankChunks(questionEmbedding, chunks, 4);
    const sourceTexts = topChunks.map((c) => `[${c.section}] ${c.text}`);

    // Synthesize grounded answer
    const result = await askGeminiAboutNote(
      question.trim(),
      sourceTexts,
      conversationHistory,
      geminiApiKey,
    );

    return jsonResponse({
      answer: result.answer,
      sources: result.sources,
    });
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    console.error(`[note-chat] Error: ${message}`);

    const safeMessage = message.includes("rate limit")
      ? "AI rate limit reached. Please wait a moment and try again."
      : "Failed to process chat question. Please retry.";

    return jsonResponse({ error: safeMessage }, 500);
  }
});
