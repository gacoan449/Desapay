begin;

do $$
declare
  policy_count integer;
begin
  if to_regclass('public.sahabat_user_memories') is null then
    raise exception 'sahabat_user_memories table missing';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.sahabat_user_memories'::regclass) then
    raise exception 'RLS must be enabled';
  end if;
  if has_table_privilege('anon', 'public.sahabat_user_memories', 'select')
     or has_table_privilege('anon', 'public.sahabat_user_memories', 'insert')
     or has_table_privilege('anon', 'public.sahabat_user_memories', 'update')
     or has_table_privilege('anon', 'public.sahabat_user_memories', 'delete') then
    raise exception 'anon must not access user memories';
  end if;
  if not has_table_privilege('authenticated', 'public.sahabat_user_memories', 'select')
     or not has_table_privilege('authenticated', 'public.sahabat_user_memories', 'insert')
     or not has_table_privilege('authenticated', 'public.sahabat_user_memories', 'update')
     or not has_table_privilege('authenticated', 'public.sahabat_user_memories', 'delete') then
    raise exception 'authenticated owner-scoped privileges are missing';
  end if;
  select count(*) into policy_count
    from pg_policies
   where schemaname = 'public'
     and tablename = 'sahabat_user_memories'
     and policyname = 'sahabat_user_memories_firebase_owner_all'
     and 'authenticated' = any(roles)
     and cmd = 'ALL'
     and qual like '%auth.jwt()%sub%'
     and qual like '%auth.jwt()%iss%'
     and qual like '%auth.jwt()%aud%'
     and with_check like '%auth.jwt()%sub%'
     and with_check like '%auth.jwt()%iss%'
     and with_check like '%auth.jwt()%aud%';
  if policy_count <> 1 then
    raise exception 'Firebase owner RLS policy missing or incomplete';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'sahabat_user_memories'
       and 'anon' = any(roles)
  ) then
    raise exception 'anon must not have a memory RLS policy';
  end if;
  if not has_table_privilege('service_role', 'public.sahabat_user_memories', 'select') then
    raise exception 'service_role must retain Edge Function access';
  end if;
end;
$$;

insert into public.sahabat_user_memories (user_id, memory_key, content)
values ('firebase-user-a', 'language', 'Bahasa Indonesia'),
       ('firebase-user-b', 'language', 'English');

set role authenticated;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"firebase-user-a","role":"authenticated"}', false);

do $$
declare
  owner_count integer;
begin
  select count(*) into owner_count from public.sahabat_user_memories;
  if owner_count <> 1 then
    raise exception 'authenticated Firebase user can see another owner memory or cannot see own memory';
  end if;

  update public.sahabat_user_memories
     set content = 'Bahasa Indonesia diperbarui'
   where user_id = 'firebase-user-a' and memory_key = 'language';
  if not exists (
    select 1 from public.sahabat_user_memories
     where user_id = 'firebase-user-a' and content = 'Bahasa Indonesia diperbarui'
  ) then
    raise exception 'owner update failed';
  end if;

  update public.sahabat_user_memories
     set content = 'tampered'
   where user_id = 'firebase-user-b';
  if exists (
    select 1 from public.sahabat_user_memories
     where user_id = 'firebase-user-a' and content = 'tampered'
  ) then
    raise exception 'owner updated another user memory';
  end if;

  begin
    insert into public.sahabat_user_memories (user_id, memory_key, content)
    values ('firebase-user-b', 'injected', 'not allowed');
    raise exception 'cross-owner insert unexpectedly succeeded';
  exception when insufficient_privilege then
    null;
  end;

  delete from public.sahabat_user_memories
   where user_id = 'firebase-user-a' and memory_key = 'language';
  if exists (
    select 1 from public.sahabat_user_memories
     where user_id = 'firebase-user-a'
  ) then
    raise exception 'owner memory delete failed';
  end if;
end;
$$;

reset role;

do $memory_test$
begin
  if not exists (
    select 1 from public.sahabat_user_memories
     where user_id = 'firebase-user-b' and memory_key = 'language'
       and content = 'English'
  ) then
    raise exception 'user A affected user B memory';
  end if;
end;
$memory_test$;

rollback;
