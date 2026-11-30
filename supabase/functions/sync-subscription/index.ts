// sync-subscription/index.ts
// Server-verified subscription sync using RevenueCat REST API v1
// Uses atomic monotonic RPC upsert_subscription_state ordered by RevenueCat request_date_ms.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.48.1";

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

export function evaluateRevenueCatProEntitlement(
  subscriberJson: Record<string, unknown>,
  nowMs = Date.now(),
): { isPro: boolean; status: string } | null {
  const subscriber = subscriberJson.subscriber;
  if (!subscriber || typeof subscriber !== "object" || Array.isArray(subscriber)) {
    return null;
  }
  const entitlements = (subscriber as Record<string, unknown>).entitlements;
  if (!entitlements || typeof entitlements !== "object" || Array.isArray(entitlements)) {
    return null;
  }

  const entitlementsObj = entitlements as Record<string, unknown>;
  const pro =
    entitlementsObj.pro ??
    Object.entries(entitlementsObj).find(([k]) => k.toLowerCase() === "pro")?.[1];
  if (!pro) {
    return { isPro: false, status: "inactive" };
  }
  if (typeof pro !== "object" || Array.isArray(pro)) {
    return null;
  }

  const proObj = pro as Record<string, unknown>;
  if (!("expires_date" in proObj)) {
    return null;
  }

  if (proObj.expires_date === null) {
    return { isPro: true, status: "active" }; // Lifetime / non-expiring
  }

  if (typeof proObj.expires_date !== "string" || proObj.expires_date.trim() === "") {
    return null;
  }

  const expMs = Date.parse(proObj.expires_date);
  if (!Number.isFinite(expMs)) {
    return null;
  }
  if (expMs > nowMs) {
    return { isPro: true, status: "active" };
  }

  const graceDate = typeof proObj.grace_period_expires_date === "string"
    ? proObj.grace_period_expires_date
    : null;
  if (graceDate) {
    const graceMs = Date.parse(graceDate);
    if (Number.isFinite(graceMs) && graceMs > nowMs) {
      return { isPro: true, status: "grace_period" };
    }
  }

  return { isPro: false, status: "expired" };
}

function normalizeDeviceHash(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw.trim().toLowerCase();
  return /^[0-9a-f]{64}$/.test(cleaned) ? cleaned : "";
}

export async function resolveQuotaSnapshot(
  // deno-lint-ignore no-explicit-any
  userClient: any,
  effectivePlan: string,
  deviceHash: string,
): Promise<Record<string, unknown> | null> {
  // Defense-in-depth: Free users without a device_hash would trigger the
  // get_my_quota_status(null) -> 0/15 fallback; omit quota so client refresh wins.
  if (effectivePlan !== "pro" && !deviceHash) {
    return null;
  }

  try {
    const { data: qData } = await userClient.rpc("get_my_quota_status", {
      p_device_hash: deviceHash || null,
    });
    if (qData && typeof qData === "object" && !Array.isArray(qData)) {
      return qData as Record<string, unknown>;
    }
  } catch (_) {}
  return null;
}

