// supabase/functions/_shared/rateLimit.ts
// Shared DB-backed burst rate limiter for AI Edge Functions.

export async function enforceRateLimit(
  // deno-lint-ignore no-explicit-any
  supabaseAdmin: any,
  userId: string,
  endpoint: string,
  maxRequests: number,
  windowSeconds: number,
  corsHeaders: Record<string, string> = {},
): Promise<Response | null> {
  try {
    const { data, error } = await supabaseAdmin.rpc(
      "check_and_increment_rate_limit",
      {
        p_user_id: userId,
        p_endpoint: endpoint,
        p_max_requests: maxRequests,
        p_window_seconds: windowSeconds,
      },
    );

    if (error) {
      console.warn(`[rateLimit] RPC error on ${endpoint}; failing open`);
      return null;
    }

    const row = Array.isArray(data) ? data[0] : data;
    if (row && row.allowed === false) {
      const retryAfter =
        typeof row.retry_after_seconds === "number" && row.retry_after_seconds > 0
          ? row.retry_after_seconds
          : windowSeconds;

      return new Response(
        JSON.stringify({
          error: "rate_limited",
          message: "Too many requests. Please wait a moment and try again.",
          retry_after: retryAfter,
        }),
        {
          status: 429,
          headers: {
            ...corsHeaders,
            "Content-Type": "application/json",
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "Retry-After": String(retryAfter),
          },
        },
      );
    }

    return null;
  } catch {
    console.warn(`[rateLimit] Unexpected exception on ${endpoint}; failing open`);
    return null;
  }
}
