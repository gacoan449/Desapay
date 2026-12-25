import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
async function verifyFirebaseIdToken(token:string):Promise<{sub:string}|null>{
 const project="desapay-9918f";const parts=token.split(".");if(parts.length!==3||token.length>16384)return null;
 const decode=(s:string)=>{try{return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-s.length%4)%4)),x=>x.charCodeAt(0))))}catch{return null}};
 const h=decode(parts[0]),claims=decode(parts[1]);if(!h||!claims||h.alg!=="RS256"||!h.kid)return null;
 const now=Math.floor(Date.now()/1000);
 if(claims.iss!=="https://securetoken.google.com/"+project||claims.aud!==project||typeof claims.sub!=="string"||claims.sub.length<1||claims.sub.length>128||typeof claims.exp!=="number"||!Number.isFinite(claims.exp)||claims.exp<=now||typeof claims.iat!=="number"||!Number.isFinite(claims.iat)||claims.iat>now+60||claims.exp<=claims.iat||typeof claims.auth_time!=="number"||!Number.isFinite(claims.auth_time)||claims.auth_time>now+60||claims.auth_time>claims.iat+60||("nbf" in claims&&(typeof claims.nbf!=="number"||!Number.isFinite(claims.nbf)||claims.nbf>now+60)))return null;
 const response=await fetch("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com");
 if(!response.ok)return null;const jwks=await response.json();const jwk=(jwks.keys||[]).find((k:any)=>k.kid===h.kid&&k.kty==="RSA"&&(k.alg===undefined||k.alg==="RS256")&&(k.use===undefined||k.use==="sig"));if(!jwk)return null;
 const key=await crypto.subtle.importKey("jwk",jwk,{name:"RSASSA-PKCS1-v1_5",hash:"SHA-256"},false,["verify"]);
 const sig=Uint8Array.from(atob(parts[2].replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-parts[2].length%4)%4)),x=>x.charCodeAt(0));
 const valid=await crypto.subtle.verify("RSASSA-PKCS1-v1_5",key,sig,new TextEncoder().encode(parts[0]+"."+parts[1]));
 return valid?{sub:claims.sub}:null;
}
const STORE_URL=Deno.env.get("CONNECTOR_STORE_URL")||"";
const STORE_KEY=Deno.env.get("CONNECTOR_STORE_SERVICE_ROLE_KEY")||"";
const ENC_KEY=Deno.env.get("CONNECTOR_TOKEN_ENCRYPTION_KEY")||"";
const store=STORE_URL&&STORE_KEY?createClient(STORE_URL,STORE_KEY,{auth:{persistSession:false,autoRefreshToken:false}}):null;
const MCP="https://mcp.supabase.com/mcp";
const reply=(d:unknown,s=200)=>Response.json(d,{status:s,headers:{"cache-control":"no-store"}});
function bytes(v:string){if(/^[0-9a-f]{64}$/i.test(v))return new Uint8Array(v.match(/.{2}/g)!.map(x=>parseInt(x,16)));return Uint8Array.from(atob(v),c=>c.charCodeAt(0));}
async function cryptoKey(){const b=bytes(ENC_KEY);if(b.length!==32)throw Error("CONNECTOR_TOKEN_ENCRYPTION_KEY_must_be_32_bytes");return crypto.subtle.importKey("raw",b,{name:"AES-GCM"},false,["encrypt","decrypt"]);}
async function seal(v:string){const iv=crypto.getRandomValues(new Uint8Array(12));const out=await crypto.subtle.encrypt({name:"AES-GCM",iv},await cryptoKey(),new TextEncoder().encode(v));return {token_ciphertext:btoa(String.fromCharCode(...new Uint8Array(out))),token_iv:btoa(String.fromCharCode(...iv))};}
async function unseal(c:string,i:string){const out=Uint8Array.from(atob(c),x=>x.charCodeAt(0));const iv=Uint8Array.from(atob(i),x=>x.charCodeAt(0));return new TextDecoder().decode(await crypto.subtle.decrypt({name:"AES-GCM",iv},await cryptoKey(),out));}
function parse(text:string){const t=text.trim();if(t.startsWith("data:")||t.includes("\ndata:")){for(const line of t.split(/\r?\n/).filter(x=>x.startsWith("data:")).reverse()){try{return JSON.parse(line.slice(5).trim())}catch{}}}try{return JSON.parse(t)}catch{return {}}}
async function rpc(token:string,ref:string,method:string,params:Record<string,unknown>={},sid?:string){const h:Record<string,string>={authorization:"Bearer "+token,"content-type":"application/json","accept":"application/json, text/event-stream"};if(sid)h["mcp-session-id"]=sid;const r=await fetch(MCP+"?project_ref="+encodeURIComponent(ref)+"&read_only=true&features=database,docs,debugging,development",{method:"POST",headers:h,body:JSON.stringify(method.startsWith("notifications/")?{jsonrpc:"2.0",method,params}:{jsonrpc:"2.0",id:crypto.randomUUID(),method,params})});const b=parse(await r.text());if(!r.ok)throw Error("MCP HTTP "+r.status+": "+(b?.error?.message||"check PAT permissions and project ref"));return {body:b,sid:r.headers.get("mcp-session-id")||sid};}
async function verify(token:string,ref:string){const a=await rpc(token,ref,"initialize",{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"Sahabat DesaPay",version:"1.0"}});await rpc(token,ref,"notifications/initialized",{},a.sid);const b=await rpc(token,ref,"tools/list",{},a.sid);const names=(b.body?.result?.tools||[]).map((x:any)=>x.name);if(!names.includes("list_tables")||!names.includes("execute_sql"))throw Error("MCP tools database tidak tersedia");return names.filter((x:string)=>["list_tables","execute_sql","list_migrations","get_issues","get_advisors","query_logs"].includes(x));}
async function connection(uid:string){if(!store)throw Error("connector_vault_not_configured");const {data,error}=await store.from("user_supabase_connections").select("project_ref,token_ciphertext,token_iv").eq("firebase_uid",uid).maybeSingle();if(error)throw error;if(!data)return null;return {ref:data.project_ref,token:await unseal(data.token_ciphertext,data.token_iv)};}
async function tool(token:string,ref:string,name:string,args:Record<string,unknown>){const a=await rpc(token,ref,"initialize",{protocolVersion:"2025-06-18",capabilities:{},clientInfo:{name:"Sahabat DesaPay",version:"1.0"}});
await rpc(token,ref,"notifications/initialized",{},a.sid);const b=await rpc(token,ref,"tools/call",{name,arguments:args},a.sid);if(b.body?.error||b.body?.result?.isError)throw Error(b.body?.error?.message||b.body?.result?.content?.[0]?.text||"MCP tool failed");return b.body?.result??b.body;}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return reply({ok:true});if(req.method!=="POST")return reply({error:"method_not_allowed"},405);
 try{
  const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";const claims=await verifyFirebaseIdToken(bearer);if(!claims?.sub)return reply({error:"authentication_required"},401);
  if(!store||!ENC_KEY)return reply({error:"connector_vault_not_configured",missing:[...(!STORE_URL?["CONNECTOR_STORE_URL"]:[]),...(!STORE_KEY?["CONNECTOR_STORE_SERVICE_ROLE_KEY"]:[]),...(!ENC_KEY?["CONNECTOR_TOKEN_ENCRYPTION_KEY"]:[])]},503);
  const uid=String(claims.sub),body=await req.json() as Record<string,unknown>,action=String(body.action||"");
  if(action==="status"){const c=await connection(uid);if(!c)return reply({connected:false});const tools=await verify(c.token,c.ref);return reply({connected:true,project_ref:c.ref,tools,read_only:true});}
  if(action==="connect"){
   const token=typeof body.access_token==="string"?body.access_token.trim():"",ref=typeof body.project_ref==="string"?body.project_ref.trim():"";
   if(token.length<20||token.length>5000)return reply({error:"invalid_access_token"},400);
   if(!/^[a-z0-9]{20}$/i.test(ref))return reply({error:"invalid_project_ref"},400);
   const tools=await verify(token,ref),sealed=await seal(token);
   const {error}=await store.from("user_supabase_connections").upsert({firebase_uid:uid,project_ref:ref,...sealed,updated_at:new Date().toISOString()});if(error)throw error;
   return reply({connected:true,project_ref:ref,tools,read_only:true});
  }
  if(action==="disconnect"){const {error}=await store.from("user_supabase_connections").delete().eq("firebase_uid",uid);if(error)throw error;return reply({connected:false});}
  const c=await connection(uid);if(!c)return reply({error:"supabase_not_connected"},409);
  if(action==="list_tables")return reply({ok:true,result:await tool(c.token,c.ref,"list_tables",{schemas:["public"],verbose:true})});
  if(action==="execute_sql"){
   const q=typeof body.query==="string"?body.query.trim():"";
   if(!/^select\b/i.test(q)||/;\s*\S/.test(q)||/\b(insert|update|delete|drop|alter|create|truncate|grant|revoke|copy|call|do)\b/i.test(q))return reply({error:"read_only_select_only"},403);
   if(q.length>12000)return reply({error:"query_too_long"},400);
   return reply({ok:true,result:await tool(c.token,c.ref,"execute_sql",{query:"select * from ("+q+") as _sdp_user_query limit 200"})});
  }
  return reply({error:"unsupported_action"},400);
 }catch(e){return reply({error:"supabase_connector_error",message:e instanceof Error?e.message:"connector_failed"},400);}
});
