// revenuecat-webhook/index.ts
// Receives RevenueCat webhook events, resolves linked Supabase user IDs (including TRANSFER & aliases),
// reconciles authoritative subscriber state using RevenueCat request_date_ms, and persists atomically.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.48.1";
import {
  WebhookPlanMapping,
  evaluateSubscriberProEntitlement,
  extractAffectedUsers,
  extractRevenueCatObservationIso,
} from "./mapper.ts";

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
    "Access-Control-Allow-Headers": "authorization, content-type",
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

async function fetchAuthoritativeSubscriberState(
  userId: string,
  rcSecretKey: string,
): Promise<{ mapping: WebhookPlanMapping; observedAtIso: string }> {
  const rcResp = await fetch(
    `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`,
    {
      headers: {
        Authorization: `Bearer ${rcSecretKey}`,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(8000),
    },
  );
  if (!rcResp.ok) {
    const errText = await rcResp.text();
    throw new Error(`RevenueCat API HTTP ${rcResp.status}: ${errText}`);
  }
  const rcJson = (await rcResp.json()) as Record<string, unknown>;
  const mapping = evaluateSubscriberProEntitlement(rcJson);
  const observedAtIso = extractRevenueCatObservationIso(rcJson);
  if (!mapping || !observedAtIso) {
    throw new Error("Invalid RevenueCat subscriber envelope or missing request_date_ms");
  }
  return { mapping, observedAtIso };
}

function constantTimeEquals(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const bufA = enc.encode(a);
  const bufB = enc.encode(b);
  if (bufA.length !== bufB.length) return false;
  let diff = 0;
  for (let i = 0; i < bufA.length; i++) {
    diff |= bufA[i] ^ bufB[i];
  }
  return diff === 0;
}

Deno.serve(async (req: Request) => {
  if (isOriginDisallowed(req)) {
    return jsonResponse({ error: "origin_not_allowed" }, 403);
  }
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: buildCorsHeaders(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const expectedAuth = Deno.env.get("REVENUECAT_WEBHOOK_AUTH_HEADER");
  if (!expectedAuth) {
    return jsonResponse(
      { error: "Webhook authorization secret not configured." },
      500,
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (
    !constantTimeEquals(authHeader, expectedAuth) &&
    !constantTimeEquals(authHeader, `Bearer ${expectedAuth}`)
  ) {
    return jsonResponse({ error: "Unauthorized webhook request" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const rcSecretKey = Deno.env.get("REVENUECAT_SECRET_API_KEY");
  if (!supabaseUrl || !supabaseServiceKey) {
    return jsonResponse({ error: "Missing database settings." }, 500);
  }

  let rawPayload: unknown;
  try {
    rawPayload = await req.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON payload" }, 400);
  }

  if (
    typeof rawPayload !== "object" ||
    rawPayload === null ||
    Array.isArray(rawPayload)
  ) {
    return jsonResponse({ error: "Invalid webhook payload" }, 400);
  }

  const payload = rawPayload as Record<string, unknown>;
  const rawEvent = payload.event;
  const event =
    typeof rawEvent === "object" && rawEvent !== null && !Array.isArray(rawEvent)
      ? (rawEvent as Record<string, unknown>)
      : payload;
  const eventType = typeof event.type === "string" ? event.type : "";
  if (!eventType) {
    return jsonResponse({ error: "Missing event type" }, 400);
  }

  const affectedUsers = extractAffectedUsers(event);
  if (affectedUsers.length === 0) {
    const hasAnyIdentity =
      typeof event.app_user_id === "string" ||
      typeof event.original_app_user_id === "string" ||
      (Array.isArray(event.aliases) && event.aliases.length > 0) ||
      eventType === "TRANSFER";
    if (!hasAnyIdentity) {
      return jsonResponse({ error: "Missing user identifiers in event" }, 400);
    }
    return jsonResponse({
      ignored: true,
      reason: "No Supabase UUID found in user identifiers",
      eventType,
    });
  }

  const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (!rcSecretKey) {
    return jsonResponse(
      {
        error:
          "REVENUECAT_SECRET_API_KEY is required to reconcile subscriber entitlements.",
      },
      503,
    );
  }

  const results: Array<Record<string, unknown>> = [];
  const failures: Array<{ user_id: string; status: number; error: string }> = [];

  for (const { supabaseUuid, rcAppUserId } of affectedUsers) {
    let resolved: { mapping: WebhookPlanMapping; observedAtIso: string };
    try {
      resolved = await fetchAuthoritativeSubscriberState(rcAppUserId, rcSecretKey);
    } catch (err) {
      console.error(`[revenuecat-webhook] Reconciliation failed for ${supabaseUuid}:`, err);
      failures.push({
        user_id: supabaseUuid,
        status: 503,
        error: "Temporary failure reconciling subscriber state with RevenueCat.",
      });
      continue;
    }

    const { data: rpcData, error: rpcErr } = await adminClient.rpc(
      "upsert_subscription_state",
      {
        p_user_id: supabaseUuid,
        p_plan: resolved.mapping.plan,
        p_subscription_status: resolved.mapping.subscription_status,
        p_observed_at: resolved.observedAtIso,
        p_rc_app_user_id: rcAppUserId,
      },
    );

    if (rpcErr) {
      // If a transferred_from account was deleted in auth.users (FK 23503), skip permanently so live recipients still reconcile
      if (rpcErr.code === "23503") {
        console.warn(`[revenuecat-webhook] Skipping deleted auth user ${supabaseUuid} (FK 23503)`);
        results.push({ user_id: supabaseUuid, skipped: true, reason: "deleted_auth_user" });
        continue;
      }
      console.error(`[revenuecat-webhook] Atomic upsert failed for ${supabaseUuid}:`, rpcErr);
      failures.push({
        user_id: supabaseUuid,
        status: 500,
        error: "Failed to persist subscription status",
      });
      continue;
    }

    results.push({
      user_id: supabaseUuid,
      ...(typeof rpcData === "object" && rpcData !== null ? rpcData : {}),
    });
  }

  if (failures.length > 0) {
    const status = failures.some((f) => f.status === 503) ? 503 : 500;
    return jsonResponse(
      {
        error: "Partial failure reconciling subscriber state.",
        results,
        failures,
      },
      status,
    );
  }

  return jsonResponse({
    ok: true,
    eventType,
    results,
  });
});
