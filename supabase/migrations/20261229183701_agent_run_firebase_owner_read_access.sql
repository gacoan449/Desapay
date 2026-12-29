-- Allow Firebase-authenticated clients to read only their own agent run data.
-- Firebase ID tokens without a role claim are mapped to the Postgres anon role.
grant select on table public.agent_runs, public.agent_steps, public.agent_artifacts to anon;
revoke select on public.agent_approvals from anon;
grant select (
  id, run_id, user_id, action_type, payload, expires_at, status, created_at, decided_at
) on public.agent_approvals to anon;

drop policy if exists agent_runs_firebase_owner_select_anon on public.agent_runs;
create policy agent_runs_firebase_owner_select_anon on public.agent_runs
for select to anon
using (
  user_id = (select auth.jwt() ->> 'sub')
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
);

drop policy if exists agent_approvals_firebase_owner_select_anon on public.agent_approvals;
create policy agent_approvals_firebase_owner_select_anon on public.agent_approvals
for select to anon
using (
  user_id = (select auth.jwt() ->> 'sub')
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
);

drop policy if exists agent_steps_firebase_owner_select_anon on public.agent_steps;
create policy agent_steps_firebase_owner_select_anon on public.agent_steps
for select to anon
using (
  exists (
    select 1 from public.agent_runs r
    where r.id = agent_steps.run_id
      and r.user_id = (select auth.jwt() ->> 'sub')
      and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
      and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  )
);

drop policy if exists agent_artifacts_firebase_owner_select_anon on public.agent_artifacts;
create policy agent_artifacts_firebase_owner_select_anon on public.agent_artifacts
for select to anon
using (
  exists (
    select 1 from public.agent_runs r
    where r.id = agent_artifacts.run_id
      and r.user_id = (select auth.jwt() ->> 'sub')
      and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
      and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  )
);
