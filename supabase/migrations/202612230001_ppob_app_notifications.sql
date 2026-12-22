-- Create the durable user inbox event in the same transaction as the ledger transition.
create or replace function public.notify_ppob_transaction_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_title text;
  v_body text;
  v_key text;
begin
  if new.status is not distinct from old.status then return new; end if;
  if new.status not in ('SUCCEEDED', 'FAILED') then return new; end if;
  v_status := case when new.status = 'SUCCEEDED' then 'sukses' else 'gagal' end;
  v_title := case when new.status = 'SUCCEEDED' then 'Transaksi berhasil' else 'Transaksi gagal' end;
  v_body := case
    when new.status = 'SUCCEEDED'
      then 'Transaksi ' || left(coalesce(new.product_name, new.sku, 'PPOB'), 100) || ' berhasil.'
    else 'Transaksi ' || left(coalesce(new.product_name, new.sku, 'PPOB'), 100) || ' gagal. Saldo yang ditahan telah dilepas.'
  end;
  v_key := 'ppob_' || new.id::text || '_' || lower(new.status);
  insert into public.app_notifications (
    audience, target_uid, category, title, body, status,
    visible_in_inbox, route_target, idempotency_key, created_by
  ) values (
    'user', new.user_id, 'transaksi', v_title, v_body, v_status,
    true, 'transactions', v_key, new.user_id
  ) on conflict (idempotency_key) do nothing;
  return new;
end;
$$;
drop trigger if exists wallet_ppob_status_notification on public.wallet_provider_transactions;
create trigger wallet_ppob_status_notification
after update of status on public.wallet_provider_transactions
for each row execute function public.notify_ppob_transaction_status();
revoke all on function public.notify_ppob_transaction_status() from public, anon, authenticated;
grant execute on function public.notify_ppob_transaction_status() to service_role;
