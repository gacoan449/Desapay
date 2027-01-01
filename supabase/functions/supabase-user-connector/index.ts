import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { safeErrorMessage } from "../_shared/sahabat/errors.ts";
import { getPluginTool } from "../_shared/sahabat/plugins/registry.ts";
import { validatePluginArguments } from "../_shared/sahabat/plugins/validation.ts";
import { classifySupabaseWrite, isAllowedSupabaseReadSql } from "../_shared/sahabat/plugins/supabase_sql_policy.ts";
import { consumeSupabaseAgentApproval, hasExplicitUserWriteConfirmation, supabaseApprovalPayloadMatches, verifyUserConfirmedSupabaseGrant } from "../_shared/sahabat/plugins/supabase_approval.ts";

async function verifyFirebaseIdToken(token: string): Promise<{sub:string}|null> {
  const project = "desapay-9918f";
  const parts = token.split(".");
  if (parts.length !== 3 || token.length > 16384) return null;
  const decode = (s:string) => {
    try { return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-s.length%4)%4)), x=>x.charCodeAt(0)))); }
    catch { return null; }
  };
  const h = decode(parts[0]), claims = decode(parts[1]);
  if (!h || !claims || h.alg !== "RS256" || !h.kid) return null;
  const now = Math.floor(Date.now()/1000);
  if (claims.iss !== "https://securetoken.google.com/"+project || claims.aud !== project ||
      typeof claims.sub !== "string" || !claims.sub || typeof claims.exp !== "number" ||
      claims.exp <= now || typeof claims.iat !== "number" || claims.iat > now+60 ||
      claims.exp <= claims.iat || typeof claims.auth_time !== "number" ||
      claims.auth_time > now+60 || claims.auth_time > claims.iat+60) return null;
  const response = await fetch("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com");
  if (!response.ok) return null;
  const jwks = await response.json();
  const jwk = (jwks.keys||[]).find((k:any)=>k.kid===h.kid && k.kty==="RSA" && (k.alg===undefined||k.alg==="RS256") && (k.use===undefined||k.use==="sig"));
  if (!jwk) return null;
  const key = await crypto.subtle.importKey("jwk",jwk,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
  const sig = Uint8Array.from(atob(parts[2].replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-parts[2].length%4)%4)),x=>x.charCodeAt(0));
  return await crypto.subtle.verify("RSASSA-PKCS1-v1_5",key,sig,new TextEncoder().encode(parts[0]+"."+parts[1])) ? {sub:claims.sub} : null;
}

const STORE_URL = Deno.env.get("CONNECTOR_STORE_URL") || "";
const STORE_KEY = Deno.env.get("CONNECTOR_STORE_SERVICE_ROLE_KEY") || "";
const ENC_KEY = Deno.env.get("CONNECTOR_TOKEN_ENCRYPTION_KEY") || "";
const OAUTH_CLIENT_ID = Deno.env.get("OAUTH_CLIENT_ID") || "";
const OAUTH_CLIENT_SECRET = Deno.env.get("OAUTH_CLIENT_SECRET") || "";
const OAUTH_REDIRECT_URI = Deno.env.get("OAUTH_REDIRECT_URI") || "";
const store = STORE_URL && STORE_KEY ? createClient(STORE_URL,STORE_KEY,{auth:{persistSession:false,autoRefreshToken:false}}) : null;
const POLICY_URL = Deno.env.get("SUPABASE_URL") || "";
const POLICY_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const policyDb = POLICY_URL && POLICY_KEY
  ? createClient(POLICY_URL,POLICY_KEY,{auth:{persistSession:false,autoRefreshToken:false}})
  : null;
