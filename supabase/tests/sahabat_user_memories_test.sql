begin;

do $$
begin
  if to_regclass('public.sahabat_user_memories') is null then
    raise exception 'sahabat_user_memories table missing';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.sahabat_user_memories'::regclass) then
    raise exception 'RLS must be enabled';
  end if;
  if has_table_privilege('anon', 'public.sahabat_user_memories', 'select') then
    raise exception 'anon must not read user memories';
  end if;
  if has_table_privilege('authenticated', 'public.sahabat_user_memories', 'select') then
    raise exception 'authenticated must not read user memories directly';
  end if;
  if not has_table_privilege('service_role', 'public.sahabat_user_memories', 'select') then
    raise exception 'service_role must access memories through the authenticated Edge Function';
  end if;
end;
$$;

insert into public.sahabat_user_memories (user_id, memory_key, content)
values ('firebase-user-a', 'language', 'Bahasa Indonesia'),
       ('firebase-user-b', 'language', 'English');

do $$
declare
  owner_count integer;
begin
  select count(*) into owner_count
    from public.sahabat_user_memories where user_id = 'firebase-user-a';
  if owner_count <> 1 then raise exception 'owner-scoped memory fixture failed'; end if;
  delete from public.sahabat_user_memories
    where user_id = 'firebase-user-a' and memory_key = 'language';
  if exists (select 1 from public.sahabat_user_memories where user_id = 'firebase-user-a') then
    raise exception 'owner memory delete failed';
  end if;
  if not exists (select 1 from public.sahabat_user_memories where user_id = 'firebase-user-b') then
    raise exception 'user A affected user B memory';
  end if;
end;
$$;

rollback;