function extractObservationIso(subscriberJson: Record<string, unknown>): string | null {
  const reqMs = subscriberJson.request_date_ms;
  if (typeof reqMs === "number" && Number.isFinite(reqMs) && reqMs > 0) {
    return new Date(reqMs).toISOString();
  }
  const reqDate = subscriberJson.request_date;
  if (typeof reqDate === "string") {
    const parsed = Date.parse(reqDate);
    if (Number.isFinite(parsed) && parsed > 0) {
      return new Date(parsed).toISOString();
    }
  }
  return null;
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

  const authHeader = req.headers.get("Authorization");
  if (!authHeader || !authHeader.startsWith("Bearer ")) {
    return jsonResponse({ error: "Missing Authorization header" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const rcSecretKey = Deno.env.get("REVENUECAT_SECRET_API_KEY");

  if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceKey) {
    return jsonResponse({ error: "Missing Supabase server configuration" }, 500);
  }

  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userErr } = await userClient.auth.getUser();
  if (userErr || !userData?.user) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }
  const userId = userData.user.id;

  if (!rcSecretKey) {
    return jsonResponse(
      {
        error: "RevenueCat server key not configured; relying on webhook sync.",
        synced: false,
      },
      501,
    );
  }

  let forceSync = false;
  let deviceHash = "";
  try {
    const rawBody = await req.text();
    if (rawBody.trim().length > 0 && new TextEncoder().encode(rawBody).byteLength <= 4096) {
      const parsed = JSON.parse(rawBody);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        forceSync = Boolean((parsed as Record<string, unknown>).force);
        const rawHash = (parsed as Record<string, unknown>).device_hash ??
          (parsed as Record<string, unknown>).deviceHash;
        deviceHash = normalizeDeviceHash(rawHash);
      }
    }
  } catch (_) {}

  const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Resolve bound case-sensitive RevenueCat App User ID & cooldown timestamp
  const { data: prof, error: profErr } = await adminClient
    .from("profiles")
    .select("revenuecat_app_user_id, subscription_updated_at, plan, subscription_status")
    .eq("id", userId)
    .maybeSingle();

  if (profErr) {
    console.error(`[sync-subscription] Profile read failed for ${userId}:`, profErr);
    return jsonResponse(
      { error: "Temporary failure reading subscription profile.", code: "PROFILE_READ_FAILED" },
      503,
      req,
    );
  }

  // F-08: 15-second per-user cooldown to prevent RevenueCat REST API hammering
  const lastSyncedMs =
    typeof prof?.subscription_updated_at === "string"
      ? Date.parse(prof.subscription_updated_at)
      : NaN;
  if (!forceSync && Number.isFinite(lastSyncedMs) && Date.now() - lastSyncedMs < 15_000) {
    const cachedPlan = (prof?.plan as string | undefined) ?? "free";
    const cachedQuota = await resolveQuotaSnapshot(
      userClient,
      cachedPlan,
      deviceHash,
    );
    return jsonResponse({
      synced: true,
      cached: true,
      plan: (cachedQuota?.plan as string | undefined) ?? cachedPlan,
      subscription_status:
        (cachedQuota?.subscription_status as string | undefined) ??
        prof?.subscription_status ??
        "inactive",
      quota: cachedQuota,
    }, 200, req);
  }

  const rcLookupId =
    typeof prof?.revenuecat_app_user_id === "string" &&
      prof.revenuecat_app_user_id.trim().length > 0
      ? prof.revenuecat_app_user_id.trim()
      : userId;

  let rcJson: Record<string, unknown>;
  try {
    const rcResp = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(rcLookupId)}`,
      {
        headers: {
          Authorization: `Bearer ${rcSecretKey}`,
          Accept: "application/json",
        },
        signal: AbortSignal.timeout(10000),
      },
    );

    if (!rcResp.ok) {
      const errText = await rcResp.text();
      console.error(`[sync-subscription] RevenueCat API error ${rcResp.status}: ${errText}`);
      return jsonResponse(
        {
          error: "Unable to verify subscription with RevenueCat.",
          code: `REVENUECAT_HTTP_${rcResp.status}`,
        },
        502,
        req,
      );
    }

    const decoded = await rcResp.json();
    if (!decoded || typeof decoded !== "object" || Array.isArray(decoded)) {
      return jsonResponse(
        { error: "Unable to verify subscription with RevenueCat." },
        502,
      );
    }
    rcJson = decoded as Record<string, unknown>;
  } catch (err) {
    console.error("[sync-subscription] RevenueCat verification request failed:", err);
    return jsonResponse(
      { error: "Unable to verify subscription with RevenueCat." },
      502,
    );
  }

  const evaluated = evaluateRevenueCatProEntitlement(rcJson);
  const observedAtIso = extractObservationIso(rcJson);
  if (!evaluated || !observedAtIso) {
    return jsonResponse(
      { error: "Invalid subscription snapshot from RevenueCat." },
      502,
    );
  }

  const newPlan = evaluated.isPro ? "pro" : "free";

  const { data: syncData, error: upsertErr } = await adminClient.rpc(
    "upsert_subscription_state",
    {
      p_user_id: userId,
      p_plan: newPlan,
      p_subscription_status: evaluated.status,
      p_observed_at: observedAtIso,
      p_rc_app_user_id: rcLookupId,
    },
  );

  if (upsertErr) {
    console.error("[sync-subscription] Atomic upsert failed:", upsertErr);
    return jsonResponse({ error: "Failed to persist profile plan" }, 500);
  }

  const effectivePlan = (syncData?.plan as string | undefined) ?? newPlan;
  const quotaData = await resolveQuotaSnapshot(
    userClient,
    effectivePlan,
    deviceHash,
  );

  const finalPlan = (quotaData?.plan as string | undefined) ?? effectivePlan;
  const finalStatus =
    (quotaData?.subscription_status as string | undefined) ??
    syncData?.subscription_status ??
    evaluated.status;

  return jsonResponse({
    synced: true,
    plan: finalPlan,
    subscription_status: finalStatus,
    quota: quotaData,
  }, 200, req);
});
