-- Isolated PostgreSQL test for Sahabat Firebase JWT RLS and quota RPC.
insert into public.ai_chat_quotas(user_id, quota_date, used_count)
values ('uid-owner', (now() at time zone 'Asia/Jakarta')::date, 2),
       ('uid-other', (now() at time zone 'Asia/Jakarta')::date, 4);

do $$
begin
  if has_table_privilege('anon','public.ai_chat_config','INSERT')
     or has_table_privilege('authenticated','public.ai_chat_config','UPDATE')
     or has_table_privilege('authenticated','public.ai_chat_quotas','DELETE') then
    raise exception 'client write privilege unexpectedly granted';
  end if;
  if has_function_privilege('anon','public.consume_ai_chat_quota(text,integer,integer)','EXECUTE')
     or has_function_privilege('authenticated','public.consume_ai_chat_quota(text,integer,integer)','EXECUTE') then
    raise exception 'client can execute service-only quota RPC';
  end if;
end $$;

set role anon;
select set_config('request.jwt.claims','{}',false);
do $$ begin
  if (select count(*) from public.ai_chat_config) <> 0 then
    raise exception 'anon without Firebase claims read config';
  end if;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"uid-owner"}',false);
do $$ begin
  if (select count(*) from public.ai_chat_config) <> 1 then
    raise exception 'valid Firebase user cannot read config';
  end if;
  if (select count(*) from public.ai_chat_quotas) <> 1 then
    raise exception 'Firebase user can read another user quota or cannot read own quota';
  end if;
  if (select used_count from public.ai_chat_quotas where user_id='uid-owner') <> 2 then
    raise exception 'own quota row mismatch';
  end if;
end $$;

select set_config('request.jwt.claims',
  '{"iss":"https://wrong-issuer.example","aud":"desapay-9918f","sub":"uid-owner"}',false);
do $$ begin
  if (select count(*) from public.ai_chat_config) <> 0
     or (select count(*) from public.ai_chat_quotas) <> 0 then
    raise exception 'wrong Firebase issuer passed RLS';
  end if;
end $$;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"wrong-audience","sub":"uid-owner"}',false);
do $$ begin
  if (select count(*) from public.ai_chat_config) <> 0 then
    raise exception 'wrong Firebase audience passed RLS';
  end if;
end $$;
reset role;

set role service_role;
do $$
declare a jsonb; b jsonb; c jsonb;
begin
  if (now() at time zone 'Asia/Jakarta')::date <> current_date + ((extract(time zone from now()) / 86400)::int) * interval '0 day' then
    null;
  end if;
  a := public.consume_ai_chat_quota('quota-atomic-test',2,10);
  b := public.consume_ai_chat_quota('quota-atomic-test',2,11);
  c := public.consume_ai_chat_quota('quota-atomic-test',2,12);
  if a->>'allowed' <> 'true' or b->>'allowed' <> 'true' or c->>'allowed' <> 'false'
     or (c->>'used_count')::int <> 2 then
    raise exception 'atomic quota limit failed: %, %, %',a,b,c;
  end if;
  if (a->>'quota_date')::date <> (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'quota date is not Asia/Jakarta';
  end if;
end $$;
reset role;
