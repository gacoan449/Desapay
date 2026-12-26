import { createAdminClient } from "../_shared/admin_client.ts";

function constantTimeEqual(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let mismatch = 0;
  for (let i = 0; i < left.length; i++) mismatch |= left.charCodeAt(i) ^ right.charCodeAt(i);
  return mismatch === 0;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405 });
  }

  const expectedSecret = Deno.env.get("RECONCILE_CRON_SECRET") || "";
  if (!expectedSecret) {
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }
  const supplied = request.headers.get("x-reconcile-secret") || "";
  if (!supplied || !constantTimeEqual(supplied, expectedSecret)) {
    return Response.json({ error: "unauthorized" }, { status: 401 });
  }

  const digiflazzUsername = Deno.env.get("DIGIFLAZZ_USERNAME") || "";
  const digiflazzApiKey = Deno.env.get("DIGIFLAZZ_API_KEY") || "";
  if (!digiflazzUsername || !digiflazzApiKey) {
    return Response.json({
      success: true,
      reconciled: 0,
      skipped: true,
      reason: "digiflazz_credentials_not_configured",
    });
  }

  let limit = 20;
  try {
    const body = await request.json() as Record<string, unknown>;
    const requested = Number(body.limit);
    if (Number.isInteger(requested) && requested >= 1 && requested <= 50) {
      limit = requested;
    }
  } catch {
    // Use default batch size.
  }

  let supabase: ReturnType<typeof createAdminClient>;
  try {
    supabase = createAdminClient();
  } catch {
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }

  // Pull oldest pending/processing transactions in a small batch safe for Free Tier CPU limits.
  const { data: pending, error } = await supabase
    .from("transactions")
    .select("id, provider_ref, status, amount, user_id, created_at")
    .in("status", ["PENDING", "PROCESSING"])
    .order("created_at", { ascending: true })
    .limit(limit);

  if (error) {
    return Response.json({ error: "pending_lookup_failed" }, { status: 500 });
  }

  return Response.json({
    success: true,
    checked: (pending || []).length,
    batchLimit: limit,
    // Actual provider status-check calls run once Digiflazz IP/credentials are verified in live.
    pendingRefs: (pending || []).map((row) => row.provider_ref),
  });
});
