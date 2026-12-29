import { createClient } from "npm:@supabase/supabase-js@2";

const redirect = (status: string, reason?: string) => {
  const url = new URL("desapay://oauth-callback");
  url.searchParams.set("provider", "github");
  url.searchParams.set("status", status);
  if (reason) url.searchParams.set("reason", reason);
  const deepLink = url.toString();
  const heading = status === "success"
    ? "GitHub berhasil terhubung"
    : "Koneksi GitHub belum selesai";
  const html = '<!doctype html><html lang="id"><meta charset="utf-8">' +
    '<meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<title>Kembali ke DesaPay</title>' +
    '<body style="margin:0;background:#0b1220;color:#fff;font:16px system-ui;display:grid;min-height:100vh;place-items:center">' +
    '<main style="max-width:420px;padding:28px;text-align:center">' +
    '<h2>' + heading + '</h2>' +
    '<p>Tekan tombol berikut untuk kembali ke aplikasi DesaPay.</p>' +
    '<a id="open-app" href="' + deepLink + '" style="display:inline-block;padding:14px 22px;border-radius:999px;background:#1473d2;color:#fff;text-decoration:none;font-weight:700">Buka DesaPay</a>' +
    '<p style="color:#9ca3af;font-size:13px">Jika aplikasi tidak terbuka otomatis, tekan tombol tersebut.</p>' +
    '</main><script>setTimeout(function(){window.location.href=' + JSON.stringify(deepLink) + ';},300);</script></body></html>';
  return new Response(html, {
    status: 200,
    headers: {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "authorization, apikey, content-type",
      "Access-Control-Allow-Methods": "GET, OPTIONS",
      "Vary": "Origin",
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    },
  });
};
const hex = (bytes: Uint8Array) => Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (value: string) => hex(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))));
async function encryptToken(token: string, secret: string): Promise<string> {
  const raw = Uint8Array.from(atob(secret), (c) => c.charCodeAt(0));
  if (raw.length !== 32) throw new Error("GITHUB_TOKEN_ENCRYPTION_KEY_must_be_base64_32_bytes");
  const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt"]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = new Uint8Array(await crypto.subtle.encrypt({name: "AES-GCM", iv}, key, new TextEncoder().encode(token)));
  return "v1." + btoa(String.fromCharCode(...iv)) + "." + btoa(String.fromCharCode(...encrypted));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", {headers: {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, OPTIONS",
  }});
  const params = new URL(req.url).searchParams;
  const code = params.get("code");
  const state = params.get("state");
  if (params.has("error")) return redirect("error", "authorization_denied");
  if (!code || !state || state.length > 256) return redirect("error", "invalid_callback");
  try {
    const required = ["GITHUB_CLIENT_ID", "GITHUB_CLIENT_SECRET", "GITHUB_TOKEN_ENCRYPTION_KEY", "SUPABASE_URL", "SUPABASE_SERVICE_ROLE_KEY"];
    const missing = required.filter((name) => !Deno.env.get(name)?.trim());
    if (missing.length) {
      console.error("github-callback_missing_config", missing.join(","));
      return redirect("error", "server_not_configured");
    }
    const clientId = Deno.env.get("GITHUB_CLIENT_ID")!;
    const clientSecret = Deno.env.get("GITHUB_CLIENT_SECRET")!;
    const encryptionKey = Deno.env.get("GITHUB_TOKEN_ENCRYPTION_KEY")!;
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey, {auth: {persistSession: false}});
    const {data: userId, error: stateError} = await admin.rpc("consume_github_oauth_state", {p_state_hash: await sha256(state)});
    if (stateError || typeof userId !== "string" || !userId) return redirect("error", "invalid_or_expired_state");

    const exchange = await fetch("https://github.com/login/oauth/access_token", {
      method: "POST",
      headers: {"Accept": "application/json", "Content-Type": "application/json"},
      body: JSON.stringify({client_id: clientId, client_secret: clientSecret, code}),
      signal: AbortSignal.timeout(15_000),
    });
    const oauth = await exchange.json();
    if (!exchange.ok || typeof oauth.access_token !== "string") return redirect("error", "token_exchange_failed");

    const profileResponse = await fetch("https://api.github.com/user", {
      headers: {Authorization: `Bearer ${oauth.access_token}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"},
      signal: AbortSignal.timeout(15_000),
    });
    if (!profileResponse.ok) return redirect("error", "github_profile_failed");
    const profile = await profileResponse.json();
    if (typeof profile.login !== "string" || !profile.login) return redirect("error", "invalid_github_profile");
    const scopes = typeof oauth.scope === "string" ? oauth.scope.split(/[ ,]+/).filter(Boolean) : [];
    const encrypted = await encryptToken(oauth.access_token, encryptionKey);
    const {error} = await admin.from("user_integrations").upsert({
      user_id: userId,
      provider: "github",
      access_token: encrypted,
      github_username: profile.login,
      scopes,
      is_active: true,
      updated_at: new Date().toISOString(),
    }, {onConflict: "user_id,provider"});
    if (error) throw error;
    return redirect("success");
  } catch (error) {
    console.error("github-callback", error);
    return redirect("error", "callback_failed");
  }
});
