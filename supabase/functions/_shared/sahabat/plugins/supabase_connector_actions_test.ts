import {assertEquals} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {buildSupabaseConnectorRequest,supabaseConnectorAction} from "./supabase_connector_actions.ts";
Deno.test("all Supabase tools map to exact connector actions; unknown tools fail closed",()=>{
  const pairs=[["supabase_list_tables","list_tables"],["supabase_inspect_schema","inspect_schema"],["supabase_read_sql","execute_sql"],["supabase_prepare_write","prepare_write"],["supabase_execute_write","execute_write"],["supabase_write_grant","write_grant"]] as const;
  for(const [tool,action] of pairs) assertEquals(supabaseConnectorAction(tool),action);
  assertEquals(supabaseConnectorAction("supabase_unknown"),null);
  assertEquals(buildSupabaseConnectorRequest("supabase_unknown",{}),null);
});
Deno.test("parallel and serial write requests preserve action and server approval credentials",()=>{
  for(const [tool,action] of [["supabase_prepare_write","prepare_write"],["supabase_execute_write","execute_write"],["supabase_write_grant","write_grant"]] as const){
    const r=buildSupabaseConnectorRequest(tool,{enabled:true},{id:"approval-1",token:"x".repeat(32)});
    assertEquals(r?.action,action);assertEquals(r?.agent_approval_id,"approval-1");assertEquals(r?.agent_approval_token,"x".repeat(32));
  }
});
