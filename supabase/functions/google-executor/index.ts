import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyFirebaseIdToken } from "../_shared/firebase_jwt.ts";
import { escapeDriveQueryTerm, fetchWithTimeout } from "../_shared/plugins/http.ts";
import { safeErrorMessage } from "../_shared/sahabat/errors.ts";

type Obj = Record<string,unknown>;
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:cors});
const b64=(bytes:Uint8Array)=>btoa(String.fromCharCode(...bytes));
const fromB64=(value:string)=>Uint8Array.from(atob(value),c=>c.charCodeAt(0));
async function keyFrom(secret:string,usage:KeyUsage[]):Promise<CryptoKey>{
  const raw=fromB64(secret);if(raw.length!==32)throw new Error("GOOGLE_TOKEN_ENCRYPTION_KEY_must_be_base64_32_bytes");
  return await crypto.subtle.importKey("raw",raw,"AES-GCM",false,usage);
}
async function decryptBundle(value:string,secret:string):Promise<Obj>{
  const p=value.split(".");if(p.length!==3||p[0]!=="v1")throw new Error("google_token_format_invalid");
  const key=await keyFrom(secret,["decrypt"]);
  const plain=await crypto.subtle.decrypt({name:"AES-GCM",iv:fromB64(p[1])},key,fromB64(p[2]));
  return JSON.parse(new TextDecoder().decode(plain)) as Obj;
}
async function encryptBundle(value:Obj,secret:string):Promise<string>{
  const key=await keyFrom(secret,["encrypt"]);const iv=crypto.getRandomValues(new Uint8Array(12));
  const cipher=new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv},key,new TextEncoder().encode(JSON.stringify(value))));
  return "v1."+b64(iv)+"."+b64(cipher);
}
async function googleRequest(token:string,url:string):Promise<Obj>{
  const res=await fetchWithTimeout(url,{headers:{authorization:"Bearer "+token}});
  const data=await res.json() as Obj;
  if(!res.ok){const e=data.error;const detail=typeof e==="object"&&e!==null?(e as Obj).message:e;throw new Error("google_api_"+res.status+":"+(detail??"request_failed"));}
  return data;
}
function hasGmailReadScope(scopes: unknown): boolean {
  if (!Array.isArray(scopes)) return false;
  return scopes.some((s) =>
    s === "https://www.googleapis.com/auth/gmail.readonly" ||
    s === "https://www.googleapis.com/auth/gmail.modify" ||
    s === "https://mail.google.com/"
  );
}

function friendlyGoogleError(error: unknown, service: string): { code: string; message: string; status: number; reauth_required?: boolean } {
  const raw = error instanceof Error ? error.message : String(error ?? "");
  if (raw.startsWith("google_api_403:") || /insufficient authentication scopes|ACCESS_TOKEN_SCOPE_INSUFFICIENT/i.test(raw)) {
    const isGmail = service === "gmail";
    return {
      code: "google_insufficient_scope",
      status: 403,
      reauth_required: true,
      message: isGmail
        ? "Izin baca Gmail (gmail.readonly) belum aktif atau belum dicentang. Silakan hubungkan ulang akun Gmail di menu Integrasi lalu izinkan akses baca email."
        : "Izin akses layanan Google belum mencukupi. Silakan hubungkan ulang akun Google Anda di menu Integrasi.",
    };
  }
  return {
    code: "google_operation_failed",
    status: 400,
    message: safeErrorMessage(error, "request_failed"),
  };
}

