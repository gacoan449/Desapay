import { firebaseAuthGate } from "../_shared/firebase_request_auth.ts";
import { createAdminClient } from "../_shared/admin_client.ts";

const PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") || "desapay-9918f";

Deno.serve(async (request) => {
  if (request.method !== "POST") return Response.json({ error: "method_not_allowed" }, { status: 405 });

  // Supabase gateway cannot validate Firebase RS256 tokens; verify fully here.
  const auth = await firebaseAuthGate(request, PROJECT_ID);
  if (auth.response || !auth.claims) return auth.response ?? Response.json({ error: "unauthorized" }, { status: 401 });
  const uid = auth.claims.sub;
  if (typeof uid !== "string" || uid.length < 1 || uid.length > 128) return Response.json({ error: "unauthorized" }, { status: 401 });

  let input: Record<string, unknown>;
  try { input = await request.json(); } catch { return Response.json({ error: "invalid_json" }, { status: 400 }); }

  const token = typeof input.token === "string" ? input.token.trim() : "";
  const platform = input.platform === "ios" ? "ios" : "android";
  if (token.length < 40 || token.length > 4096) return Response.json({ error: "invalid_token" }, { status: 400 });

  let supabase: ReturnType<typeof createAdminClient>;
  try { supabase = createAdminClient(); } catch { return Response.json({ error: "service_unavailable" }, { status: 503 }); }

  const { data: registered, error } = await supabase.rpc("register_push_token", {
    p_token: token, p_user_id: uid, p_platform: platform,
  });
  if (error) {
    console.error("Device registration failed", error.code);
    return Response.json({ error: "registration_failed" }, { status: 500 });
  }
  // The database RPC is idempotent: an existing FCM token is reassigned
  // to the authenticated Firebase UID and returns true. Any non-true result
  // is an unexpected registration failure, not a token ownership conflict.
  if (registered !== true) {
    console.error("Device registration returned an unexpected result");
    return Response.json({ error: "registration_failed" }, { status: 500 });
  }
  return Response.json({ registered: true });
});
