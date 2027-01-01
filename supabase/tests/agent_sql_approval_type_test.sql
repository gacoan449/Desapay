DO $$
DECLARE constraint_def text;
BEGIN
  SELECT pg_get_constraintdef(c.oid)
    INTO constraint_def
  FROM pg_constraint c
  JOIN pg_class t ON t.oid = c.conrelid
  JOIN pg_namespace n ON n.oid = t.relnamespace
  WHERE n.nspname = 'public'
    AND t.relname = 'agent_approvals'
    AND c.conname = 'agent_approvals_action_type_check';

  IF constraint_def IS NULL OR position('supabase_read_sql' IN constraint_def) = 0 THEN
    RAISE EXCEPTION 'unsafe SQL approval action type is not enabled';
  END IF;
END $$;
