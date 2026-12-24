import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers: cors});
const hex = (bytes: Uint8Array) => Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (value: string) => hex(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", {headers: cors});
  if (req.method !== "POST") return json({error: "method_not_allowed"}, 405);
  try {
    const token = req.headers.get("authorization")?.replace(/^Bearer\\s+/i, "") ?? "";
    const claims = await verifyFirebaseIdToken(token);
    if (!claims?.sub) return json({error: "unauthorized"}, 401);

    const required = ["GITHUB_CLIENT_ID", "SUPABASE_URL", "SUPABASE_SERVICE_ROLE_KEY"];
    const missing = required.filter((name) => !Deno.env.get(name)?.trim());
    if (missing.length) {
      console.error("github-oauth-start_missing_config", missing.join(","));
      return json({
        error: "server_not_configured",
        message: "Konfigurasi OAuth GitHub di Supabase belum lengkap.",
        missing,
      }, 503);
    }

    const clientId = Deno.env.get("GITHUB_CLIENT_ID")!;
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey, {auth: {persistSession: false}});
    const {error: cleanupError} = await admin.rpc("cleanup_github_oauth_states");
    if (cleanupError) throw new Error("github_oauth_state_cleanup_failed");
    const state = hex(crypto.getRandomValues(new Uint8Array(32)));
    const {error} = await admin.from("github_oauth_states").insert({
      state_hash: await sha256(state),
      user_id: claims.sub,
      expires_at: new Date(Date.now() + 10 * 60 * 1000).toISOString(),
    });
    if (error) throw error;
    const authorize = new URL("https://github.com/login/oauth/authorize");
    authorize.searchParams.set("client_id", clientId);
    authorize.searchParams.set("redirect_uri", "https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/github-callback");
    authorize.searchParams.set("scope", "repo workflow read:user");
    authorize.searchParams.set("state", state);
    return json({url: authorize.toString()});
  } catch (error) {
    console.error("github-oauth-start", error);
    return json({error: "oauth_start_failed"}, 500);
  }
});
