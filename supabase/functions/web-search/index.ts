import {createClient} from "npm:@supabase/supabase-js@2";
import {verifyFirebaseIdToken} from "../_shared/firebase_jwt.ts";
import {runSourcedWebSearch} from "../_shared/sahabat/plugins/web_search.ts";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const json=(v:unknown,status=200)=>new Response(JSON.stringify(v),{status,headers:cors});
Deno.serve(async req=>{if(req.method==="OPTIONS")return new Response("ok",{headers:cors});if(req.method!=="POST")return json({available:false,code:"method_not_allowed"},405);try{
 const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")??"",claims=await verifyFirebaseIdToken(bearer);if(!claims?.sub)return json({available:false,code:"unauthorized"},401);
 const body=await req.json().catch(()=>({})) as Record<string,unknown>,query=typeof body.query==="string"?body.query.trim().slice(0,500):"";if(query.length<2)return json({available:false,code:"invalid_query",results:[],citations:[],tainted:false},400);
 const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";if(!url||!key)return json({available:false,code:"web_search_not_configured",results:[],citations:[],tainted:false},503);
 const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data:plugin,error}=await admin.from("plugin_registry").select("enabled").eq("provider","web_search").maybeSingle();if(error)return json({available:false,code:"web_search_policy_unavailable",results:[],citations:[],tainted:false},503);
 if(plugin?.enabled!==true)return json({available:false,code:"web_search_disabled",results:[],citations:[],tainted:false},403);
 const result=await runSourcedWebSearch({enabled:true,endpoint:Deno.env.get("WEB_SEARCH_API_ENDPOINT")||"https://s.jina.ai/",secret:Deno.env.get("JINA_API_KEY")||Deno.env.get("WEB_SEARCH_API_KEY")||"",query});
 console.info("web-search diagnostics", { status: result.status, rawCount: result.rawCount, validCount: result.validCount, droppedCount: result.droppedCount });
 return json(result,result.available?200:503);
 }catch(error){console.error("web-search",error);return json({available:false,code:"web_search_provider_error",results:[],citations:[],tainted:false},503);}});
