DO $$
DECLARE
  constraint_def text;
  action_name text;
BEGIN
  SELECT pg_get_constraintdef(c.oid)
    INTO constraint_def
  FROM pg_constraint c
  JOIN pg_class t ON t.oid = c.conrelid
  JOIN pg_namespace n ON n.oid = t.relnamespace
  WHERE n.nspname = 'public'
    AND t.relname = 'agent_approvals'
    AND c.conname = 'agent_approvals_action_type_check';

  IF constraint_def IS NULL THEN
    RAISE EXCEPTION 'agent_approvals_action_type_check is missing';
  END IF;

  FOREACH action_name IN ARRAY ARRAY[
    'create_or_update_file',
    'create_pr',
    'trigger_workflow',
    'create_branch',
    'submit_pr_bundle',
    'supabase_read_sql',
    'supabase_write'
  ] LOOP
    IF position(quote_literal(action_name) IN constraint_def) = 0 THEN
      RAISE EXCEPTION 'approval action type % is not enabled: %', action_name, constraint_def;
    END IF;
  END LOOP;
END $$;
