import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { googleOAuthScopes } from "../_shared/sahabat/plugins/google_oauth_scopes.ts";

const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:cors});
const hex = (bytes: Uint8Array) => Array.from(bytes, b => b.toString(16).padStart(2,"0")).join("");
const sha256 = async (value: string) => hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value))));
const SERVICES = ["drive","calendar","gmail"] as const;

Deno.serve(async req => {
  if(req.method==="OPTIONS") return new Response("ok",{headers:cors});
  if(req.method!=="POST") return json({error:"method_not_allowed"},405);
  try {
    const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
    const claims=await verifyFirebaseIdToken(bearer);
    if(!claims?.sub) return json({error:"unauthorized"},401);
    const body=await req.json() as Record<string,unknown>;
    const service=typeof body.service==="string"?body.service:"";
    if(!(SERVICES as readonly string[]).includes(service)) return json({error:"unsupported_google_service"},400);
    const required=["GOOGLE_CLIENT_ID","GOOGLE_CLIENT_SECRET","GOOGLE_TOKEN_ENCRYPTION_KEY","SUPABASE_URL","SUPABASE_SERVICE_ROLE_KEY"];
    const missing=required.filter(name=>!Deno.env.get(name)?.trim());
    if(missing.length) return json({error:"server_not_configured",message:"Google OAuth belum dikonfigurasi di Supabase.",missing},503);

    const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false}});
    const {error:cleanupError}=await admin.rpc("cleanup_github_oauth_states");
    if(cleanupError) throw new Error("oauth_state_cleanup_failed");
    const state=service+"."+hex(crypto.getRandomValues(new Uint8Array(32)));
    const {error:insertError}=await admin.from("github_oauth_states").insert({
      state_hash:await sha256(state),
      user_id:claims.sub,
      expires_at:new Date(Date.now()+10*60*1000).toISOString(),
    });
    if(insertError) throw new Error("oauth_state_create_failed");

    const provider="google_"+service;
    const {data:plugin,error:pluginError}=await admin.from("plugin_registry").select("enabled,allow_mutations").eq("provider",provider).maybeSingle();
    if(pluginError)throw new Error("google_plugin_policy_unavailable");
    if(plugin?.enabled!==true)return json({error:"plugin_disabled",service},403);
    const scopes=googleOAuthScopes(service as "drive"|"calendar"|"gmail",plugin.allow_mutations===true);
    const callback="https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/google-callback";
    const url=new URL("https://accounts.google.com/o/oauth2/v2/auth");
    url.searchParams.set("client_id",Deno.env.get("GOOGLE_CLIENT_ID")!);
    url.searchParams.set("redirect_uri",callback);
    url.searchParams.set("response_type","code");
    url.searchParams.set("scope",scopes.join(" "));
    url.searchParams.set("access_type","offline");
    url.searchParams.set("prompt","consent");
    url.searchParams.set("include_granted_scopes","true");
    url.searchParams.set("state",state);
    return json({url:url.toString(),service});
  } catch(error) {
    console.error("google-oauth-start",error);
    return json({error:"oauth_start_failed",message:"Gagal memulai koneksi Google."},500);
  }
});