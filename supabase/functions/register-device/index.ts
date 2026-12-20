import { firebaseUidFromVerifiedRequest } from "../_shared/firebase_uid.ts";
import { createAdminClient } from "../_shared/admin_client.ts";

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405 });
  }

  // UID selalu berasal dari Firebase ID token yang sudah lolos gateway
  // verify_jwt dan pemeriksaan issuer/audience/sub di helper.
  const uid = firebaseUidFromVerifiedRequest(request);
  if (!uid) return Response.json({ error: "unauthorized" }, { status: 401 });

  let input: Record<string, unknown>;
  try {
    input = await request.json();
  } catch {
    return Response.json({ error: "invalid_json" }, { status: 400 });
  }

  const token = typeof input.token === "string" ? input.token.trim() : "";
  const platform = input.platform === "ios" ? "ios" : "android";
  if (token.length < 40 || token.length > 4096) {
    return Response.json({ error: "invalid_token" }, { status: 400 });
  }

  let supabase: ReturnType<typeof createAdminClient>;
  try {
    supabase = createAdminClient();
  } catch {
    return Response.json({ error: "service_unavailable" }, { status: 503 });
  }

  // RPC memakai INSERT ... ON CONFLICT ... WHERE owner sama dalam satu
  // statement database. Token milik akun lain tidak dapat direbut melalui
  // race antara SELECT dan UPSERT.
  const { data: registered, error } = await supabase.rpc("register_push_token", {
    p_token: token,
    p_user_id: uid,
    p_platform: platform,
  });

  if (error) {
    console.error("Device registration failed", error.code);
    return Response.json({ error: "registration_failed" }, { status: 500 });
  }
  if (registered !== true) {
    return Response.json({ error: "token_already_registered" }, { status: 409 });
  }

  return Response.json({ registered: true });
});
