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
    result := public.consume_ai_chat_quota(test_uid, 15);
    if (result->>'ok')::boolean is not true then
      raise exception 'free quota rejected request %: %', i, result;
    end if;
  end loop;
  result := public.consume_ai_chat_quota(test_uid, 15);
  if (result->>'ok')::boolean is not false
     or (result->>'used_count')::integer <> 15
     or (result->>'remaining')::integer <> 0 then
    raise exception 'free quota did not block request 16: %', result;
  end if;
  delete from public.ai_chat_quotas where user_id = test_uid;
end $$;
rollback;
