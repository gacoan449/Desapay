-- Idempotent server-side Digiflazz deposit-ticket requests.
create table if not exists public.digiflazz_deposit_requests (
  id uuid primary key default gen_random_uuid(),
  admin_uid text not null,
  idempotency_key text not null,
  request_hash text not null check (request_hash ~ '^[a-f0-9]{64}$'),
  amount bigint not null check (amount > 0),
  bank text not null,
  owner_name text not null,
  status text not null default 'SUBMITTING' check (status in ('SUBMITTING','SUCCESS','FAILED','UNKNOWN')),
  provider_response jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(admin_uid,idempotency_key)
);
alter table public.digiflazz_deposit_requests enable row level security;
revoke all on public.digiflazz_deposit_requests from anon,authenticated;
grant all on public.digiflazz_deposit_requests to service_role;

create or replace function public.begin_digiflazz_deposit(
  p_admin_uid text,p_idempotency_key text,p_request_hash text,
  p_amount bigint,p_bank text,p_owner_name text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_existing public.digiflazz_deposit_requests%rowtype; v_row public.digiflazz_deposit_requests%rowtype;
begin
  if p_admin_uid is null or length(p_admin_uid) not between 1 and 128
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128
    or p_request_hash is null or p_request_hash !~ '^[a-f0-9]{64}$'
    or p_amount is null or p_amount<=0 or p_amount>100000000
    or p_bank is null or length(btrim(p_bank)) not between 1 and 100
    or p_owner_name is null or length(btrim(p_owner_name)) not between 1 and 150 then
    raise exception 'invalid_digiflazz_deposit' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_admin_uid||':'||p_idempotency_key,0));
  select * into v_existing from public.digiflazz_deposit_requests
    where admin_uid=p_admin_uid and idempotency_key=p_idempotency_key for update;
  if found then
    if v_existing.request_hash<>p_request_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('id',v_existing.id,'status',v_existing.status,'provider_response',v_existing.provider_response,'reused',true);
  end if;
  insert into public.digiflazz_deposit_requests(admin_uid,idempotency_key,request_hash,amount,bank,owner_name)
    values(p_admin_uid,p_idempotency_key,p_request_hash,p_amount,btrim(p_bank),btrim(p_owner_name))
    returning * into v_row;
  return jsonb_build_object('id',v_row.id,'status',v_row.status,'provider_response',v_row.provider_response,'reused',false);
end;
$$;

create or replace function public.finish_digiflazz_deposit(
  p_id uuid,p_status text,p_provider_response jsonb
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_row public.digiflazz_deposit_requests%rowtype;
begin
  if p_status not in ('SUCCESS','FAILED','UNKNOWN') then raise exception 'invalid_deposit_status' using errcode='22023'; end if;
  select * into v_row from public.digiflazz_deposit_requests where id=p_id for update;
  if not found then raise exception 'deposit_request_not_found' using errcode='P0002'; end if;
  if v_row.status in ('SUCCESS','FAILED','UNKNOWN') then
    return jsonb_build_object('id',v_row.id,'status',v_row.status,'provider_response',v_row.provider_response,'reused',true);
  end if;
  update public.digiflazz_deposit_requests set status=p_status,
    provider_response=coalesce(p_provider_response,'{}'::jsonb),updated_at=now()
    where id=p_id returning * into v_row;
  return jsonb_build_object('id',v_row.id,'status',v_row.status,'provider_response',v_row.provider_response,'reused',false);
end;
$$;
revoke all on function public.begin_digiflazz_deposit(text,text,text,bigint,text,text) from public,anon,authenticated;
revoke all on function public.finish_digiflazz_deposit(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.begin_digiflazz_deposit(text,text,text,bigint,text,text) to service_role;
grant execute on function public.finish_digiflazz_deposit(uuid,text,jsonb) to service_role;
