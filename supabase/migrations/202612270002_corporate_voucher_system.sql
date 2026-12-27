-- Corporate Voucher System: atomic quota claims, server-side checkout redemption,
-- double-redeem prevention, idempotent refund/release, and anti-abuse device rate limiting.

create table if not exists public.vouchers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9-]{3,24}$'),
  title text not null,
  category text not null default 'ALL' check (category in ('ALL', 'BELANJAKU', 'PPOB', 'AI')),
  discount_type text not null check (discount_type in ('PERCENT', 'FIXED')),
  discount_value bigint not null check (discount_value > 0),
  max_discount bigint check (max_discount is null or max_discount > 0),
  min_spend bigint not null default 0 check (min_spend >= 0),
  quota_total integer not null check (quota_total >= 1),
  quota_claimed integer not null default 0 check (quota_claimed >= 0 and quota_claimed <= quota_total),
  per_user_limit integer not null default 1 check (per_user_limit >= 1),
  starts_at timestamptz not null default now(),
  expires_at timestamptz not null,
  is_limited_badge boolean not null default false,
  terms text not null default '',
  status text not null default 'ACTIVE' check (status in ('DRAFT', 'ACTIVE', 'PAUSED', 'EXHAUSTED', 'EXPIRED')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expires_at > starts_at),
  check (discount_type <> 'PERCENT' or (discount_value <= 100 and max_discount is not null))
);

create table if not exists public.user_vouchers (
  id uuid primary key default gen_random_uuid(),
  voucher_id uuid not null references public.vouchers(id) on delete cascade,
  user_id text not null,
  status text not null default 'AVAILABLE' check (status in ('AVAILABLE', 'LOCKED', 'REDEEMED', 'EXPIRED')),
  order_ref text,
  discount_amount bigint not null default 0 check (discount_amount >= 0),
  device_hash text,
  claimed_at timestamptz not null default now(),
  locked_at timestamptz,
  redeemed_at timestamptz,
  released_at timestamptz,
  updated_at timestamptz not null default now()
);

create index if not exists user_vouchers_user_status_idx
  on public.user_vouchers(user_id, status, claimed_at desc);

create index if not exists user_vouchers_voucher_user_idx
  on public.user_vouchers(voucher_id, user_id);

create unique index if not exists user_vouchers_order_ref_unique_idx
  on public.user_vouchers(voucher_id, order_ref)
  where order_ref is not null;

