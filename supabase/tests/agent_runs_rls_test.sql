-- Run against an isolated Supabase test database after applying agent_runs migration.
insert into public.agent_runs (id,user_id,thread_id,status,autonomy_mode)
values
 ('10000000-0000-4000-8000-000000000001','uid-agent-owner','thread-owner','running','ask'),
 ('10000000-0000-4000-8000-000000000002','uid-agent-other','thread-other','running','review')
on conflict (id) do nothing;

insert into public.agent_steps (run_id,step_index,tool_name,status,summary)
values
 ('10000000-0000-4000-8000-000000000001',0,'github_list_files','done','Read repository tree'),
 ('10000000-0000-4000-8000-000000000002',0,'github_read_file','done','Read private file')
on conflict (run_id,step_index) do nothing;

insert into public.agent_artifacts (run_id,type,title,content)
values
 ('10000000-0000-4000-8000-000000000001','plan','Owner plan','Owner-only artifact'),
 ('10000000-0000-4000-8000-000000000002','diff','Other diff','Other-user artifact');

insert into public.agent_approvals
 (id,run_id,user_id,action_type,payload,token_hash,expires_at,status)
values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',
  'uid-agent-owner','create_or_update_file','{"tool_name":"github_create_or_update_file"}','single-use-hash',now()+interval '5 minutes','approved'),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001',
  'uid-agent-owner','create_pr','{}','expired-hash',now()-interval '1 minute','approved'),
 ('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002',
  'uid-agent-other','create_pr','{}','other-user-hash',now()+interval '5 minutes','pending'),
 ('20000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000001',
  'uid-agent-owner','create_pr','{}','cancelled-hash',now()+interval '5 minutes','approved')
on conflict (id) do nothing;

do $$
begin
  if has_table_privilege('authenticated','public.agent_runs','INSERT')
     or has_table_privilege('authenticated','public.agent_runs','UPDATE')
     or has_table_privilege('authenticated','public.agent_approvals','UPDATE')
     or has_table_privilege('authenticated','public.agent_steps','DELETE') then
    raise exception 'authenticated role unexpectedly has sensitive agent mutation privileges';
  end if;
  if not has_table_privilege('service_role','public.agent_runs','UPDATE')
     or not has_table_privilege('service_role','public.agent_approvals','UPDATE')
     or has_table_privilege('authenticated','public.agent_runs','SELECT') is false then
    raise exception 'service role or authenticated read grants are missing';
  end if;
  if has_column_privilege('authenticated','public.agent_approvals','token_hash','SELECT')
     or not has_column_privilege('authenticated','public.agent_approvals','action_type','SELECT') then
    raise exception 'approval token hash must remain server-only';
  end if;
  if has_function_privilege('authenticated','public.consume_agent_approval(uuid,text,text,text)','EXECUTE')
     or has_function_privilege('anon','public.consume_agent_approval(uuid,text,text,text)','EXECUTE') then
    raise exception 'client role can consume one-time approval token';
  end if;
end $$;

set role authenticated;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"uid-agent-owner"}',false);
do $$
begin
  if (select count(*) from public.agent_runs) <> 1 then
    raise exception 'Firebase user can read another user agent run';
  end if;
  if (select count(*) from public.agent_steps) <> 1 then
    raise exception 'Firebase user can read another user agent step';
  end if;
  if (select count(id) from public.agent_approvals) <> 3 then
    raise exception 'Firebase user cannot read own approvals or can read another user approval';
  end if;
  if (select count(*) from public.agent_artifacts) <> 1 then
    raise exception 'Firebase user can read another user artifact or cannot read own artifact';
  end if;
end $$;

select set_config('request.jwt.claims',
  '{"iss":"https://wrong-issuer.example","aud":"desapay-9918f","sub":"uid-agent-owner"}',false);
do $$
begin
  if (select count(*) from public.agent_runs) <> 0 then
    raise exception 'wrong Firebase issuer passed agent run RLS';
  end if;
end $$;
reset role;

-- Firebase tokens without a role claim are mapped to anon. Keep this role read-only
-- and apply the same UID, issuer, and audience isolation as authenticated clients.
do $$
begin
  if has_table_privilege('anon','public.agent_runs','INSERT')
     or has_table_privilege('anon','public.agent_runs','UPDATE')
     or has_table_privilege('anon','public.agent_runs','DELETE')
     or has_table_privilege('anon','public.agent_steps','INSERT')
     or has_table_privilege('anon','public.agent_approvals','UPDATE') then
    raise exception 'anon role unexpectedly has agent mutation privileges';
  end if;
  if has_column_privilege('anon','public.agent_approvals','token_hash','SELECT')
     or not has_column_privilege('anon','public.agent_approvals','action_type','SELECT') then
    raise exception 'approval token hash must remain server-only for anon';
  end if;
end $$;

set role anon;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"uid-agent-owner"}',false);
do $$
begin
  if (select count(*) from public.agent_runs) <> 1 then
    raise exception 'Firebase anon role cannot read only its own run';
  end if;
  if (select count(*) from public.agent_steps) <> 1 then
    raise exception 'Firebase anon role cannot read only its own steps';
  end if;
  if (select count(id) from public.agent_approvals) <> 3 then
    raise exception 'Firebase anon role cannot read only its own approvals';
  end if;
  if (select count(*) from public.agent_artifacts) <> 1 then
    raise exception 'Firebase anon role cannot read only its own artifacts';
  end if;
end $$;

select set_config('request.jwt.claims',
  '{"iss":"https://wrong-issuer.example","aud":"desapay-9918f","sub":"uid-agent-owner"}',false);
do $$
begin
  if (select count(*) from public.agent_runs) <> 0 then
    raise exception 'wrong Firebase issuer passed anon agent run RLS';
  end if;
end $$;
reset role;

set role service_role;
do $agent_test$
declare first_use jsonb; second_use jsonb; expired_use jsonb; wrong_owner jsonb; wrong_action jsonb; cancelled_use jsonb;
begin
  wrong_owner := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000001','uid-agent-other','create_or_update_file','single-use-hash'
  );
  wrong_action := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000001','uid-agent-owner','create_pr','single-use-hash'
  );
  if wrong_owner is not null or wrong_action is not null then
    raise exception 'approval token accepted wrong user or action type';
  end if;
  first_use := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000001','uid-agent-owner','create_or_update_file','single-use-hash'
  );
  second_use := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000001','uid-agent-owner','create_or_update_file','single-use-hash'
  );
  expired_use := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000002','uid-agent-owner','create_pr','expired-hash'
  );
  if first_use is null or first_use->>'tool_name' <> 'github_create_or_update_file' then
    raise exception 'approved action did not return payload on first consume';
  end if;
  if second_use is not null then
    raise exception 'approval token was reusable';
  end if;
  if expired_use is not null then
    raise exception 'expired approval token was accepted';
  end if;
  if (select status from public.agent_approvals where id='20000000-0000-4000-8000-000000000002') <> 'expired' then
    raise exception 'expired approval status was not persisted';
  end if;
  update public.agent_runs set status='cancelled', cancel_requested=true
    where id='10000000-0000-4000-8000-000000000001';
  cancelled_use := public.consume_agent_approval(
    '20000000-0000-4000-8000-000000000004','uid-agent-owner','create_pr','cancelled-hash'
  );
  if cancelled_use is not null then
    raise exception 'approval was consumed after run cancellation';
  end if;
end $agent_test$;
reset role;

delete from public.agent_runs where id in (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000002'
);
