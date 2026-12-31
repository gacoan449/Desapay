-- Dedup approval yang masih menunggu. Aditif: baris lama (resource_key NULL) tidak terdampak.
alter table public.agent_approvals
  add column if not exists resource_key text;

-- Predikat index tidak boleh memakai now(); aplikasi menandai baris kedaluwarsa
-- sebagai 'expired' sebelum insert.
create unique index if not exists agent_approvals_pending_resource_uidx
  on public.agent_approvals (user_id, action_type, resource_key)
  where status = 'pending' and resource_key is not null;
