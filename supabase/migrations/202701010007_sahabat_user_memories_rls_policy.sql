-- Restrict direct authenticated access to rows owned by the Firebase UID.
-- Firebase issuer and audience are checked as defense in depth; anon receives no grants.
begin;

grant select, insert, update, delete on table public.sahabat_user_memories to authenticated;

drop policy if exists sahabat_user_memories_firebase_owner_all
  on public.sahabat_user_memories;

create policy sahabat_user_memories_firebase_owner_all
  on public.sahabat_user_memories
  for all
  to authenticated
  using (
    user_id = (select auth.jwt() ->> 'sub')
    and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  )
  with check (
    user_id = (select auth.jwt() ->> 'sub')
    and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  );

commit;
