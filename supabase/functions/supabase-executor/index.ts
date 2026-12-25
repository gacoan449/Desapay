import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { verifyFirebaseIdToken, isAllowedAdminCsClaims } from "../_shared/firebase_jwt.ts";

const URL=Deno.env.get("SUPABASE_URL")||"";
const KEY=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
const PROJECT=Deno.env.get("SUPABASE_PROJECT_REF")||"sukqrxsolvukqunrurfw";
const db=URL&&KEY?createClient(URL,KEY,{auth:{persistSession:false,autoRefreshToken:false}}):null;
const tools=[
 {name:"supabase_list_tables",description:"List public database tables and their columns in DesaPay Supabase.",parameters:{type:"OBJECT",properties:{}}},
 {name:"supabase_read_sql",description:"Run a read-only SELECT query against the DesaPay Supabase database. Maximum 200 rows. Never use for writes or schema changes.",parameters:{type:"OBJECT",properties:{query:{type:"STRING"}},required:["query"]}}
];
function reply(data:unknown,status=200){return Response.json(data,{status,headers:{"content-type":"application/json","cache-control":"no-store"}});}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return reply({ok:true});
 if(req.method!=="POST")return reply({error:"method_not_allowed"},405);
 try{
  const bearer=req.headers.get("authorization")?.replace(/^Bearer\s+/i,"")||"";
  const claims=await verifyFirebaseIdToken(bearer);
  if(!claims?.sub||claims.adminRole!=="super_admin"||!isAllowedAdminCsClaims(claims))return reply({error:"admin_totp_required"},403);
  if(!db)return reply({error:"supabase_backend_not_configured"},503);
  const body=await req.json() as Record<string,unknown>;
  const action=String(body.action||"");
  if(action==="status")return reply({connected:true,project:PROJECT,capabilities:["list_tables","read_sql"],read_only:true});
  if(action==="list_tables"){
   const {data,error}=await db.rpc("admin_agent_list_tables");
   if(error)throw error;
   return reply({ok:true,project:PROJECT,tables:data});
  }
  if(action==="read_sql"){
   const query=typeof body.query==="string"?body.query.trim():"";
   if(query.length>12000)return reply({error:"query_too_long"},400);
   const {data,error}=await db.rpc("admin_agent_read_sql",{p_query:query});
   if(error)throw error;
   return reply({ok:true,project:PROJECT,rows:data,row_limit:200,read_only:true});
  }
  return reply({error:"unsupported_supabase_action"},400);
 }catch(e){
  const message=e instanceof Error?e.message:"supabase_tool_failed";
  return reply({error:"supabase_tool_failed",message},400);
 }
});
