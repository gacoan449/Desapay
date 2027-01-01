import {assertEquals} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {consumeSupabaseAgentApproval,hasExplicitUserWriteConfirmation} from "./supabase_approval.ts";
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
Deno.test("approval read/consume failure is structured approval_storage_unavailable",async()=>{
 assertEquals(await consumeSupabaseAgentApproval({rpc:async()=>({data:null,error:{code:"PGRST"}})},input),{ok:false,code:"approval_storage_unavailable"});
});
Deno.test("approval binds exact user, project, tool and args",async()=>{
 const admin={rpc:async(_n:string,a:Record<string,unknown>)=>{assertEquals(a.p_user_id,"u1");assertEquals(a.p_action_type,"supabase_write");return {data:{tool_name:input.toolName,args:input.args,project_ref:"p1"},error:null};}};
 assertEquals(await consumeSupabaseAgentApproval(admin,input),{ok:true});
 assertEquals(await consumeSupabaseAgentApproval(admin,{...input,projectRef:"p2"}),{ok:false,code:"approval_payload_mismatch"});
});
