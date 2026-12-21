begin;

do $do$
begin
  insert into public.app_notifications
    (audience, target_uid, category, title, body, idempotency_key, created_by)
  values ('global', null, 'promo', 'First', 'Unique key test', 'rls-unique-key-001', 'test-admin');
  begin
    insert into public.app_notifications
      (audience, target_uid, category, title, body, idempotency_key, created_by)
    values ('global', null, 'promo', 'Duplicate', 'Must be rejected', 'rls-unique-key-001', 'test-admin');
    raise exception 'Expected duplicate idempotency key to be rejected';
  exception when unique_violation then
    null;
  end;
end;
$do$;

insert into public.app_notifications
  (audience, target_uid, category, title, body, idempotency_key, created_by)
values
  ('global', null, 'pengumuman', 'Global', 'Visible to all', 'rls-test-global-001', 'test-admin'),
  ('user', 'user-a', 'voucher', 'Own', 'Visible to user-a', 'rls-test-user-a-001', 'test-admin'),
  ('user', 'user-b', 'voucher', 'Private', 'Hidden from user-a', 'rls-test-user-b-001', 'test-admin');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"user-a","role":"authenticated"}',
  true);

do $test$
declare visible_count integer;
begin
  select count(*) into visible_count from public.app_notifications;
  if visible_count <> 3 then
    raise exception 'RLS expected 3 visible notifications, got %', visible_count;
  end if;

  begin
    insert into public.app_notifications
      (audience, target_uid, category, title, body, idempotency_key, created_by)
    values ('global', null, 'promo', 'Forbidden', 'Client write', 'rls-client-write-001', 'user-a');
    raise exception 'RLS expected client INSERT to be denied';
  exception when insufficient_privilege then
    null;
  end;

  begin
    perform count(*) from public.notification_deliveries;
    raise exception 'RLS expected client read of delivery table to be denied';
  exception when insufficient_privilege then
    null;
  end;

  begin
    insert into public.notification_deliveries (notification_id)
    select id from public.app_notifications limit 1;
    raise exception 'RLS expected client INSERT into delivery table to be denied';
  exception when insufficient_privilege then
    null;
  end;
end;
$test$;

rollback;
