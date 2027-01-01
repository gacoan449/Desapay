-- Private long-term Sahabat memories. Firebase UID is assigned only by the
-- authenticated Edge Function; client roles receive no table privileges.
begin;

create table if not exists public.sahabat_user_memories (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  memory_key text not null,
  content text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint sahabat_user_memories_key_length check (char_length(memory_key) between 1 and 64),
  constraint sahabat_user_memories_content_length check (char_length(content) between 1 and 500),
  constraint sahabat_user_memories_owner_key_unique unique (user_id, memory_key)
);

create index if not exists sahabat_user_memories_owner_updated_idx
  on public.sahabat_user_memories (user_id, updated_at desc);

alter table public.sahabat_user_memories enable row level security;
revoke all on table public.sahabat_user_memories from anon, authenticated;
grant all on table public.sahabat_user_memories to service_role;

commit;
