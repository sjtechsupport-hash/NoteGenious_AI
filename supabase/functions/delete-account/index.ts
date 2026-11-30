// supabase/functions/delete-account/index.ts
// Deletes user storage files (audio, note-pdfs, note-images), user-owned DB rows,
// unlinks device_trials (preserving device_hash anti-farming!), and deletes Auth user.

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
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
  if (origin && ALLOWED_ORIGINS.includes(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  return headers;
}

function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
  req?: Request,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...buildCorsHeaders(req),
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

async function clearUserBucketFolder(
  // deno-lint-ignore no-explicit-any
  adminClient: any,
  bucket: string,
  userId: string,
): Promise<void> {
  const { data: items, error: listErr } = await adminClient.storage
    .from(bucket)
    .list(userId, { limit: 1000 });
  if (listErr) {
    console.warn(`[delete-account] Bucket ${bucket} list failed:`, listErr);
    return;
  }
  if (!Array.isArray(items) || items.length === 0) return;

  const paths = items
    .filter((item: { name?: string }) => typeof item?.name === "string" && item.name.length > 0)
    .map((item: { name: string }) => `${userId}/${item.name}`);

  if (paths.length === 0) return;
  const { error: rmErr } = await adminClient.storage.from(bucket).remove(paths);
  if (rmErr) {
    console.warn(`[delete-account] Bucket ${bucket} remove failed:`, rmErr);
  }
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

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceKey) {
    return jsonResponse({ error: "Missing database settings." }, 500);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return jsonResponse({ error: "Missing Authorization header" }, 401);
  }

  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: authData, error: authErr } = await userClient.auth.getUser();
  if (authErr || !authData.user) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const userId = authData.user.id;
  const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 1. Delete user files across all private buckets
  for (const bucket of ["audio", "note-pdfs", "note-images", "note-podcasts"]) {
    await clearUserBucketFolder(adminClient, bucket, userId);
  }

  // 2. Preserve anti-farming device_hash while removing PII / user_id link
  const { error: unlinkErr } = await adminClient
    .from("device_trials")
    .update({ user_id: null })
    .eq("user_id", userId);
  if (unlinkErr) {
    console.error("[delete-account] Failed to unlink device_trials:", unlinkErr);
    return jsonResponse({ error: "Failed to clean up device trial linkage" }, 500);
  }

  // 3. Delete user-owned rows
  for (const table of ["notes", "usage_logs"]) {
    const { error: delErr } = await adminClient
      .from(table)
      .delete()
      .eq("user_id", userId);
    if (delErr) {
      console.error(`[delete-account] Failed deleting ${table}:`, delErr);
      return jsonResponse({ error: `Failed to delete ${table}` }, 500);
    }
  }

  const { error: profileErr } = await adminClient
    .from("profiles")
    .delete()
    .eq("id", userId);
  if (profileErr) {
    console.error("[delete-account] Failed deleting profile:", profileErr);
    return jsonResponse({ error: "Failed to delete profile" }, 500);
  }

  // 4. Delete Auth user
  const { error: authDelErr } = await adminClient.auth.admin.deleteUser(userId);
  if (authDelErr) {
    console.error("[delete-account] Auth user deletion failed:", authDelErr);
    return jsonResponse({ error: "Failed to delete auth account" }, 500);
  }

  return jsonResponse({ success: true });
});
