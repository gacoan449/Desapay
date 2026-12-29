create table if not exists public.ai_chat_quotas (
  user_id text not null,
  quota_date date not null default ((now() at time zone 'Asia/Jakarta')::date),
  used_count integer not null default 0,
  input_tokens_est integer not null default 0,
  output_tokens_est integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, quota_date)
);
grant select, insert, update, delete on public.ai_chat_quotas to service_role;

-- Regression test: free quota accepts exactly the configured daily count.
begin;
set local role service_role;
do $$
declare
  test_uid text := 'quota-test-' || gen_random_uuid()::text;
  result jsonb;
  i integer;
begin
  for i in 1..15 loop
    result := public.consume_ai_chat_quota(test_uid, 15, 0);
    if (result->>'allowed')::boolean is not true then
      raise exception 'free quota rejected request %: %', i, result;
    end if;
  end loop;
  result := public.consume_ai_chat_quota(test_uid, 15, 0);
  if (result->>'allowed')::boolean is not false
     or (result->>'used_count')::integer <> 15
     or (result->>'remaining')::integer <> 0 then
    raise exception 'free quota did not block request 16: %', result;
  end if;
  delete from public.ai_chat_quotas where user_id = test_uid;
end $$;
rollback;
