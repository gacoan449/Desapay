-- Safe cleanup and Supabase-native five-minute PPOB reconciliation schedule.
create or replace function public.release_expired_ppob_reservations()
returns integer language plpgsql security definer set search_path=''
as $$
declare v_tx public.wallet_provider_transactions%rowtype; v_account public.accounts%rowtype; v_count integer:=0;
begin
  for v_tx in
    select * from public.wallet_provider_transactions
    where status='RESERVED' and updated_at < now()-interval '10 minutes'
    order by updated_at
    for update skip locked
    limit 50
  loop
    select * into v_account from public.accounts where user_id=v_tx.user_id for update;
    if not found or v_account.reserved_balance < v_tx.reserved_amount then
      update public.wallet_provider_transactions set status='MANUAL_REVIEW',
        provider_message='expired_reservation_inconsistent',updated_at=now()
        where id=v_tx.id;
    else
      update public.accounts set reserved_balance=reserved_balance-v_tx.reserved_amount,
        version=version+1,updated_at=now() where user_id=v_tx.user_id;
      update public.wallet_provider_transactions set status='FAILED',reserved_amount=0,
        provider_status='NOT_SUBMITTED',
        provider_message='reservation_expired_before_provider_submission',
        completed_at=now(),updated_at=now() where id=v_tx.id;
    end if;
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$$;
revoke all on function public.release_expired_ppob_reservations() from public,anon,authenticated;
grant execute on function public.release_expired_ppob_reservations() to service_role;

create extension if not exists pg_cron;
create extension if not exists pg_net;
create extension if not exists supabase_vault;

create or replace function public.invoke_ppob_reconcile()
returns void language plpgsql security definer set search_path=''
as $$
declare v_url text; v_secret text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name='DESAPAY_SUPABASE_URL' limit 1;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name='RECONCILE_CRON_SECRET' limit 1;
  if coalesce(v_url,'')='' or coalesce(v_secret,'')='' then
    raise notice 'PPOB reconciliation skipped: Vault secrets are not configured';
    return;
  end if;
  perform net.http_post(
    url:=rtrim(v_url,'/')||'/functions/v1/ppob-reconcile',
    headers:=jsonb_build_object('content-type','application/json','x-reconcile-secret',v_secret),
    body:='{ "batch_size": 20 }'::jsonb,
    timeout_milliseconds:=10000
  );
end;
$$;
revoke all on function public.invoke_ppob_reconcile() from public,anon,authenticated;
grant execute on function public.invoke_ppob_reconcile() to service_role;

do $$
begin
  if exists(select 1 from cron.job where jobname='desapay-ppob-reconcile') then
    perform cron.unschedule(jobid) from cron.job where jobname='desapay-ppob-reconcile';
  end if;
  perform cron.schedule('desapay-ppob-reconcile','*/5 * * * *','select public.invoke_ppob_reconcile();');
end;
$$;
