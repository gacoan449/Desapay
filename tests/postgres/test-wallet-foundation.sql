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

\ir ../../supabase/migrations/202612200003_wallet_foundation_staging.sql

-- Constraint coverage: negative, over-reserved and negative version must fail.
do $$ begin
  begin insert into public.accounts(user_id,ledger_balance,reserved_balance) values ('bad-negative',-1,0);
    raise exception 'negative ledger_balance accepted';
  exception when check_violation then null; end;
  begin insert into public.accounts(user_id,ledger_balance,reserved_balance) values ('bad-reserved',10,11);
    raise exception 'reserved_balance above ledger_balance accepted';
  exception when check_violation then null; end;
  begin insert into public.accounts(user_id,version) values ('bad-version',-1);
    raise exception 'negative version accepted';
  exception when check_violation then null; end;
end $$;

insert into public.accounts(user_id,ledger_balance,reserved_balance,version)
values ('wallet-user-a',100000,10000,0),('wallet-user-b',200000,0,0);
insert into public.wallet_ledger(user_id,amount,entry_type,idempotency_key)
values ('wallet-user-a',100000,'opening_balance','pr35-test-a'),
       ('wallet-user-b',200000,'opening_balance','pr35-test-b');

-- Unique idempotency key must reject a second entry.
do $$ begin
  begin insert into public.wallet_ledger(user_id,amount,entry_type,idempotency_key)
    values ('wallet-user-a',1,'duplicate','pr35-test-a');
    raise exception 'duplicate idempotency_key accepted';
  exception when unique_violation then null; end;
end $$;

-- Authenticated Firebase user A sees only A's account and ledger.
set role authenticated;
select set_config('request.jwt.claims',
'{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"wallet-user-a"}', false);
do $$ begin
  if (select count(*) from public.accounts) <> 1 then raise exception 'accounts RLS leaked cross-user rows'; end if;
  if (select count(*) from public.wallet_ledger) <> 1 then raise exception 'ledger RLS leaked cross-user rows'; end if;
  if not has_table_privilege(current_user,'public.accounts','UPDATE') = false then
    raise exception 'client unexpectedly has accounts UPDATE privilege';
  end if;
  if has_table_privilege(current_user,'public.wallet_ledger','INSERT') then
    raise exception 'client unexpectedly has ledger INSERT privilege';
  end if;
  if has_table_privilege(current_user,'public.wallet_ledger','UPDATE') then
    raise exception 'client unexpectedly has ledger UPDATE privilege';
  end if;
  if has_table_privilege(current_user,'public.wallet_ledger','DELETE') then
    raise exception 'client unexpectedly has ledger DELETE privilege';
  end if;
  if has_table_privilege(current_user,'public.user_security','SELECT') or
     has_table_privilege(current_user,'public.wallet_import_staging','SELECT') or
     has_table_privilege(current_user,'public.wallet_migration_state','SELECT') then
    raise exception 'server-only table is exposed to authenticated';
  end if;
end $$;
reset role;

-- Server-only tables must have RLS enabled and no permissive policies.
do $$ declare t text; begin
  foreach t in array array['user_security','wallet_import_staging','wallet_migration_state'] loop
    if not (select relrowsecurity from pg_class where oid=format('public.%I',t)::regclass) then
      raise exception 'RLS disabled on %',t;
    end if;
    if exists(select 1 from pg_policies where schemaname='public' and tablename=t) then
      raise exception 'unexpected RLS policy on server-only table %',t;
    end if;
  end loop;
end $$;

-- Trigger protects history even from the table owner / service-side SQL.
do $$ begin
  begin update public.wallet_ledger set metadata='{"tampered":true}' where idempotency_key='pr35-test-a';
    raise exception 'wallet_ledger UPDATE unexpectedly succeeded';
  exception when sqlstate '55000' then null; end;
  begin delete from public.wallet_ledger where idempotency_key='pr35-test-a';
    raise exception 'wallet_ledger DELETE unexpectedly succeeded';
  exception when sqlstate '55000' then null; end;
end $$;

select 'PR35 wallet foundation PostgreSQL tests passed' as result;