-- Append-only event log for idempotency (prevents double-redeem and double-refund).
create table if not exists public.voucher_events (
  id uuid primary key default gen_random_uuid(),
  user_voucher_id uuid references public.user_vouchers(id) on delete cascade,
  voucher_id uuid references public.vouchers(id) on delete cascade,
  event_type text not null check (event_type in ('CLAIM', 'LOCK', 'REDEEM', 'RELEASE')),
  idempotency_key text not null unique,
  order_ref text,
  user_id text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- Daily rate limit table for anti-abuse / multi-account farming protection.
create table if not exists public.voucher_claim_rate_limits (
  bucket_key text not null,
  day_key text not null,
  attempts integer not null default 0 check (attempts >= 0),
  updated_at timestamptz not null default now(),
  primary key (bucket_key, day_key)
);

alter table public.vouchers enable row level security;
alter table public.user_vouchers enable row level security;
alter table public.voucher_events enable row level security;
alter table public.voucher_claim_rate_limits enable row level security;

revoke all on public.vouchers, public.user_vouchers, public.voucher_events, public.voucher_claim_rate_limits from anon, authenticated;
grant all on public.vouchers, public.user_vouchers, public.voucher_events, public.voucher_claim_rate_limits to service_role;

-- Helper: calculate authoritative server-side discount.
create or replace function public.calculate_voucher_discount(
  p_discount_type text,
  p_discount_value bigint,
  p_max_discount bigint,
  p_subtotal bigint
) returns bigint language plpgsql immutable set search_path = ''
as $$
declare
  v_raw bigint;
begin
  if p_subtotal is null or p_subtotal <= 0 then
    return 0;
  end if;
  if p_discount_type = 'PERCENT' then
    v_raw := (p_subtotal * p_discount_value) / 100;
    if p_max_discount is not null then
      v_raw := least(v_raw, p_max_discount);
    end if;
    return greatest(0, least(p_subtotal, v_raw));
  end if;
  return greatest(0, least(p_subtotal, p_discount_value));
end;
$$;

-- 1) Atomic Voucher Claim (anti race-condition / kalah cepat + anti-tuyul device rate limit).
create or replace function public.claim_voucher_atomic(
  p_user_id text,
  p_code text default null,
  p_voucher_id uuid default null,
  p_device_hash text default null
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_code text := nullif(upper(btrim(coalesce(p_code, ''))), '');
  v_day text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD');
  v_user_attempts integer;
  v_device_attempts integer;
  v_voucher public.vouchers%rowtype;
  v_updated public.vouchers%rowtype;
  v_user_claimed integer;
  v_user_voucher public.user_vouchers%rowtype;
begin
  if p_user_id is null or length(btrim(p_user_id)) not between 1 and 128 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_USER', 'http_status', 400,
      'message', 'Identitas pengguna tidak valid.');
  end if;
  if v_code is null and p_voucher_id is null then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_VOUCHER_CODE', 'http_status', 400,
      'message', 'Kode voucher wajib diisi.');
  end if;
  if v_code is not null and v_code !~ '^[A-Z0-9-]{3,24}$' then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_VOUCHER_CODE', 'http_status', 400,
      'message', 'Format kode voucher tidak valid.');
  end if;

  -- Daily rate limiting per account & per device hash (anti brute-force / tuyul).
  insert into public.voucher_claim_rate_limits(bucket_key, day_key, attempts, updated_at)
    values('u:' || p_user_id, v_day, 1, now())
    on conflict(bucket_key, day_key) do update
      set attempts = public.voucher_claim_rate_limits.attempts + 1, updated_at = now()
    returning attempts into v_user_attempts;
  if v_user_attempts > 30 then
    return jsonb_build_object('ok', false, 'error_code', 'RATE_LIMIT_USER', 'http_status', 429,
      'message', 'Batas percobaan klaim harian akun sudah tercapai.');
  end if;

  if p_device_hash is not null and p_device_hash ~ '^[a-fA-F0-9]{64}$' then
    insert into public.voucher_claim_rate_limits(bucket_key, day_key, attempts, updated_at)
      values('d:' || lower(p_device_hash), v_day, 1, now())
      on conflict(bucket_key, day_key) do update
        set attempts = public.voucher_claim_rate_limits.attempts + 1, updated_at = now()
      returning attempts into v_device_attempts;
    if v_device_attempts > 20 then
      return jsonb_build_object('ok', false, 'error_code', 'RATE_LIMIT_DEVICE', 'http_status', 429,
        'message', 'Batas percobaan klaim harian perangkat sudah tercapai.');
    end if;
  end if;

  if p_voucher_id is not null then
    select * into v_voucher from public.vouchers where id = p_voucher_id;
  else
    select * into v_voucher from public.vouchers where code = v_code;
  end if;

  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_FOUND', 'http_status', 404,
      'message', 'Voucher tidak ditemukan.');
  end if;

  -- Serialize same-user claims for the same voucher to enforce per_user_limit strictly.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_voucher.id::text || ':' || p_user_id, 0)
  );

  select count(*)::integer into v_user_claimed
    from public.user_vouchers
    where voucher_id = v_voucher.id
      and user_id = p_user_id
      and status in ('AVAILABLE', 'LOCKED', 'REDEEMED');

  if v_user_claimed >= v_voucher.per_user_limit then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_USER_LIMIT_REACHED', 'http_status', 409,
      'message', 'Batas klaim voucher untuk akun Anda sudah tercapai.');
  end if;

  if v_voucher.status <> 'ACTIVE' and v_voucher.status <> 'EXHAUSTED' then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_INACTIVE', 'http_status', 409,
      'message', 'Voucher sedang tidak aktif.');
  end if;
  if now() < v_voucher.starts_at then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_STARTED', 'http_status', 409,
      'message', 'Periode voucher belum dimulai.');
  end if;
  if now() > v_voucher.expires_at then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_EXPIRED', 'http_status', 409,
      'message', 'Voucher sudah kedaluwarsa.');
  end if;

  -- Atomic quota increment: only one concurrent claimant wins the final slot.
  update public.vouchers
    set quota_claimed = quota_claimed + 1,
        status = case when quota_claimed + 1 >= quota_total then 'EXHAUSTED' else status end,
        updated_at = now()
    where id = v_voucher.id
      and status = 'ACTIVE'
      and now() between starts_at and expires_at
      and quota_claimed < quota_total
    returning * into v_updated;

  if not found then
    return jsonb_build_object(
      'ok', false,
      'error_code', 'VOUCHER_QUOTA_EXHAUSTED',
      'http_status', 409,
      'message', 'Yah, kuota voucher baru saja habis!'
    );
  end if;

  insert into public.user_vouchers(voucher_id, user_id, status, device_hash)
    values(v_updated.id, p_user_id, 'AVAILABLE', lower(nullif(p_device_hash, '')))
    returning * into v_user_voucher;

  insert into public.voucher_events(user_voucher_id, voucher_id, event_type, idempotency_key, user_id, metadata)
    values(
      v_user_voucher.id,
      v_updated.id,
      'CLAIM',
      'claim:' || v_user_voucher.id::text,
      p_user_id,
      jsonb_build_object('code', v_updated.code, 'quota_claimed', v_updated.quota_claimed, 'quota_total', v_updated.quota_total)
    );

  return jsonb_build_object(
    'ok', true,
    'user_voucher_id', v_user_voucher.id,
    'voucher_id', v_updated.id,
    'code', v_updated.code,
    'status', v_user_voucher.status,
    'quota_claimed', v_updated.quota_claimed,
    'quota_total', v_updated.quota_total,
    'quota_remaining', greatest(0, v_updated.quota_total - v_updated.quota_claimed)
  );
