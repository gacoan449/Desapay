-- Allow the registered Supabase SQL tool to persist a server-side approval.
-- The runtime classifier only creates this action for unsafe/ambiguous SQL; SELECT-only
-- requests remain read-only and do not create approval rows.
BEGIN;
ALTER TABLE public.agent_approvals
  DROP CONSTRAINT IF EXISTS agent_approvals_action_type_check;
ALTER TABLE public.agent_approvals
  ADD CONSTRAINT agent_approvals_action_type_check
  CHECK (action_type IN (
    'create_or_update_file',
    'create_pr',
    'trigger_workflow',
    'create_branch',
    'submit_pr_bundle',
    'supabase_read_sql'
  ));
COMMIT;
