\set ON_ERROR_STOP on
create schema if not exists auth;
do $$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
end $$;
create or replace function auth.jwt() returns jsonb
language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
grant usage on schema auth to authenticated, anon;
grant execute on function auth.jwt() to authenticated, anon;

\ir ../../supabase/migrations/202612180001_f7_page_layout_drafts_and_live.sql
\ir ../../supabase/migrations/202612190002_f7_layout_publish_rollback.sql

set role authenticated;

-- Admin A creates the draft.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"admin-a","adminRole":"super_admin","firebase":{"sign_in_second_factor":"totp"}}', false);
insert into public.page_layout_drafts(page_key,config,version,updated_by)
values ('home',
'{"version":1,"live":{"blocks":[{"id":"saldo","type":"saldo_card","enabled":true,"order":10,"config":{},"audience":"all"}]}}',
1,'admin-a')
on conflict(page_key) do update set config=excluded.config,version=1,updated_by='admin-a';

-- A second TOTP Super Admin can update the same row; USING must not bind updated_by.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"admin-b","adminRole":"super_admin","firebase":{"sign_in_second_factor":"totp"}}', false);
update public.page_layout_drafts set updated_by='admin-b', version=2
where page_key='home';
do $$ begin
  if not exists(select 1 from public.page_layout_drafts where page_key='home' and updated_by='admin-b' and version=2) then
    raise exception 'second Super Admin could not update shared draft';
  end if;
end $$;

-- Marketing is denied.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"marketing-1","adminRole":"marketing"}', false);
do $$ declare v_state text; begin
  begin perform public.publish_page_layout('home',2,'marketing denied');
    raise exception 'marketing publish unexpectedly succeeded';
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state <> '42501' then
      raise exception 'marketing publish must fail with SQLSTATE 42501, got %', v_state;
    end if;
  end;
end $$;
do $$ declare v_state text; begin
  begin perform public.rollback_page_layout('home',1);
    raise exception 'marketing rollback unexpectedly succeeded';
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state <> '42501' then
      raise exception 'marketing rollback must fail with SQLSTATE 42501, got %', v_state;
    end if;
  end;
end $$;

-- Ordinary user is denied.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"user-1","adminRole":"user"}', false);
do $$ declare v_state text; begin
  begin perform public.publish_page_layout('home',2,'user denied');
    raise exception 'ordinary user publish unexpectedly succeeded';
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state <> '42501' then
      raise exception 'ordinary user publish must fail with SQLSTATE 42501, got %', v_state;
    end if;
  end;
end $$;
do $$ declare v_state text; begin
  begin perform public.rollback_page_layout('home',1);
    raise exception 'ordinary user rollback unexpectedly succeeded';
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state <> '42501' then
      raise exception 'ordinary user rollback must fail with SQLSTATE 42501, got %', v_state;
    end if;
  end;
end $$;

-- Super Admin without TOTP is denied.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"admin-no-totp","adminRole":"super_admin","firebase":{"sign_in_second_factor":"phone"}}', false);
do $$ begin
  begin perform public.publish_page_layout('home',2,'no TOTP denied');
    raise exception 'Super Admin without TOTP unexpectedly published';
  exception when insufficient_privilege then null; end;
end $$;

-- TOTP admin publishes. A stale expected version is rejected.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"admin-b","adminRole":"super_admin","firebase":{"sign_in_second_factor":"totp"}}', false);
do $$ begin
  begin perform public.publish_page_layout('home',1,'stale');
    raise exception 'stale expected_version unexpectedly accepted';
  exception when serialization_failure then null; end;
end $$;
select public.publish_page_layout('home',2,'CI publication test');

-- Even a correctly authenticated TOTP admin cannot write an invalid live snapshot directly.
do $$ declare v_state text; begin
  begin
    update public.page_layout_live
      set config='{"version":1,"live":{"blocks":[{"id":"bad","type":"unknown_block","enabled":true,"order":1,"config":{}}]}}'
      where page_key='home';
    raise exception 'direct invalid live update unexpectedly succeeded';
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state <> '23514' then
      raise exception 'direct invalid live update must fail with CHECK violation 23514, got %', v_state;
    end if;
  end;
end $$;

-- A TOTP Super Admin with the authenticated Postgres role can read history.
do $$ declare v_count integer; begin
  select count(*) into v_count from public.page_layout_history where page_key='home';
  if v_count < 1 then raise exception 'TOTP Super Admin could not read page_layout_history'; end if;
end $$;

-- An ordinary authenticated Firebase user is allowed to connect, but RLS hides admin history.
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"user-1","adminRole":"user"}', false);
do $$ declare v_count integer; begin
  select count(*) into v_count from public.page_layout_history where page_key='home';
  if v_count <> 0 then raise exception 'ordinary user unexpectedly read page_layout_history'; end if;
end $$;

-- The anon Postgres role has no table grant; do not repair this by granting anon access.
reset role;
set role anon;
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"anon","sub":"anonymous"}', false);
do $$ begin
  begin perform count(*) from public.page_layout_history;
    raise exception 'anon unexpectedly read page_layout_history';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","role":"authenticated","sub":"admin-b","adminRole":"super_admin","firebase":{"sign_in_second_factor":"totp"}}', false);

-- Published history snapshots cannot be modified or deleted.
do $$ begin
  begin update public.page_layout_history set note='tampered' where page_key='home' and version=1;
    raise exception 'history update unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
  begin delete from public.page_layout_history where page_key='home' and version=1;
    raise exception 'history delete unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
end $$;

-- A malformed config is rejected before writing live/history.
update public.page_layout_drafts set config =
'{"version":3,"live":{"blocks":[{"id":"bad","type":"unknown_block","enabled":true,"order":1,"config":{}}]}}',
version=3, updated_by='admin-b'
where page_key='home';
do $$ begin
  begin perform public.publish_page_layout('home',3,'invalid schema');
    raise exception 'invalid block type unexpectedly published';
  exception when invalid_parameter_value then null; end;
end $$;

-- Rollback restores an earlier snapshot as a new monotonically increasing version.
select public.rollback_page_layout('home',1);
do $$ begin
  if not exists(select 1 from public.page_layout_live where page_key='home' and version=2) then
    raise exception 'rollback did not create a new live version';
  end if;
  if (select count(*) from public.page_layout_history where page_key='home') <> 2 then
    raise exception 'history must be append-only with three snapshots';
  end if;
end $$;

reset role;
-- Even the table owner/service role cannot mutate a published snapshot: trigger guard.
do $$ begin
  begin update public.page_layout_history set note='owner tamper' where page_key='home' and version=1;
    raise exception 'owner history update unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
  begin delete from public.page_layout_history where page_key='home' and version=1;
    raise exception 'owner history delete unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
end $$;
select 'F7 layout SQL tests passed' as result;