const corsHeaders={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"GET, POST, OPTIONS","cache-control":"no-store"};
const reply = (d:unknown,s=200)=>Response.json(d,{status:s,headers:corsHeaders});
const enc = (s:string)=>new TextEncoder().encode(s);
const b64 = (b:Uint8Array)=>btoa(String.fromCharCode(...b));
const unb64 = (s:string)=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
function keyBytes(v:string) {
  if (/^[0-9a-f]{64}$/i.test(v)) return new Uint8Array(v.match(/.{2}/g)!.map(x=>parseInt(x,16)));
  try { return unb64(v); } catch { return new Uint8Array(); }
}
async function cryptoKey() {
  const raw=keyBytes(ENC_KEY);
  if(raw.length!==32) throw new Error("CONNECTOR_TOKEN_ENCRYPTION_KEY_must_be_32_bytes");
  return crypto.subtle.importKey("raw",raw,{name:"AES-GCM"},false,["encrypt","decrypt"]);
}
async function seal(value:string) {
  const iv=crypto.getRandomValues(new Uint8Array(12));
  const cipher=await crypto.subtle.encrypt({name:"AES-GCM",iv},await cryptoKey(),enc(value));
  return {token_ciphertext:b64(new Uint8Array(cipher)),token_iv:b64(iv)};
}
async function unseal(ciphertext:string,ivText:string) {
  const plain=await crypto.subtle.decrypt({name:"AES-GCM",iv:unb64(ivText)},await cryptoKey(),unb64(ciphertext));
  return new TextDecoder().decode(plain);
}
async function sha256(value:string) {
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",enc(value)))).map(x=>x.toString(16).padStart(2,"0")).join("");
}
function randomToken(bytes:number) { return b64(crypto.getRandomValues(new Uint8Array(bytes))).replace(/\+/g,"-").replace(/\//g,"_").replace(/=/g,""); }
function configured() { return !!(store && ENC_KEY && OAUTH_CLIENT_ID && OAUTH_CLIENT_SECRET && OAUTH_REDIRECT_URI); }
function missing() {
  return [!STORE_URL?"CONNECTOR_STORE_URL":null,!STORE_KEY?"CONNECTOR_STORE_SERVICE_ROLE_KEY":null,
    !ENC_KEY?"CONNECTOR_TOKEN_ENCRYPTION_KEY":null,!OAUTH_CLIENT_ID?"OAUTH_CLIENT_ID":null,
    !OAUTH_CLIENT_SECRET?"OAUTH_CLIENT_SECRET":null,!OAUTH_REDIRECT_URI?"OAUTH_REDIRECT_URI":null].filter(Boolean);
}
async function oauthStart(uid:string) {
  if(!configured()) return reply({error:"connector_not_configured",missing},503);
  const state=randomToken(32), verifier=randomToken(48);
  const challenge=b64(new Uint8Array(await crypto.subtle.digest("SHA-256",enc(verifier)))).replace(/\+/g,"-").replace(/\//g,"_").replace(/=/g,"");
  const verifierBox=await seal(verifier);
  const {error}=await store!.from("user_supabase_oauth_states").insert({
    state_hash:await sha256(state),firebase_uid:uid,verifier_ciphertext:verifierBox.token_ciphertext,
    verifier_iv:verifierBox.token_iv,expires_at:new Date(Date.now()+10*60*1000).toISOString()
  });
  if(error) throw error;
  const url=new URL("https://api.supabase.com/v1/oauth/authorize");
  url.searchParams.set("response_type","code");
  url.searchParams.set("client_id",OAUTH_CLIENT_ID);
  url.searchParams.set("redirect_uri",OAUTH_REDIRECT_URI);
  url.searchParams.set("state",state);
  url.searchParams.set("code_challenge",challenge);
  url.searchParams.set("code_challenge_method","S256");
  return reply({url:url.toString()});
}
async function exchangeCode(code:string,verifier:string) {
  const basic=btoa(OAUTH_CLIENT_ID+":"+OAUTH_CLIENT_SECRET);
  const response=await fetch("https://api.supabase.com/v1/oauth/token",{
    method:"POST",headers:{authorization:"Basic "+basic,"content-type":"application/x-www-form-urlencoded",accept:"application/json"},
    body:new URLSearchParams({grant_type:"authorization_code",code,redirect_uri:OAUTH_REDIRECT_URI,code_verifier:verifier})
  });
  const raw=await response.text();
  let data:Record<string,unknown>={};
  try { data=raw?JSON.parse(raw):{}; } catch { data={error_description:raw.slice(0,240)}; }
  if(!response.ok) {
    const reason=String(data.error||data.code||data.error_description||data.message||"unknown").replace(/[^a-zA-Z0-9_. -]/g," ").slice(0,120);
    console.error("[supabase-oauth] token exchange rejected",{status:response.status,reason});
    throw new Error("oauth_token_exchange_failed_"+response.status+":"+reason);
  }
  return data;
}
async function refreshTokens(tokens:Record<string,unknown>) {
  const expiry=Number(tokens.expires_at||0);
  if(typeof tokens.access_token==="string" && expiry>Date.now()+90_000) return tokens;
  if(typeof tokens.refresh_token!=="string" || !tokens.refresh_token) throw new Error("supabase_reauthorization_required");
  const response=await fetch("https://api.supabase.com/v1/oauth/token",{
    method:"POST",headers:{authorization:"Basic "+btoa(OAUTH_CLIENT_ID+":"+OAUTH_CLIENT_SECRET),"content-type":"application/x-www-form-urlencoded",accept:"application/json"},
    body:new URLSearchParams({grant_type:"refresh_token",refresh_token:tokens.refresh_token})
  });
  const data=await response.json();
  if(!response.ok) throw new Error("oauth_refresh_failed_"+response.status);
  return {...tokens,...data,expires_at:Date.now()+Number(data.expires_in||3600)*1000};
}
async function loadConnection(uid:string) {
  if(!store) throw new Error("connector_vault_not_configured");
  const {data,error}=await store.from("user_supabase_connections").select("project_ref,token_ciphertext,token_iv").eq("firebase_uid",uid).maybeSingle();
  if(error) throw error;
  if(!data) return null;
  let tokens=JSON.parse(await unseal(data.token_ciphertext,data.token_iv)) as Record<string,unknown>;
  const fresh=await refreshTokens(tokens);
  if(JSON.stringify(fresh)!==JSON.stringify(tokens)) {
    const box=await seal(JSON.stringify(fresh));
    const {error:updateError}=await store.from("user_supabase_connections").update({...box,updated_at:new Date().toISOString()}).eq("firebase_uid",uid);
    if(updateError) throw updateError;
  }
  return {project_ref:data.project_ref as string|null,tokens:fresh,access_token:String(fresh.access_token)};
}
async function saveConnection(uid:string,tokens:Record<string,unknown>) {
  const normalized={...tokens,expires_at:Date.now()+Number(tokens.expires_in||3600)*1000};
  const box=await seal(JSON.stringify(normalized));
  const {error}=await store!.from("user_supabase_connections").upsert({
    firebase_uid:uid,project_ref:null,...box,updated_at:new Date().toISOString()
  });
  if(error) throw error;
}
async function management(accessToken:string,path:string,init:RequestInit={}) {
  const response=await fetch("https://api.supabase.com"+path,{
    ...init,headers:{authorization:"Bearer "+accessToken,accept:"application/json",...(init.body?{"content-type":"application/json"}:{}),...(init.headers||{})}
  });
  const raw=await response.text();
  let data:any={};try{data=raw?JSON.parse(raw):{}}catch{data={message:raw.slice(0,300)}}
  if(!response.ok) throw new Error("supabase_api_"+response.status+": "+String(data.message||data.error||"request_failed").slice(0,240));
  return data;
}
async function getProjects(accessToken:string) {
  const data=await management(accessToken,"/v1/projects");
  return (Array.isArray(data)?data:[]).map((p:any)=>({
    ref:String(p.ref||p.id||""),name:String(p.name||p.ref||p.id||"Supabase project"),region:String(p.region||"")
  })).filter((p:any)=>/^[a-z0-9]{20}$/i.test(p.ref));
}
async function queryDb(accessToken:string,ref:string,query:string) {
  return management(accessToken,"/v1/projects/"+encodeURIComponent(ref)+"/database/query/read-only",{
    method:"POST",body:JSON.stringify({query})
  });
}

async function queryDbWrite(accessToken:string,ref:string,query:string) {
  return management(accessToken,"/v1/projects/"+encodeURIComponent(ref)+"/database/query",{
    method:"POST",body:JSON.stringify({query})
  });
}

function htmlEscape(value:string) {
  return value.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;").replace(/'/g,"&#39;");
}
function redirectResult(status:string,reason?:string) {
  const url=new URL("desapay://oauth-callback");
  url.searchParams.set("provider","supabase");url.searchParams.set("status",status);
  if(reason) url.searchParams.set("reason",reason.slice(0,100));
  const destination=url.toString();
  const success=status==="success";
  const title=success?"Supabase berhasil dihubungkan":"Otorisasi Supabase belum selesai";
  const message=success
    ?"Persetujuan sudah tersimpan. Kembali ke DesaPay untuk memilih proyek Supabase."
    :"Koneksi belum selesai. Buka kembali DesaPay untuk mencoba lagi."+(reason?" Detail: "+reason:"");
  const html=`<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>${htmlEscape(title)}</title>
<style>
body{font-family:system-ui,-apple-system,Segoe UI,sans-serif;background:#101412;color:#f4f7f5;margin:0;min-height:100vh;display:grid;place-items:center;padding:24px;box-sizing:border-box}
main{max-width:480px;width:100%;background:#1b211e;border:1px solid #303a34;border-radius:20px;padding:28px;box-sizing:border-box}
h1{font-size:22px;margin:0 0 12px}p{line-height:1.6;color:#c6d0c9}
a{display:block;text-align:center;background:#3ecf8e;color:#082016;text-decoration:none;font-weight:700;border-radius:12px;padding:15px 18px;margin-top:24px}
small{display:block;color:#9eaaa2;margin-top:18px;line-height:1.5}
</style>
</head>
<body>
<main>
<h1>${htmlEscape(title)}</h1>
<p>${htmlEscape(message)}</p>
<a id="open-app" href="${htmlEscape(destination)}">Buka DesaPay</a>
<small>Browser mungkin meminta izin membuka aplikasi. Jika tidak berpindah otomatis, tekan tombol Buka DesaPay.</small>
</main>
<script>
(function(){
  var target=${JSON.stringify(destination)};
  window.addEventListener("load",function(){
    setTimeout(function(){ window.location.href=target; },250);
  });
  document.getElementById("open-app").addEventListener("click",function(){
    window.location.href=target;
  });
})();
</script>
</body>
</html>`;
  return new Response(html,{status:200,headers:{
    "Content-Type":"text/html; charset=UTF-8",
    "Cache-Control":"no-store, max-age=0",
    "Content-Disposition":"inline",
    "Referrer-Policy":"no-referrer",
    "Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
  }});
}
async function oauthCallback(url:URL) {
  const code=url.searchParams.get("code")||"",state=url.searchParams.get("state")||"",oauthError=url.searchParams.get("error")||"";
  if(!state) return redirectResult("error","missing_state");
  if(oauthError) {
    await store?.from("user_supabase_oauth_states").delete().eq("state_hash",await sha256(state));
    return redirectResult("error",oauthError);
  }
  if(!code||!store||!configured()) return redirectResult("error","callback_not_configured");
  const hash=await sha256(state);
  const {data,error}=await store.from("user_supabase_oauth_states").select("*").eq("state_hash",hash).maybeSingle();
  if(error||!data||new Date(data.expires_at).getTime()<Date.now()) {
    await store.from("user_supabase_oauth_states").delete().eq("state_hash",hash);
    return redirectResult("error","invalid_or_expired_state");
  }
  await store.from("user_supabase_oauth_states").delete().eq("state_hash",hash);
  try {
    const verifier=await unseal(data.verifier_ciphertext,data.verifier_iv);
    const tokens=await exchangeCode(code,verifier);
    await saveConnection(String(data.firebase_uid),tokens);
    console.info("[supabase-oauth] callback completed and encrypted connection saved");
    return redirectResult("success");
  } catch(e) {
    console.error("[supabase-oauth] callback completion failed",e instanceof Error?e.name:"unknown_error");
    return redirectResult("error",safeErrorMessage(e,"token_exchange_failed"));
  }
}

Deno.serve(async(req:Request)=>{
  const url=new URL(req.url);
  if(req.method==="OPTIONS") return new Response("ok",{headers:corsHeaders});
  if(req.method==="GET") return await oauthCallback(url);
  if(req.method!=="POST") return reply({error:"method_not_allowed"},405);
  try {
    const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";
    const claims=await verifyFirebaseIdToken(bearer);
    if(!claims?.sub) return reply({error:"authentication_required"},401);
    if(!store||!ENC_KEY) return reply({error:"connector_vault_not_configured",missing:missing()},503);
    const uid=claims.sub,body=await req.json() as Record<string,unknown>,action=String(body.action||"");
    if(action==="oauth_start") return await oauthStart(uid);
    if(action==="connection_exists") {
      const {data,error}=await store.from("user_supabase_connections").select("firebase_uid").eq("firebase_uid",uid).maybeSingle();
      if(error) throw error;
      return reply({connected:Boolean(data)});
    }
    if(action==="status") {
      const c=await loadConnection(uid);
      if(!c) return reply({connected:false});
      const projects=await getProjects(c.access_token);
      const scopeVerified=typeof c.tokens.scope==="string";
      const grantedScopes=scopeVerified?String(c.tokens.scope).split(/\s+/).filter(Boolean):[];
      const databaseWrite=scopeVerified&&grantedScopes.includes("database:write");
      let writeAlways=false;
      if(c.project_ref) {
        const {data:grant,error:grantError}=await store.from("user_supabase_write_grants").select("enabled").eq("firebase_uid",uid).eq("project_ref",c.project_ref).maybeSingle();
        if(grantError) throw grantError;
        writeAlways=grant?.enabled===true;
      }
      return reply({
        connected:true,project_ref:c.project_ref,projects,
        granted_scopes:grantedScopes,
        scope_verified:scopeVerified,
        database_read:scopeVerified&&grantedScopes.includes("database:read"),
        database_write:databaseWrite,
        write_always:writeAlways,
        read_only:!databaseWrite,
        auth_method:"oauth"
      });
    }
    if(action==="disconnect") {
      const {error}=await store.from("user_supabase_connections").delete().eq("firebase_uid",uid);
      if(error) throw error;
      return reply({connected:false});
    }
    const c=await loadConnection(uid);
    if(!c) return reply({error:"supabase_not_connected"},409);
    if(action==="select_project") {
      const ref=typeof body.project_ref==="string"?body.project_ref:"";
      const projects=await getProjects(c.access_token);
      if(!projects.some((p:any)=>p.ref===ref)) return reply({error:"project_not_authorized"},403);
      const {error}=await store.from("user_supabase_connections").update({project_ref:ref,updated_at:new Date().toISOString()}).eq("firebase_uid",uid);
      if(error) throw error;
      return reply({ok:true,project_ref:ref});
    }
    if(!c.project_ref) return reply({error:"select_a_project_first"},409);
    const scopeVerified=typeof c.tokens.scope==="string";
    const scopes=scopeVerified?String(c.tokens.scope).split(/\s+/).filter(Boolean):[];
    if(action==="list_tables" || action==="inspect_schema" || action==="execute_sql") {
      if(!policyDb) return reply({error:"plugin_policy_unavailable",code:"plugin_policy_unavailable"},503);
      const {data:pluginConfig,error:pluginConfigError}=await policyDb
        .from("plugin_registry").select("enabled,required_scopes")
        .eq("provider","supabase_user").maybeSingle();
      if(pluginConfigError || pluginConfig?.enabled!==true) return reply({
        error:pluginConfigError?"plugin_policy_unavailable":"plugin_disabled",
        code:pluginConfigError?"plugin_policy_unavailable":"plugin_disabled",
        message:"Integrasi Supabase tidak tersedia berdasarkan kebijakan server.",
      },pluginConfigError?503:403);
      const requiredScopes=[...new Set(["database:read",...(Array.isArray(pluginConfig.required_scopes)
        ? pluginConfig.required_scopes.filter((scope): scope is string => typeof scope === "string") : [])])];
      const missingScopes=scopeVerified?requiredScopes.filter((scope)=>!scopes.includes(scope)):[];
      if(missingScopes.length) return reply({
        error:"database_read_scope_missing",code:"database_read_scope_missing",provider:"supabase",
        reauthorization_required:true,missing_scopes:missingScopes,
        message:"Izin baca database belum lengkap. Hubungkan ulang akun Supabase dan setujui scope yang diminta.",
      },403);
      const toolName=action==="list_tables"?"supabase_list_tables":action==="inspect_schema"?"supabase_inspect_schema":"supabase_read_sql";
      const definition=getPluginTool(toolName);
      const args=action==="execute_sql"?{query:body.query}:action==="inspect_schema"?{schema:body.schema,table:body.table}:{};
      const validation=definition?validatePluginArguments(definition.parameters,args):{valid:false,issues:[{path:"$",message:"unknown_tool"}]};
      if(!validation.valid) return reply({
        error:"invalid_tool_arguments",code:"invalid_tool_arguments",
        message:"Argumen alat tidak sesuai skema.",issues:validation.issues,retryable:false,
      },400);
    }
    if(action==="inspect_schema") {
      const schema = typeof body.schema === "string" ? body.schema.trim() : "";
      const table = typeof body.table === "string" ? body.table.trim() : "";
      if ((schema && !/^[A-Za-z_][A-Za-z0-9_]{0,62}$/.test(schema)) ||
          (table && !/^[A-Za-z_][A-Za-z0-9_]{0,62}$/.test(table))) {
        return reply({error:"invalid_schema_filter",code:"invalid_schema_filter"},400);
      }
      const schemaFilter = schema ? " and t.table_schema = '" + schema.replaceAll("'", "''") + "'" : "";
      const tableFilter = table ? " and t.table_name = '" + table.replaceAll("'", "''") + "'" : "";
      try {
        const result = await queryDb(c.access_token,c.project_ref,
          "select t.table_schema, t.table_name, json_agg(json_build_object('column_name',c.column_name,'data_type',c.data_type,'is_nullable',c.is_nullable,'ordinal_position',c.ordinal_position) order by c.ordinal_position) as columns from information_schema.tables t join information_schema.columns c on c.table_schema=t.table_schema and c.table_name=t.table_name where t.table_schema not in ('pg_catalog','information_schema') and t.table_type='BASE TABLE'" + schemaFilter + tableFilter + " group by t.table_schema,t.table_name order by t.table_schema,t.table_name limit 200");
        return reply({ok:true,result,project_ref:c.project_ref});
      } catch(error) {
        if(!scopeVerified && error instanceof Error && error.message.startsWith("supabase_api_403:")) return reply({
          ok:false,code:"supabase_scope_unverified",provider:"supabase",missing_scopes:["database:read"],
          reauthorization_required:true,message:"Akses baca ditolak oleh Supabase. Hubungkan ulang dan berikan izin database:read.",
        },403);
        throw error;
      }
    }
    if(action==="list_tables") {
      try {
        const result=await queryDb(c.access_token,c.project_ref,
          "select t.table_schema, t.table_name, json_agg(json_build_object('column_name',c.column_name,'data_type',c.data_type,'is_nullable',c.is_nullable) order by c.ordinal_position) as columns from information_schema.tables t join information_schema.columns c on c.table_schema=t.table_schema and c.table_name=t.table_name where t.table_schema not in ('pg_catalog','information_schema') and t.table_type='BASE TABLE' group by t.table_schema,t.table_name order by t.table_schema,t.table_name limit 200");
        return reply({ok:true,result});
      } catch(error) {
        if(!scopeVerified && error instanceof Error && error.message.startsWith("supabase_api_403:")) return reply({
          ok:false,code:"supabase_scope_unverified",provider:"supabase",missing_scopes:["database:read"],
          reauthorization_required:true,message:"Akses baca ditolak oleh Supabase. Hubungkan ulang dan berikan izin database:read.",
        },403);
        throw error;
      }
    }
    if(action==="execute_sql") {
      const raw=typeof body.query==="string"?body.query:"";
      // Permit one conventional trailing semicolon, but never multiple SQL statements.
      const q=raw.trim().replace(/;\s*$/,"").trim();
      if(!isAllowedSupabaseReadSql(q)) return reply({error:"read_only_select_only"},403);
      try {
        const result=await queryDb(c.access_token,c.project_ref,"select * from ("+q+") as _desapay_user_query limit 200");
        return reply({ok:true,result});
      } catch(error) {
        if(!scopeVerified && error instanceof Error && error.message.startsWith("supabase_api_403:")) return reply({
          ok:false,code:"supabase_scope_unverified",provider:"supabase",missing_scopes:["database:read"],
          reauthorization_required:true,message:"Akses baca ditolak oleh Supabase. Hubungkan ulang dan berikan izin database:read.",
        },403);
        throw error;
      }
    }
    if(action==="write_grant" || action==="prepare_write" || action==="execute_write") {
      if (!scopeVerified || !scopes.includes("database:write")) return reply({
        error:"database_write_scope_missing",code:"database_write_scope_missing",
        provider:"supabase",missing_scopes:["database:write"],reauthorization_required:true,
        message:"Izin tulis database belum diverifikasi. Hubungkan ulang Supabase dan setujui database:write.",
      },403);
      if (!policyDb) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      const {data:writePolicy,error:writePolicyError}=await policyDb.from("plugin_registry")
        .select("enabled,allow_mutations").eq("provider","supabase_user").maybeSingle();
      if (writePolicyError) return reply({error:"plugin_policy_unavailable",code:"plugin_policy_unavailable"},503);
      if (writePolicy?.enabled !== true || writePolicy.allow_mutations !== true) return reply({
        error:writePolicy?.enabled === true ? "mutations_disabled" : "plugin_disabled",
        code:writePolicy?.enabled === true ? "mutations_disabled" : "plugin_disabled",
        message:"Operasi tulis Supabase dinonaktifkan oleh kebijakan server.",
      },403);
      const toolName = action==="write_grant" ? "supabase_write_grant"
        : action==="prepare_write" ? "supabase_prepare_write" : "supabase_execute_write";
      const definition = getPluginTool(toolName);
      const toolArgs = body.args && typeof body.args === "object" && !Array.isArray(body.args)
        ? body.args as Record<string, unknown>
        : action === "execute_write" ? { approval_id: body.approval_id }
        : action === "write_grant" ? { enabled: body.enabled }
        : { query: body.query };
      const validation = definition ? validatePluginArguments(definition.parameters, toolArgs)
        : {valid:false,issues:[{path:"$",message:"unknown_tool"}]};
      if (!validation.valid) return reply({
        error:"invalid_tool_arguments",code:"invalid_tool_arguments",
        message:"Argumen alat tidak sesuai skema.",issues:validation.issues,retryable:false,
      },400);
    }
    if(action==="write_grant") {
      if(!scopes.includes("database:write")) return reply({error:"database_write_scope_missing",reauthorization_required:true},403);
      const enabled=body.enabled===true;
      if (enabled) {
        const hasAgentApproval = !!body.agent_approval_id || !!body.agent_approval_token;
        if (hasAgentApproval) {
          const approvedArgs = body.args && typeof body.args === "object" && !Array.isArray(body.args) ? body.args as Record<string, unknown> : {};
          const approval = await consumeSupabaseAgentApproval(policyDb, { uid, projectRef:c.project_ref, toolName:"supabase_write_grant", args:approvedArgs,
            approvalId:typeof body.agent_approval_id==="string"?body.agent_approval_id:"", approvalToken:typeof body.agent_approval_token==="string"?body.agent_approval_token:"" });
          if (!approval.ok) return reply({error:approval.code,code:approval.code,retryable:false},approval.code==="approval_storage_unavailable"?503:403);
          if (!supabaseApprovalPayloadMatches("write_grant", approvedArgs, body)) return reply({
            error:"approval_payload_mismatch",code:"approval_payload_mismatch",retryable:false,
          },403);
        } else {
          // Legacy UI "always" confirmation is accepted only with a fresh, server-created normal-risk pending write for this exact user/project.
          const userGrantApproval = await verifyUserConfirmedSupabaseGrant(uid,c.project_ref,async()=>{
            const {data,error}=await store.from("user_supabase_pending_writes").select("query_text,query_hash,risk_level,expires_at")
              .eq("firebase_uid",uid).eq("project_ref",c.project_ref).is("used_at",null)
              .gt("expires_at",new Date().toISOString()).order("expires_at",{ascending:false}).limit(1).maybeSingle();
            if(error) throw error;
            return data;
          });
          if (!userGrantApproval.ok) return reply({error:userGrantApproval.code,code:userGrantApproval.code,retryable:false},
            userGrantApproval.code==="approval_storage_unavailable"?503:403);
        }
      }
      const {error}=await store.from("user_supabase_write_grants").upsert({
        firebase_uid:uid,project_ref:c.project_ref,enabled,granted_at:enabled?new Date().toISOString():null,updated_at:new Date().toISOString()
      },{onConflict:"firebase_uid,project_ref"});
      if(error) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      return reply({ok:true,write_always:enabled,project_ref:c.project_ref});
    }
    if(action==="prepare_write") {
      if(!scopes.includes("database:write")) return reply({error:"database_write_scope_missing",reauthorization_required:true},403);
      const approvedArgs = body.args && typeof body.args === "object" && !Array.isArray(body.args) ? body.args as Record<string, unknown> : {};
      const approval = await consumeSupabaseAgentApproval(policyDb, { uid, projectRef:c.project_ref, toolName:"supabase_prepare_write", args:approvedArgs,
        approvalId:typeof body.agent_approval_id==="string"?body.agent_approval_id:"", approvalToken:typeof body.agent_approval_token==="string"?body.agent_approval_token:"" });
      if (!approval.ok) return reply({error:approval.code,code:approval.code,retryable:false},approval.code==="approval_storage_unavailable"?503:403);
      if (!supabaseApprovalPayloadMatches("prepare_write", approvedArgs, body)) return reply({
        error:"approval_payload_mismatch",code:"approval_payload_mismatch",retryable:false,
      },403);
      const q=typeof approvedArgs.query==="string"?approvedArgs.query:"";
      const check=classifySupabaseWrite(q);
      if(!check.ok) return reply({error:check.reason||"sql_not_allowed"},403);
      const hash=await sha256(q.trim().replace(/;\s*$/,""));
      const {data:grant,error:grantError}=await store.from("user_supabase_write_grants").select("enabled").eq("firebase_uid",uid).eq("project_ref",c.project_ref).maybeSingle();
      if(grantError) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      const {data:pending,error}=await store.from("user_supabase_pending_writes").insert({
        firebase_uid:uid,project_ref:c.project_ref,query_text:q.trim(),query_hash:hash,risk_level:check.risk,
        expires_at:new Date(Date.now()+5*60*1000).toISOString()
      }).select("id,expires_at,risk_level").single();
      if(error) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      if(grant?.enabled===true && check.risk==="normal") {
        const {data:claimed,error:claimError}=await store.from("user_supabase_pending_writes").update({used_at:new Date().toISOString()}).eq("id",pending.id).is("used_at",null).select("id").maybeSingle();
        if(claimError || !claimed) throw claimError || new Error("write_approval_claim_failed");
        const result=await queryDbWrite(c.access_token,c.project_ref,q.trim());
        console.info("[supabase-write] executed under project grant",{uid_hash:(await sha256(uid)).slice(0,12),project_ref:c.project_ref,risk_level:check.risk,approval_id:pending.id});
        return reply({ok:true,executed:true,write_always:true,result,project_ref:c.project_ref,risk_level:check.risk});
      }
      return reply({ok:true,approval_required:true,write_always:grant?.enabled===true,
        approval_id:pending.id,expires_at:pending.expires_at,
        risk_level:check.risk,query:q.trim(),project_ref:c.project_ref,
        message:check.risk==="dangerous"?"Operasi berisiko tinggi selalu memerlukan konfirmasi khusus.":"Tinjau SQL dan setujui sebelum dijalankan."});
    }
    if(action==="execute_write") {
      if(!scopes.includes("database:write")) return reply({error:"database_write_scope_missing",reauthorization_required:true},403);
      const approvedArgs = body.args && typeof body.args === "object" && !Array.isArray(body.args) ? body.args as Record<string, unknown> : {};
      const hasAgentApproval = !!body.agent_approval_id || !!body.agent_approval_token;
      if (hasAgentApproval) {
        const approval = await consumeSupabaseAgentApproval(policyDb, { uid, projectRef:c.project_ref, toolName:"supabase_execute_write", args:approvedArgs,
          approvalId:typeof body.agent_approval_id==="string"?body.agent_approval_id:"", approvalToken:typeof body.agent_approval_token==="string"?body.agent_approval_token:"" });
        if (!approval.ok) return reply({error:approval.code,code:approval.code,retryable:false},approval.code==="approval_storage_unavailable"?503:403);
        if (!supabaseApprovalPayloadMatches("execute_write", approvedArgs, body)) return reply({
          error:"approval_payload_mismatch",code:"approval_payload_mismatch",retryable:false,
        },403);
      } else if (!hasExplicitUserWriteConfirmation(body)) {
        return reply({error:"approval_required",code:"approval_required",retryable:false},403);
      }
      const approvalId=typeof body.approval_id==="string"?body.approval_id:"";
      const {data:pending,error}=await store.from("user_supabase_pending_writes").select("*").eq("id",approvalId).eq("firebase_uid",uid).eq("project_ref",c.project_ref).is("used_at",null).maybeSingle();
      if(error) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      if(!pending || new Date(pending.expires_at).getTime()<Date.now()) return reply({error:"approval_expired_or_invalid"},409);
      const hash=await sha256(String(pending.query_text).trim().replace(/;\s*$/,""));
      if(hash!==pending.query_hash) return reply({error:"approval_query_mismatch"},409);
      if(pending.risk_level==="dangerous" && body.confirm_dangerous!==true) return reply({error:"dangerous_operation_confirmation_required",risk_level:"dangerous"},403);
      const {data:grant,error:grantError}=await store.from("user_supabase_write_grants").select("enabled").eq("firebase_uid",uid).eq("project_ref",c.project_ref).maybeSingle();
      if(grantError) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      if(pending.risk_level==="normal" && grant?.enabled!==true && body.confirm_once!==true) return reply({error:"explicit_approval_required"},403);
      const {data:claimed,error:claimError}=await store.from("user_supabase_pending_writes").update({used_at:new Date().toISOString()}).eq("id",approvalId).eq("firebase_uid",uid).is("used_at",null).select("id").maybeSingle();
      if(claimError) return reply({error:"approval_storage_unavailable",code:"approval_storage_unavailable",retryable:false},503);
      if(!claimed) return reply({error:"approval_already_used"},409);
      const result=await queryDbWrite(c.access_token,c.project_ref,String(pending.query_text));
      console.info("[supabase-write] executed",{uid_hash:(await sha256(uid)).slice(0,12),project_ref:c.project_ref,risk_level:pending.risk_level,approval_id:approvalId});
      return reply({ok:true,result,project_ref:c.project_ref,risk_level:pending.risk_level});
    }
    return reply({error:"unsupported_action"},400);
  } catch(e) {
    const message=safeErrorMessage(e,"connector_failed");
    return reply({error:"supabase_connector_error",message},400);
  }
});
