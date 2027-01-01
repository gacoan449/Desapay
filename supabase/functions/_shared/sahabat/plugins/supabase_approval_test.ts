import {assertEquals} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {consumeSupabaseAgentApproval,hasExplicitUserWriteConfirmation,verifyUserConfirmedSupabaseGrant,supabaseApprovalPayloadMatches} from "./supabase_approval.ts";
const input={uid:"u1",projectRef:"p1",toolName:"supabase_execute_write",args:{approval_id:"pending-1",confirm_once:true},approvalId:"a1",approvalToken:"x".repeat(32)};
Deno.test("direct Supabase writes without valid server approval fail closed",async()=>{
 assertEquals(await consumeSupabaseAgentApproval(null,{...input,approvalId:"",approvalToken:""}),{ok:false,code:"approval_storage_unavailable"});
 assertEquals(await consumeSupabaseAgentApproval({rpc:async()=>({data:null,error:null})},{...input,approvalId:"",approvalToken:""}),{ok:false,code:"approval_required"});
 assertEquals(await consumeSupabaseAgentApproval({rpc:async()=>({data:null,error:null})},input),{ok:false,code:"approval_required"});
});
Deno.test("only a direct one-time user confirmation can use the pending-write verification path",()=>{
 assertEquals(hasExplicitUserWriteConfirmation({confirm_once:true}),true);
 assertEquals(hasExplicitUserWriteConfirmation({confirm_once:true,agent_approval_id:"agent-1"}),false);
 assertEquals(hasExplicitUserWriteConfirmation({confirm_once:false}),false);
});
Deno.test("persistent grant accepts only a fresh server-stored normal-risk pending write",async()=>{
 const pending={query_text:"update public.profiles set active=true where id=7;",query_hash:"",risk_level:"normal",expires_at:"2027-01-01T10:00:00.000Z"};
 const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode("update public.profiles set active=true where id=7"));
 pending.query_hash=Array.from(new Uint8Array(digest),x=>x.toString(16).padStart(2,"0")).join("");
 assertEquals(await verifyUserConfirmedSupabaseGrant("u1","p1",async()=>pending,Date.parse("2027-01-01T09:00:00Z")),{ok:true});
 assertEquals(await verifyUserConfirmedSupabaseGrant("u1","p1",async()=>null),{ok:false,code:"approval_required"});
 assertEquals(await verifyUserConfirmedSupabaseGrant("u1","p1",async()=>({...pending,risk_level:"dangerous"}),Date.parse("2027-01-01T09:00:00Z")),{ok:false,code:"approval_payload_mismatch"});
 assertEquals(await verifyUserConfirmedSupabaseGrant("u1","p1",async()=>{throw new Error("db down");}),{ok:false,code:"approval_storage_unavailable"});
});
Deno.test("approval read/consume failure is structured approval_storage_unavailable",async()=>{
 assertEquals(await consumeSupabaseAgentApproval({rpc:async()=>({data:null,error:{code:"PGRST"}})},input),{ok:false,code:"approval_storage_unavailable"});
});
Deno.test("approval binds exact user, project, tool and args",async()=>{
 const admin={rpc:async(_n:string,a:Record<string,unknown>)=>{assertEquals(a.p_user_id,"u1");assertEquals(a.p_action_type,"supabase_write");return {data:{tool_name:input.toolName,args:input.args,project_ref:"p1"},error:null};}};
 assertEquals(await consumeSupabaseAgentApproval(admin,input),{ok:true});
 assertEquals(await consumeSupabaseAgentApproval(admin,{...input,projectRef:"p2"}),{ok:false,code:"approval_payload_mismatch"});
});

Deno.test("connector action payload must exactly match approval args",()=>{
 const approved={enabled:true,query:"update public.profiles set active=true",approval_id:"pending-1"};
 assertEquals(supabaseApprovalPayloadMatches("write_grant",approved,{enabled:true}),true);
 assertEquals(supabaseApprovalPayloadMatches("write_grant",approved,{enabled:false}),false);
 assertEquals(supabaseApprovalPayloadMatches("prepare_write",approved,{query:"update public.profiles set active=true"}),true);
 assertEquals(supabaseApprovalPayloadMatches("prepare_write",approved,{query:"delete from public.profiles"}),false);
 assertEquals(supabaseApprovalPayloadMatches("execute_write",approved,{approval_id:"pending-1"}),true);
 assertEquals(supabaseApprovalPayloadMatches("execute_write",approved,{approval_id:"pending-2"}),false);
});
