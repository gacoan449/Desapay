-- A single dedicated approval type for externally visible Google Workspace mutations.
-- Preserve all seven action types accepted by migrations 002–004.
begin;
alter table public.agent_approvals
  drop constraint if exists agent_approvals_action_type_check;
alter table public.agent_approvals
  add constraint agent_approvals_action_type_check
  check (action_type in (
    'create_or_update_file',
    'create_pr',
    'trigger_workflow',
    'create_branch',
    'submit_pr_bundle',
    'supabase_read_sql',
    'supabase_write',
    'google_workspace_mutation'
  ));
commit;
