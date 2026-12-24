create extension if not exists pgcrypto;

create table if not exists public.user_integrations (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  provider text not null check (provider = 'github'),
  access_token text not null,
  github_username text not null,
  scopes text[] not null default '{}',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, provider)
);

create index if not exists user_integrations_user_provider_idx
  on public.user_integrations(user_id, provider);

alter table public.user_integrations enable row level security;
revoke all on public.user_integrations from anon, authenticated;
grant all on public.user_integrations to service_role;

create table if not exists public.github_oauth_states (
  state_hash text primary key,
  user_id text not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.github_oauth_states enable row level security;
revoke all on public.github_oauth_states from anon, authenticated;
grant all on public.github_oauth_states to service_role;

create or replace function public.consume_github_oauth_state(p_state_hash text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare v_user_id text;
begin
  delete from public.github_oauth_states
   where state_hash = p_state_hash
     and expires_at > now()
   returning user_id into v_user_id;
  return v_user_id;
end;
$$;
revoke all on function public.consume_github_oauth_state(text) from public, anon, authenticated;
grant execute on function public.consume_github_oauth_state(text) to service_role;

create or replace function public.cleanup_github_oauth_states()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.github_oauth_states where expires_at <= now();
$$;
revoke all on function public.cleanup_github_oauth_states() from public, anon, authenticated;
grant execute on function public.cleanup_github_oauth_states() to service_role;
