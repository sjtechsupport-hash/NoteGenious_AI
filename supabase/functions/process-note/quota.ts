// quota.ts
// Quota calculation and response formatting helpers for process-note

export interface QuotaCheckResult {
  allowed: boolean;
  remaining_minutes: number;
  limit_minutes: number;
  ai_minutes_used: number;
  reset_at: string;
  plan: string;
}

export function estimateAudioMinutes(durationSeconds: unknown): number {
  const numeric = typeof durationSeconds === "number"
    ? durationSeconds
    : Number(durationSeconds);
  if (!Number.isFinite(numeric) || numeric <= 0) {
    return 1;
  }
  return Math.max(1, Math.ceil(numeric / 60));
}

export function buildQuotaExceededBody(
  result: QuotaCheckResult,
  noteId?: string,
): Record<string, unknown> {
  const tier = result.plan === "pro" ? "pro" : "free";
  return {
    error: tier === "pro"
      ? "You've used all your monthly Pro AI Credits. Credits reset on your next billing cycle."
      : "You've used all your free AI Credits. Upgrade to Pro for 300 credits/month.",
    code: "quota_exceeded",
    tier,
    plan: tier,
    minutes_left: result.remaining_minutes,
    remaining_minutes: result.remaining_minutes,
    limit_minutes: result.limit_minutes,
    reset_at: result.reset_at ?? null,
    ...(noteId ? { note_id: noteId } : {}),
  };
}
