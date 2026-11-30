// mapper.ts
// Pure RevenueCat webhook event, identity resolution, and subscriber state mapping helpers

export interface WebhookPlanMapping {
  plan: "free" | "pro";
  subscription_status: string;
}

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isSupabaseUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_REGEX.test(value.trim());
}

export interface AffectedUserIdentity {
  supabaseUuid: string;
  rcAppUserId: string;
}

/**
 * Resolves all distinct Supabase UUIDs affected by a RevenueCat webhook event,
 * preserving the original case-sensitive RevenueCat App User ID for API lookups
 * while normalizing the Supabase UUID for database persistence.
 */
export function extractAffectedUsers(
  event: Record<string, unknown>,
): AffectedUserIdentity[] {
  const seen = new Map<string, AffectedUserIdentity>();
  const addIfUuid = (val: unknown, overwrite = false) => {
    if (isSupabaseUuid(val)) {
      const trimmed = val.trim();
      const lower = trimmed.toLowerCase();
      if (overwrite || !seen.has(lower)) {
        seen.set(lower, {
          supabaseUuid: lower,
          rcAppUserId: trimmed,
        });
      }
    }
  };

  const eventType = typeof event.type === "string" ? event.type : "";
  if (eventType === "TRANSFER") {
    if (Array.isArray(event.transferred_from)) {
      for (const id of event.transferred_from) addIfUuid(id, false);
    }
    if (Array.isArray(event.transferred_to)) {
      for (const id of event.transferred_to) addIfUuid(id, true);
    }
    return Array.from(seen.values());
  }

  addIfUuid(event.app_user_id);
  addIfUuid(event.original_app_user_id);
  if (Array.isArray(event.aliases)) {
    for (const alias of event.aliases) addIfUuid(alias);
  }
  return Array.from(seen.values());
}

export function extractAffectedUserUuids(
  event: Record<string, unknown>,
): string[] {
  return extractAffectedUsers(event).map((u) => u.supabaseUuid);
}

export function evaluateSubscriberProEntitlement(
  subscriberJson: Record<string, unknown>,
  nowMs = Date.now(),
): WebhookPlanMapping | null {
  const subscriber = subscriberJson.subscriber;
  if (!subscriber || typeof subscriber !== "object" || Array.isArray(subscriber)) {
    return null;
  }
  const entitlements = (subscriber as Record<string, unknown>).entitlements;
  if (!entitlements || typeof entitlements !== "object" || Array.isArray(entitlements)) {
    return null;
  }

  const pro = (entitlements as Record<string, unknown>).pro;
  if (!pro) {
    return { plan: "free", subscription_status: "inactive" };
  }
  if (typeof pro !== "object" || Array.isArray(pro)) {
    return null;
  }

  const proObj = pro as Record<string, unknown>;
  if (!("expires_date" in proObj)) {
    return null;
  }

  // Only explicit null indicates a lifetime / non-expiring entitlement
  if (proObj.expires_date === null) {
    return { plan: "pro", subscription_status: "active" };
  }

  if (typeof proObj.expires_date !== "string" || proObj.expires_date.trim() === "") {
    return null;
  }

  const expMs = Date.parse(proObj.expires_date);
  if (!Number.isFinite(expMs)) {
    return null;
  }
  if (expMs > nowMs) {
    return { plan: "pro", subscription_status: "active" };
  }

  // Keep Pro active while within RevenueCat billing grace period
  const graceDate = typeof proObj.grace_period_expires_date === "string"
    ? proObj.grace_period_expires_date
    : null;
  if (graceDate) {
    const graceMs = Date.parse(graceDate);
    if (Number.isFinite(graceMs) && graceMs > nowMs) {
      return { plan: "pro", subscription_status: "grace_period" };
    }
  }

  return { plan: "free", subscription_status: "expired" };
}

export function extractRevenueCatObservationIso(
  subscriberJson: Record<string, unknown>,
): string | null {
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

export function mapRevenueCatEventToPlan(
  eventType: string,
  entitlementIds: string[] = [],
  expirationAtMs?: number | null,
  nowMs = Date.now(),
): WebhookPlanMapping | null {
  // Require an explicit positive match for the 'pro' entitlement
  const hasPro = entitlementIds.includes("pro");

  switch (eventType) {
    case "INITIAL_PURCHASE":
    case "RENEWAL":
    case "UNCANCELLATION":
    case "NON_RENEWING_PURCHASE":
    case "PRODUCT_CHANGE": {
      if (!hasPro) {
        // Purchase events only include entitlements for that single product;
        // do not downgrade an existing Pro subscriber based on a non-Pro event alone.
        return null;
      }
      if (typeof expirationAtMs === "number" && expirationAtMs <= nowMs) {
        // Cannot confirm whether another active product still grants 'pro' from
        // an expired single-product purchase/renewal event; require full reconciliation.
        return null;
      }
      return {
        plan: "pro",
        subscription_status: "active",
      };
    }

    case "CANCELLATION": {
      if (!hasPro) {
        return null;
      }
      // Only confirm active access when expiration is still in the future;
      // if already past expiration, require full subscriber reconciliation before downgrading
      // because another product may still grant Pro.
      if (typeof expirationAtMs === "number" && expirationAtMs > nowMs) {
        return {
          plan: "pro",
          subscription_status: "cancelled",
        };
      }
      return null;
    }

    case "SUBSCRIPTION_PAUSED":
    case "BILLING_ISSUE":
    case "EXPIRATION":
      // Single-product pause, billing issue, or expiration events cannot confirm whether
      // another active subscription product still grants 'pro'. Preserve current access in
      // fallback mode; downgrades require full subscriber reconciliation via RevenueCat API.
      return null;

    default:
      return null;
  }
}
