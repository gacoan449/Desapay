import { createClient } from "npm:@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Vary": "Origin",
};

const hex = (bytes: Uint8Array) => Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");
const sha256 = async (value: string) => hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value))));
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const fromB64 = (value: string) => Uint8Array.from(atob(value),c=>c.charCodeAt(0));
async function keyFrom(secret: string,usage: KeyUsage[]): Promise<CryptoKey> {
  const raw=fromB64(secret);
  if(raw.length!==32) throw new Error("GOOGLE_TOKEN_ENCRYPTION_KEY_must_be_base64_32_bytes");
  return await crypto.subtle.importKey("raw",raw,"AES-GCM",false,usage);
}
async function encryptValue(value: unknown,secret: string): Promise<string> {
  const key=await keyFrom(secret,["encrypt"]);
  const iv=crypto.getRandomValues(new Uint8Array(12));
  const cipher=new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv},key,new TextEncoder().encode(JSON.stringify(value))));
  return "v1."+b64(iv)+"."+b64(cipher);
}
async function decryptValue(value: string,secret: string): Promise<Record<string,unknown>|null> {
  try {
    const p=value.split(".");
    if(p.length!==3||p[0]!=="v1") return null;
    const key=await keyFrom(secret,["decrypt"]);
    const plain=await crypto.subtle.decrypt({name:"AES-GCM",iv:fromB64(p[1])},key,fromB64(p[2]));
    return JSON.parse(new TextDecoder().decode(plain)) as Record<string,unknown>;
  } catch { return null; }
}
function appReturn(provider: string,status: string,reason?: string): Response {
  const url=new URL("desapay://oauth-callback");
  url.searchParams.set("provider",provider);
  url.searchParams.set("status",status);
  if(reason) url.searchParams.set("reason",reason);
  const link=url.toString();
  const safe=link.replace(/&/g,"&amp;").replace(/"/g,"&quot;");
  const heading=status==="success"?"Google berhasil terhubung":"Koneksi Google belum selesai";
  const html='<!doctype html><html lang="id"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Kembali ke DesaPay</title>'+
    '<body style="margin:0;background:#0b1220;color:#fff;font:16px system-ui;display:grid;min-height:100vh;place-items:center"><main style="max-width:420px;padding:28px;text-align:center"><h2>'+heading+'</h2><p>Tekan tombol untuk kembali ke DesaPay.</p><a href="'+safe+'" style="display:inline-block;padding:14px 22px;border-radius:999px;background:#1473d2;color:#fff;text-decoration:none;font-weight:700">Buka DesaPay</a><p style="color:#9ca3af;font-size:13px">Jika tidak terbuka otomatis, tekan tombol di atas.</p></main><script>setTimeout(function(){window.location.href='+JSON.stringify(link)+';},300);</script></body></html>';
  return new Response(html,{status:200,headers:{...CORS_HEADERS,"content-type":"text/html; charset=utf-8","cache-control":"no-store","x-content-type-options":"nosniff"}});
}

Deno.serve(async req => {
  if(req.method==="OPTIONS") return new Response("ok",{headers:CORS_HEADERS});
  if(req.method!=="GET") return appReturn("google","error","method_not_allowed");
  const params=new URL(req.url).searchParams;
  const code=params.get("code")??"";
  const state=params.get("state")??"";
  const service=state.split(".")[0]??"";
  const provider=["drive","calendar","gmail"].includes(service)?"google_"+service:"google";
  if(params.has("error")) return appReturn(provider,"error","authorization_denied");
  if(!code||!state||state.length>256||!["drive","calendar","gmail"].includes(service)) return appReturn(provider,"error","invalid_callback");
  try {
    const required=["GOOGLE_CLIENT_ID","GOOGLE_CLIENT_SECRET","GOOGLE_TOKEN_ENCRYPTION_KEY","SUPABASE_URL","SUPABASE_SERVICE_ROLE_KEY"];
    const missing=required.filter(name=>!Deno.env.get(name)?.trim());
    if(missing.length) return appReturn(provider,"error","server_not_configured");
    const clientId=Deno.env.get("GOOGLE_CLIENT_ID")!;
    const clientSecret=Deno.env.get("GOOGLE_CLIENT_SECRET")!;
    const encryptionKey=Deno.env.get("GOOGLE_TOKEN_ENCRYPTION_KEY")!;
    const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false}});
    const {data:userId,error:stateError}=await admin.rpc("consume_github_oauth_state",{p_state_hash:await sha256(state)});
    if(stateError||typeof userId!=="string"||!userId) return appReturn(provider,"error","invalid_or_expired_state");

    const redirectUri="https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/google-callback";
    const form=new URLSearchParams({code,client_id:clientId,client_secret:clientSecret,redirect_uri:redirectUri,grant_type:"authorization_code"});
    const tokenResponse=await fetch("https://oauth2.googleapis.com/token",{method:"POST",headers:{"content-type":"application/x-www-form-urlencoded"},body:form.toString(),signal:AbortSignal.timeout(15_000)});
    const tokenData=await tokenResponse.json() as Record<string,unknown>;
    if(!tokenResponse.ok||typeof tokenData.access_token!=="string") {
      console.error("google_token_exchange_failed",tokenData.error??tokenResponse.status);
      return appReturn(provider,"error","token_exchange_failed");
    }
    const userResponse=await fetch("https://openidconnect.googleapis.com/v1/userinfo",{headers:{authorization:"Bearer "+tokenData.access_token},signal:AbortSignal.timeout(15_000)});
    if(!userResponse.ok) return appReturn(provider,"error","google_profile_failed");
    const profile=await userResponse.json() as Record<string,unknown>;
    const email=typeof profile.email==="string"?profile.email:"";
    if(!email) return appReturn(provider,"error","google_email_missing");

    const providerKey="google_"+service;
    const {data:previous}=await admin.from("user_integrations").select("access_token").eq("user_id",userId).eq("provider",providerKey).maybeSingle();
    const previousBundle=typeof previous?.access_token==="string"?await decryptValue(previous.access_token,encryptionKey):null;
    const refreshToken=typeof tokenData.refresh_token==="string"?tokenData.refresh_token:(typeof previousBundle?.refresh_token==="string"?previousBundle.refresh_token:"");
    if(!refreshToken) return appReturn(provider,"error","refresh_token_missing");
    const expiresIn=typeof tokenData.expires_in==="number"?tokenData.expires_in:3600;
    const encrypted=await encryptValue({
      access_token:tokenData.access_token,
      refresh_token:refreshToken,
      expires_at:Date.now()+expiresIn*1000,
      token_type:tokenData.token_type??"Bearer",
      email,
    },encryptionKey);
    const scopes=typeof tokenData.scope==="string"?tokenData.scope.split(" ").filter(Boolean):[];
    const {error:saveError}=await admin.from("user_integrations").upsert({
      user_id:userId,provider:providerKey,access_token:encrypted,
      github_username:email,scopes,is_active:true,updated_at:new Date().toISOString(),
    },{onConflict:"user_id,provider"});
    if(saveError) throw new Error("google_integration_save_failed");
    return appReturn(provider,"success");
  } catch(error) {
    console.error("google-callback",error);
    return appReturn(provider,"error","callback_failed");
  }
});