Deno.serve(async req=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return reply({error:"method_not_allowed"},405);
  let requestedService="";
  try{
    const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"";
    const claims=await verifyFirebaseIdToken(bearer);
    if(!claims?.sub)return reply({error:"unauthorized"},401);
    const body=await req.json() as Obj;
    const service=typeof body.service==="string"?body.service:"";
    requestedService=service;
    if(!["drive","calendar","gmail"].includes(service))return reply({error:"unsupported_google_service"},400);
    const provider="google_"+service;
    const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false}});
    const {data:row,error}=await admin.from("user_integrations").select("access_token,github_username,scopes,is_active").eq("user_id",claims.sub).eq("provider",provider).maybeSingle();
    if(error)throw error;
    if(row?.is_active!==true||typeof row.access_token!=="string"){
      if(body.action==="status")return reply({connected:false,service,email:null,scopes:[]});
      return reply({error:"google_not_connected",service},403);
    }
    const encryptionKey=Deno.env.get("GOOGLE_TOKEN_ENCRYPTION_KEY")??"";
    if(!encryptionKey)return reply({error:"google_encryption_not_configured"},503);
    const bundle=await decryptBundle(row.access_token,encryptionKey);
    let accessToken=typeof bundle.access_token==="string"?bundle.access_token:"";
    const refreshToken=typeof bundle.refresh_token==="string"?bundle.refresh_token:"";
    if(!accessToken||!refreshToken)throw new Error("google_token_bundle_incomplete");

    if(typeof bundle.expires_at!=="number"||bundle.expires_at<Date.now()+60000){
      const form=new URLSearchParams({client_id:Deno.env.get("GOOGLE_CLIENT_ID")??"",client_secret:Deno.env.get("GOOGLE_CLIENT_SECRET")??"",refresh_token:refreshToken,grant_type:"refresh_token"});
      const refresh=await fetchWithTimeout("https://oauth2.googleapis.com/token",{method:"POST",headers:{"content-type":"application/x-www-form-urlencoded"},body:form.toString()});
      const refreshed=await refresh.json() as Obj;
      if(!refresh.ok||typeof refreshed.access_token!=="string"){
        if(refreshed.error==="invalid_grant"){
          await admin.from("user_integrations").update({is_active:false,updated_at:new Date().toISOString()}).eq("user_id",claims.sub).eq("provider",provider);
          if(body.action==="status")return reply({connected:false,service,email:null,reason:"google_reauthorization_required"});
          return reply({ok:false,connected:false,code:"reauth_required",reason:"google_reauthorization_required",retryable:false},401);
        }
        throw new Error("google_token_refresh_failed");
      }
      accessToken=refreshed.access_token;bundle.access_token=accessToken;
      bundle.expires_at=Date.now()+(typeof refreshed.expires_in==="number"?refreshed.expires_in:3600)*1000;
      const encrypted=await encryptBundle(bundle,encryptionKey);
      const {error:updateError}=await admin.from("user_integrations").update({access_token:encrypted,updated_at:new Date().toISOString()}).eq("user_id",claims.sub).eq("provider",provider);
      if(updateError)throw new Error("google_token_refresh_save_failed");
    }

    if(body.action==="status"){
      const profile=await googleRequest(accessToken,"https://openidconnect.googleapis.com/v1/userinfo");
      const scopes=Array.isArray(row.scopes)?row.scopes:[];
      const missing_scope=service==="gmail"&&!hasGmailReadScope(scopes)?"https://www.googleapis.com/auth/gmail.readonly":null;
      return reply({connected:true,service,email:profile.email??row.github_username??null,scopes,...(missing_scope?{missing_scope,reauth_required:true}:{})});
    }
    if(service==="gmail"&&!hasGmailReadScope(row.scopes)){
      return reply({
        ok:false,
        error:"google_insufficient_scope",
        code:"google_insufficient_scope",
        service,
        reauth_required:true,
        retryable:false,
        message:"Izin baca Gmail (gmail.readonly) belum aktif atau belum dicentang. Silakan hubungkan ulang akun Gmail di menu Integrasi lalu izinkan akses baca email.",
      },403);
    }
    let result:Obj;
    if(service==="drive"&&body.action==="list_files"){
      const url=new URL("https://www.googleapis.com/drive/v3/files");
      url.searchParams.set("pageSize","30");url.searchParams.set("orderBy","modifiedTime desc");
      const rawQuery=typeof body.query==="string"?body.query.trim().slice(0,160):"";
      const driveQuery=rawQuery?(/[=<>]|\bcontains\b|\band\b|\bor\b/i.test(rawQuery)?escapeDriveQueryTerm(rawQuery):`fullText contains '${escapeDriveQueryTerm(rawQuery)}'`):"";
      url.searchParams.set("q",driveQuery?("trashed = false and ("+driveQuery+")"):"trashed = false");
      url.searchParams.set("fields","files(id,name,mimeType,modifiedTime,webViewLink),nextPageToken");
      result=await googleRequest(accessToken,url.toString());
    }else if(service==="calendar"&&body.action==="list_events"){
      const url=new URL("https://www.googleapis.com/calendar/v3/calendars/primary/events");
      url.searchParams.set("maxResults","20");url.searchParams.set("orderBy","startTime");url.searchParams.set("singleEvents","true");url.searchParams.set("timeMin",new Date().toISOString());
      result=await googleRequest(accessToken,url.toString());
    }else if(service==="gmail"&&body.action==="list_messages"){
      const url=new URL("https://gmail.googleapis.com/gmail/v1/users/me/messages");
      url.searchParams.set("maxResults","20");
      if(typeof body.query==="string"&&body.query.trim())url.searchParams.set("q",body.query.trim().slice(0,160));
      result=await googleRequest(accessToken,url.toString());
    }else if(service==="gmail"&&body.action==="get_message"&&typeof body.messageId==="string"){
      const url="https://gmail.googleapis.com/gmail/v1/users/me/messages/"+encodeURIComponent(body.messageId)+"?format=full";
      result=await googleRequest(accessToken,url);
    }else{return reply({error:"unsupported_google_action"},400);}
    return reply({connected:true,service,result});
  }catch(error){
    console.error("google-executor",error);
    const friendly=friendlyGoogleError(error,requestedService);
    return reply({
      error:friendly.code,
      code:friendly.code,
      message:friendly.message,
      ...(friendly.reauth_required?{reauth_required:true,retryable:false}:{}),
    },friendly.status);
  }
});