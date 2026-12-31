-- Additive TriPay invoice persistence and request idempotency.
-- No production schema is changed until this migration is explicitly applied.
alter table public.transactions
  add column if not exists idempotency_key text,
  add column if not exists invoice_state text not null default 'NEW',
  add column if not exists payment_method text,
  add column if not exists payment_name text,
  add column if not exists checkout_url text,
  add column if not exists payment_code text,
  add column if not exists qr_url text,
  add column if not exists qr_string text,
  add column if not exists total_amount bigint,
  add column if not exists fee_merchant bigint,
  add column if not exists fee_customer bigint,
  add column if not exists expired_time bigint;

create unique index if not exists transactions_user_idempotency_key_uidx
  on public.transactions(user_id, idempotency_key)
  where idempotency_key is not null;

create index if not exists transactions_tripay_reference_idx
  on public.transactions(provider_sn)
  where provider_sn is not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'transactions_invoice_state_check'
      and conrelid = 'public.transactions'::regclass
  ) then
    alter table public.transactions
      add constraint transactions_invoice_state_check
      check (invoice_state in ('NEW','CREATING','READY','FAILED'));
  end if;
end
$$;

comment on column public.transactions.idempotency_key is
  'Client-generated request key scoped to Firebase UID; prevents duplicate TriPay invoices.';
comment on column public.transactions.invoice_state is
  'Invoice creation lifecycle, separate from payment status.';
