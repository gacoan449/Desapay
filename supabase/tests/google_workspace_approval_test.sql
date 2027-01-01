do $$
declare
  constraint_def text;
  required_types text[] := array[
    'create_or_update_file','create_pr','trigger_workflow','create_branch',
    'submit_pr_bundle','supabase_read_sql','supabase_write','google_workspace_mutation'
  ];
  item text;
begin
  select pg_get_constraintdef(oid) into constraint_def
  from pg_constraint
  where conrelid = 'public.agent_approvals'::regclass
    and conname = 'agent_approvals_action_type_check';
  if constraint_def is null then raise exception 'agent_approvals_action_type_check missing'; end if;
  foreach item in array required_types loop
    if position(item in constraint_def) = 0 then
      raise exception 'approval action type missing: %', item;
    end if;
  end loop;
end $$;
