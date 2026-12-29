-- Sahabat agent run lifecycle, approvals, and Realtime read isolation.
create table if not exists public.agent_runs (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  thread_id text,
  status text not null default 'queued'
    check (status in ('queued','running','needs_approval','completed','failed','cancelled')),
  autonomy_mode text not null default 'ask'
    check (autonomy_mode in ('ask','auto','review')),
  active_repo text,
  active_branch text,
  cancel_requested boolean not null default false,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists agent_runs_user_updated_idx
  on public.agent_runs (user_id, updated_at desc);
create index if not exists agent_runs_active_idx
  on public.agent_runs (user_id, status) where status in ('queued','running','needs_approval');

create table if not exists public.agent_steps (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.agent_runs(id) on delete cascade,
  step_index integer not null check (step_index >= 0),
  tool_name text not null,
  status text not null default 'running'
    check (status in ('running','done','error','skipped')),
  elapsed_ms integer check (elapsed_ms is null or elapsed_ms >= 0),
  summary text,
  error_code text,
  created_at timestamptz not null default now(),
  unique (run_id, step_index)
);
create index if not exists agent_steps_run_idx on public.agent_steps (run_id, step_index);

create table if not exists public.agent_artifacts (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.agent_runs(id) on delete cascade,
  type text not null check (type in ('plan','checklist','diff','walkthrough')),
  title text not null,
  content text not null,
  metadata jsonb,
  created_at timestamptz not null default now()
);
create index if not exists agent_artifacts_run_idx on public.agent_artifacts (run_id, created_at);

create table if not exists public.agent_approvals (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.agent_runs(id) on delete cascade,
  user_id text not null,
  action_type text not null check (action_type in ('create_or_update_file','create_pr','trigger_workflow','create_branch')),
  payload jsonb not null default '{}'::jsonb,
  token_hash text,
  expires_at timestamptz not null default (now() + interval '10 minutes'),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','expired')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists agent_approvals_user_pending_idx
  on public.agent_approvals (user_id, status, expires_at);

alter table public.agent_runs enable row level security;
alter table public.agent_steps enable row level security;
alter table public.agent_artifacts enable row level security;
alter table public.agent_approvals enable row level security;

drop policy if exists agent_runs_owner_select on public.agent_runs;
create policy agent_runs_owner_select on public.agent_runs
  for select to authenticated
  using (
    user_id = (select auth.jwt() ->> 'sub')
    and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  );

drop policy if exists agent_steps_owner_select on public.agent_steps;
create policy agent_steps_owner_select on public.agent_steps
  for select to authenticated
  using (exists (
    select 1 from public.agent_runs r
    where r.id = agent_steps.run_id
      and r.user_id = (select auth.jwt() ->> 'sub')
      and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
      and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  ));

drop policy if exists agent_artifacts_owner_select on public.agent_artifacts;
create policy agent_artifacts_owner_select on public.agent_artifacts
  for select to authenticated
  using (exists (
    select 1 from public.agent_runs r
    where r.id = agent_artifacts.run_id
      and r.user_id = (select auth.jwt() ->> 'sub')
      and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
      and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  ));

drop policy if exists agent_approvals_owner_select on public.agent_approvals;
create policy agent_approvals_owner_select on public.agent_approvals
  for select to authenticated
  using (
    user_id = (select auth.jwt() ->> 'sub')
    and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  );

revoke all on public.agent_runs, public.agent_steps, public.agent_artifacts, public.agent_approvals from public, anon, authenticated;
grant select on public.agent_runs, public.agent_steps, public.agent_artifacts to authenticated;
-- Never expose token_hash to Firebase clients; only the service role can read/consume it.
grant select (id, run_id, user_id, action_type, payload, expires_at, status, created_at, decided_at)
  on public.agent_approvals to authenticated;
grant all on public.agent_runs, public.agent_steps, public.agent_artifacts, public.agent_approvals to service_role;

create or replace function public.consume_agent_approval(
  p_approval_id uuid,
  p_user_id text,
  p_action_type text,
  p_token_hash text
) returns jsonb
language plpgsql
security invoker
set search_path = public
as $$
declare v_payload jsonb;
begin
  update public.agent_approvals
     set status = 'expired', token_hash = null
   where id = p_approval_id and user_id = p_user_id
     and status in ('pending','approved') and expires_at <= now();

  update public.agent_approvals
     set token_hash = null
   where id = p_approval_id and user_id = p_user_id
     and action_type = p_action_type and status = 'approved'
     and expires_at > now() and token_hash = p_token_hash
     and exists (
       select 1 from public.agent_runs r
       where r.id = agent_approvals.run_id
         and r.user_id = p_user_id
         and r.cancel_requested = false
         and r.status in ('running','needs_approval')
     )
  returning payload into v_payload;

  return v_payload;
end;
$$;
revoke all on function public.consume_agent_approval(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.consume_agent_approval(uuid,text,text,text) to service_role;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='agent_runs') then
      alter publication supabase_realtime add table public.agent_runs;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='agent_steps') then
      alter publication supabase_realtime add table public.agent_steps;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='agent_approvals') then
      alter publication supabase_realtime add table public.agent_approvals;
    end if;
  end if;
end $$;