end;
$$;

-- 2) Atomic Voucher Redeem / Lock (anti double-redeem + authoritative server-side discount).
create or replace function public.redeem_voucher_atomic(
  p_user_id text,
  p_category text,
  p_subtotal bigint,
  p_order_ref text,
  p_idempotency_key text,
  p_user_voucher_id uuid default null,
  p_voucher_code text default null,
  p_mode text default 'REDEEM'
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_mode text := upper(coalesce(p_mode, 'REDEEM'));
  v_category text := upper(btrim(coalesce(p_category, 'ALL')));
  v_code text := nullif(upper(btrim(coalesce(p_voucher_code, ''))), '');
  v_event public.voucher_events%rowtype;
  v_uv public.user_vouchers%rowtype;
  v_voucher public.vouchers%rowtype;
  v_discount bigint;
begin
  if v_mode not in ('LOCK', 'REDEEM') then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_MODE', 'http_status', 400,
      'message', 'Mode penukaran voucher tidak valid.');
  end if;
  if p_user_id is null or p_order_ref is null or btrim(p_order_ref) = '' or p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_REDEEM_INPUT', 'http_status', 400,
      'message', 'Parameter penukaran voucher tidak lengkap.');
  end if;
  if p_subtotal is null or p_subtotal < 0 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_SUBTOTAL', 'http_status', 400,
      'message', 'Nominal transaksi tidak valid.');
  end if;

  -- Idempotency check prevents duplicate redemption on retry.
  select * into v_event from public.voucher_events where idempotency_key = p_idempotency_key;
  if found then
    select * into v_uv from public.user_vouchers where id = v_event.user_voucher_id;
    select * into v_voucher from public.vouchers where id = v_event.voucher_id;
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'user_voucher_id', v_uv.id,
      'code', v_voucher.code,
      'status', v_uv.status,
      'discount_amount', v_uv.discount_amount
    );
  end if;

  -- Lock the user_voucher row strictly so two parallel transactions cannot consume it.
  if p_user_voucher_id is not null then
    select * into v_uv from public.user_vouchers
      where id = p_user_voucher_id and user_id = p_user_id
      for update;
  elsif v_code is not null then
    select uv.* into v_uv from public.user_vouchers uv
      join public.vouchers v on v.id = uv.voucher_id
      where uv.user_id = p_user_id
        and v.code = v_code
        and (
          uv.status = 'AVAILABLE'
          or (uv.status = 'LOCKED' and uv.order_ref = p_order_ref)
        )
      order by uv.claimed_at asc
      limit 1
      for update of uv;
  end if;

  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'USER_VOUCHER_NOT_FOUND', 'http_status', 404,
      'message', 'Voucher pengguna tidak ditemukan atau belum diklaim.');
  end if;

  select * into v_voucher from public.vouchers where id = v_uv.voucher_id;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_FOUND', 'http_status', 404,
      'message', 'Data voucher tidak ditemukan.');
  end if;

  if v_uv.status = 'LOCKED' and v_uv.order_ref = p_order_ref and v_mode = 'REDEEM' then
    update public.user_vouchers
      set status = 'REDEEMED', redeemed_at = now(), updated_at = now()
      where id = v_uv.id;
    insert into public.voucher_events(user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata)
      values(v_uv.id, v_voucher.id, 'REDEEM', p_idempotency_key, p_order_ref, p_user_id,
        jsonb_build_object('discount_amount', v_uv.discount_amount));
    return jsonb_build_object(
      'ok', true,
      'user_voucher_id', v_uv.id,
      'voucher_id', v_voucher.id,
      'code', v_voucher.code,
      'status', 'REDEEMED',
      'discount_amount', v_uv.discount_amount
    );
  end if;

  if v_uv.status <> 'AVAILABLE' then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ALREADY_USED', 'http_status', 409,
      'message', 'Voucher ini sedang dipakai transaksi lain atau sudah digunakan.');
  end if;

  if now() < v_voucher.starts_at or now() > v_voucher.expires_at then
    update public.user_vouchers set status = 'EXPIRED', updated_at = now() where id = v_uv.id and now() > v_voucher.expires_at;
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_EXPIRED', 'http_status', 409,
      'message', 'Voucher sudah kedaluwarsa atau belum berlaku.');
  end if;

  if v_voucher.category <> 'ALL' and v_voucher.category <> v_category then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_CATEGORY_MISMATCH', 'http_status', 400,
      'message', 'Voucher ini tidak berlaku untuk kategori transaksi tersebut.');
  end if;

  if p_subtotal < v_voucher.min_spend then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_MIN_SPEND_NOT_MET', 'http_status', 400,
      'message', 'Nominal transaksi belum mencapai minimal belanja voucher.');
  end if;

  v_discount := public.calculate_voucher_discount(
    v_voucher.discount_type,
    v_voucher.discount_value,
    v_voucher.max_discount,
    p_subtotal
  );

  update public.user_vouchers
    set status = case when v_mode = 'LOCK' then 'LOCKED' else 'REDEEMED' end,
        order_ref = p_order_ref,
        discount_amount = v_discount,
        locked_at = case when v_mode = 'LOCK' then now() else locked_at end,
        redeemed_at = case when v_mode = 'REDEEM' then now() else redeemed_at end,
        updated_at = now()
    where id = v_uv.id and status = 'AVAILABLE';

  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ALREADY_USED', 'http_status', 409,
      'message', 'Voucher ini baru saja dipakai transaksi lain.');
  end if;

  insert into public.voucher_events(user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata)
    values(
      v_uv.id,
      v_voucher.id,
      v_mode,
      p_idempotency_key,
      p_order_ref,
      p_user_id,
      jsonb_build_object('subtotal', p_subtotal, 'discount_amount', v_discount, 'category', v_category)
    );

  return jsonb_build_object(
    'ok', true,
    'user_voucher_id', v_uv.id,
    'voucher_id', v_voucher.id,
    'code', v_voucher.code,
    'status', case when v_mode = 'LOCK' then 'LOCKED' else 'REDEEMED' end,
    'discount_amount', v_discount
  );
