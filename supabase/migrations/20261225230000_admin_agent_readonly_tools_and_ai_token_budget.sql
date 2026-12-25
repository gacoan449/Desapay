-- Admin-only read-only Supabase Agent tools and configurable AI output budgets.
alter table public.ai_chat_config drop constraint if exists ai_chat_config_free_max_output_tokens_check;
alter table public.ai_chat_config drop constraint if exists ai_chat_config_paid_max_output_tokens_check;
alter table public.ai_chat_config drop constraint if exists ai_chat_config_max_output_tokens_check;
alter table public.ai_chat_config
  add constraint ai_chat_config_free_max_output_tokens_check check (free_max_output_tokens between 64 and 1000000),
  add constraint ai_chat_config_paid_max_output_tokens_check check (paid_max_output_tokens between 256 and 1000000),
  add constraint ai_chat_config_max_output_tokens_check check (max_output_tokens between 32 and 1000000);

create or replace function public.admin_agent_list_tables()
returns jsonb language sql security definer set search_path = pg_catalog
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'table_name', c.table_name,
    'columns', (select jsonb_agg(jsonb_build_object('name', col.column_name, 'type', col.data_type) order by col.ordinal_position)
      from information_schema.columns col where col.table_schema='public' and col.table_name=c.table_name)
  ) order by c.table_name), '[]'::jsonb)
  from information_schema.tables c
  where c.table_schema='public' and c.table_type='BASE TABLE';
$$;

create or replace function public.admin_agent_read_sql(p_query text)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare
  v_query text := btrim(coalesce(p_query,''));
  v_result jsonb;
begin
  if length(v_query) < 6 or length(v_query) > 12000
     or v_query !~* '^(select|with)[[:space:]]'
     or position(';' in v_query) > 0
     or v_query ~* '\\m(insert|update|delete|merge|alter|drop|create|truncate|grant|revoke|copy|call|do|execute|pg_read_file|pg_write_file|dblink|lo_import|lo_export)\\M'
     or v_query ~* '--|/\\*|\\*/' then
    raise exception 'only_single_read_only_select_queries_allowed';
  end if;
  execute 'select coalesce(jsonb_agg(to_jsonb(q) - array[''access_token'',''refresh_token'',''id_token'',''token'',''secret'',''password'',''pin_hash'',''pin_salt'',''api_key'',''service_role_key'']), ''[]''::jsonb) from (' || v_query || ' limit 200) q'
    into v_result;
  return coalesce(v_result, '[]'::jsonb);
end;
$$;
revoke all on function public.admin_agent_list_tables() from public, anon, authenticated;
revoke all on function public.admin_agent_read_sql(text) from public, anon, authenticated;
grant execute on function public.admin_agent_list_tables() to service_role;
grant execute on function public.admin_agent_read_sql(text) to service_role;
