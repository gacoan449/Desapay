-- Firebase ID tokens used by the Supabase client resolve as role anon.
-- Permit only read access through the same signed Firebase TOTP Super Admin predicate.
grant select on public.page_layout_history to anon, authenticated;
drop policy if exists "Firebase TOTP super admins read layout history" on public.page_layout_history;
create policy "Firebase TOTP super admins read layout history"
on public.page_layout_history for select to anon, authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
);
