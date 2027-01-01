export type SupabaseConnectorApproval = { id: string; token: string } | null;
const ACTION_BY_TOOL: Readonly<Record<string,string>> = {
  supabase_list_tables:"list_tables", supabase_inspect_schema:"inspect_schema",
  supabase_read_sql:"execute_sql", supabase_prepare_write:"prepare_write",
  supabase_execute_write:"execute_write", supabase_write_grant:"write_grant",
};
export function supabaseConnectorAction(toolName:string):string|null { return ACTION_BY_TOOL[toolName] ?? null; }
export function buildSupabaseConnectorRequest(toolName:string,args:Record<string,unknown>,approval:SupabaseConnectorApproval=null):Record<string,unknown>|null {
  const action=supabaseConnectorAction(toolName); if(!action) return null;
  const safeArgs = { ...args };
  // Project selection is always loaded from loadConnection(uid), never forwarded from model args.
  delete safeArgs.project_ref;
  return {...safeArgs,action,args:safeArgs,...(approval?{agent_approval_id:approval.id,agent_approval_token:approval.token}:{})};
}
