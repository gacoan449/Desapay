-- Separate free-tier response budget used by Sahabat DesaPay Edge Function.
alter table public.ai_chat_config
  add column if not exists free_max_output_tokens integer not null default 1024;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.ai_chat_config'::regclass
      and conname = 'ai_chat_config_free_max_output_tokens_check'
  ) then
    alter table public.ai_chat_config
      add constraint ai_chat_config_free_max_output_tokens_check
      check (free_max_output_tokens between 64 and 8192);
  end if;
end;
$$;