end;
$$;

-- 3) Idempotent Voucher Release (anti double-refund on cancelled/failed checkout).
create or replace function public.release_voucher_atomic(
  p_user_id text,
  p_user_voucher_id uuid,
  p_order_ref text,
  p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_event public.voucher_events%rowtype;
  v_uv public.user_vouchers%rowtype;
  v_voucher public.vouchers%rowtype;
  v_next_status text;
begin
  select * into v_event from public.voucher_events where idempotency_key = p_idempotency_key;
  if found then
    return jsonb_build_object('ok', true, 'idempotent', true, 'user_voucher_id', p_user_voucher_id);
  end if;

  select * into v_uv from public.user_vouchers
    where id = p_user_voucher_id and user_id = p_user_id
    for update;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'USER_VOUCHER_NOT_FOUND', 'http_status', 404,
      'message', 'Voucher pengguna tidak ditemukan.');
  end if;

  -- Never double-release if already AVAILABLE or attached to a different order.
  if v_uv.status = 'AVAILABLE' then
    return jsonb_build_object('ok', true, 'idempotent', true, 'user_voucher_id', v_uv.id, 'status', 'AVAILABLE');
  end if;
  if v_uv.order_ref is distinct from p_order_ref then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ORDER_MISMATCH', 'http_status', 409,
      'message', 'Voucher tidak terikat pada transaksi ini.');
  end if;
  if v_uv.status not in ('LOCKED', 'REDEEMED') then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_RELEASABLE', 'http_status', 409,
      'message', 'Status voucher tidak dapat dikembalikan.');
  end if;

  select * into v_voucher from public.vouchers where id = v_uv.voucher_id;
  v_next_status := case when v_voucher.expires_at > now() then 'AVAILABLE' else 'EXPIRED' end;

  update public.user_vouchers
    set status = v_next_status,
        order_ref = null,
        discount_amount = 0,
        released_at = now(),
        updated_at = now()
    where id = v_uv.id and status in ('LOCKED', 'REDEEMED');

  insert into public.voucher_events(user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata)
    values(
      v_uv.id,
      v_uv.voucher_id,
      'RELEASE',
      p_idempotency_key,
      p_order_ref,
      p_user_id,
      jsonb_build_object('next_status', v_next_status)
    );

  return jsonb_build_object('ok', true, 'user_voucher_id', v_uv.id, 'status', v_next_status);
end;
$$;

revoke all on function public.calculate_voucher_discount(text, bigint, bigint, bigint) from public, anon, authenticated;
revoke all on function public.claim_voucher_atomic(text, text, uuid, text) from public, anon, authenticated;
revoke all on function public.redeem_voucher_atomic(text, text, bigint, text, text, uuid, text, text) from public, anon, authenticated;
revoke all on function public.release_voucher_atomic(text, uuid, text, text) from public, anon, authenticated;

grant execute on function public.calculate_voucher_discount(text, bigint, bigint, bigint) to service_role;
grant execute on function public.claim_voucher_atomic(text, text, uuid, text) to service_role;
grant execute on function public.redeem_voucher_atomic(text, text, bigint, text, text, uuid, text, text) to service_role;
grant execute on function public.release_voucher_atomic(text, uuid, text, text) to service_role;
