-- F7-7/F7-9: guarded publication and append-only layout history.
-- SECURITY INVOKER is intentional: RLS remains active for every write.
create table if not exists public.page_layout_history (
  page_key text not null,
  version bigint not null check (version > 0),
  config jsonb not null check (jsonb_typeof(config) = 'object' and pg_column_size(config) <= 262144),
  published_by text not null,
  published_at timestamptz not null default now(),
  note text not null default '',
  primary key (page_key, version),
  check (page_key ~ '^[a-z][a-z0-9_]{1,63}$')
);

alter table public.page_layout_history enable row level security;
revoke all on public.page_layout_history from anon, authenticated;
grant select, insert on public.page_layout_history to authenticated;

drop policy if exists "Firebase TOTP super admin manages page layout drafts" on public.page_layout_drafts;
create policy "Firebase TOTP super admins manage page layout drafts"
on public.page_layout_drafts for all to authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
)
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and updated_by = (select auth.jwt() ->> 'sub')
);

drop policy if exists "Firebase TOTP super admin updates published page layouts" on public.page_layout_live;
create policy "Firebase TOTP super admins update published page layouts"
on public.page_layout_live for update to authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
)
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and published_by = (select auth.jwt() ->> 'sub')
);

create policy "Firebase TOTP super admins read layout history"
on public.page_layout_history for select to authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
);

create policy "Firebase TOTP super admins append layout history"
on public.page_layout_history for insert to authenticated
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and published_by = (select auth.jwt() ->> 'sub')
);

create or replace function public.reject_page_layout_history_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  raise exception 'page_layout_history is append-only' using errcode = '42501';
end;
$$;
revoke all on function public.reject_page_layout_history_mutation() from public, anon, authenticated;
drop trigger if exists page_layout_history_append_only on public.page_layout_history;
create trigger page_layout_history_append_only
before update or delete on public.page_layout_history
for each row execute function public.reject_page_layout_history_mutation();

create or replace function public.is_valid_page_layout(p_page_key text, p_config jsonb)
returns boolean
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare
  v_blocks jsonb;
  v_block jsonb;
  v_type text;
  v_audience text;
  v_start timestamptz;
  v_end timestamptz;
  v_count integer;
  v_value jsonb;
begin
  if jsonb_typeof(p_config) is distinct from 'object' or pg_column_size(p_config) > 262144 then
    return false;
  end if;

  if p_page_key = 'home' then
    v_blocks := p_config #> '{live,blocks}';
    if jsonb_typeof(v_blocks) is distinct from 'array' then return false; end if;
    v_count := jsonb_array_length(v_blocks);
    if v_count < 1 or v_count > 30 then return false; end if;
    for v_block in select value from jsonb_array_elements(v_blocks)
    loop
      if jsonb_typeof(v_block) is distinct from 'object'
        or jsonb_typeof(v_block->'id') is distinct from 'string'
        or length(v_block->>'id') not between 1 and 64
        or jsonb_typeof(v_block->'type') is distinct from 'string'
        or jsonb_typeof(v_block->'enabled') is distinct from 'boolean'
        or jsonb_typeof(v_block->'order') is distinct from 'number'
        or jsonb_typeof(coalesce(v_block->'config','{}'::jsonb)) is distinct from 'object'
      then return false; end if;

      v_type := v_block->>'type';
      if v_type not in (
        'saldo_card','banner_carousel','quick_actions','menu_grid','announcement',
        'promo_cards','service_highlights','member_badge','cs_button','promo_strip',
        'flash_promo','voucher_strip'
      ) then return false; end if;

      v_value := v_block #> '{config,columns}';
      if v_value is not null and (jsonb_typeof(v_value) <> 'number'
        or (v_value #>> '{}')::numeric not between 1 and 6) then return false; end if;
      v_value := v_block #> '{config,spacing}';
      if v_value is not null and (jsonb_typeof(v_value) <> 'number'
        or (v_value #>> '{}')::numeric not between 0 and 48) then return false; end if;
      v_value := v_block #> '{config,radius}';
      if v_value is not null and (jsonb_typeof(v_value) <> 'number'
        or (v_value #>> '{}')::numeric not between 0 and 48) then return false; end if;

      foreach v_value in array array[
        v_block #> '{config,backgroundColor}',
        v_block #> '{config,textColor}',
        v_block #> '{config,borderColor}',
        v_block #> '{config,accentColor}',
        v_block #> '{config,color}',
        v_block #> '{config,badgeColor}'
      ]
      loop
        if v_value is not null and jsonb_typeof(v_value) <> 'null'
          and (v_value #>> '{}') !~ '^#[0-9A-Fa-f]{6}$'
        then return false; end if;
      end loop;

      if v_block ? 'audience' then
        v_audience := case
          when jsonb_typeof(v_block->'audience') = 'string' then v_block->>'audience'
          when jsonb_typeof(v_block->'audience') = 'object' then v_block #>> '{audience,segment}'
          else null end;
        if v_audience is null or v_audience not in ('all','new_user','kyc_pending','member_level') then return false; end if;
        if v_audience = 'member_level' and jsonb_typeof(v_block #> '{audience,levels}') is distinct from 'array' then return false; end if;
      end if;

      v_start := null;
      v_end := null;
      if v_block ? 'startAt' and jsonb_typeof(v_block->'startAt') <> 'null' then
        begin v_start := (v_block->>'startAt')::timestamptz;
        exception when others then return false; end;
      end if;
      if v_block ? 'endAt' and jsonb_typeof(v_block->'endAt') <> 'null' then
        begin v_end := (v_block->>'endAt')::timestamptz;
        exception when others then return false; end;
      end if;
      if v_start is not null and v_end is not null and v_start >= v_end then return false; end if;
    end loop;
    return true;
  elsif p_page_key = 'belanjaku' then
    if jsonb_typeof(p_config->'sections') is distinct from 'array'
      or jsonb_array_length(p_config->'sections') < 1
      or jsonb_array_length(p_config->'sections') > 4
      or exists (
        select 1 from jsonb_array_elements(p_config->'sections') s
        where jsonb_typeof(s) <> 'string'
          or s #>> '{}' not in ('banner','categories','vouchers','products')
      )
      or jsonb_typeof(p_config->'enabledSections') is distinct from 'array'
      or exists (
        select 1 from jsonb_array_elements(p_config->'enabledSections') s
        where jsonb_typeof(s) <> 'string'
          or s #>> '{}' not in ('banner','categories','vouchers','products')
      )
    then return false; end if;
    if coalesce(p_config->>'primaryColor','#0756D8') !~ '^#[0-9A-Fa-f]{6}$'
      or coalesce(p_config->>'accentColor','#0798EA') !~ '^#[0-9A-Fa-f]{6}$'
    then return false; end if;
    return true;
  end if;
  return false;
exception when others then
  return false;
end;
$$;

-- Defense in depth: validate every persisted live/history snapshot, including direct SQL writes.
alter table public.page_layout_live
  drop constraint if exists page_layout_live_config_schema_check;
alter table public.page_layout_live
  add constraint page_layout_live_config_schema_check
  check (public.is_valid_page_layout(page_key, config));

alter table public.page_layout_history
  drop constraint if exists page_layout_history_config_schema_check;
alter table public.page_layout_history
  add constraint page_layout_history_config_schema_check
  check (public.is_valid_page_layout(page_key, config));

create or replace function public.assert_firebase_totp_super_admin()
returns text
language plpgsql
stable
security invoker
set search_path = pg_catalog, public
as $$
declare v_claims jsonb := auth.jwt();
begin
  if (v_claims->>'iss') is distinct from 'https://securetoken.google.com/desapay-9918f'
    or (v_claims->>'aud') is distinct from 'desapay-9918f'
    or (v_claims->>'adminRole') is distinct from 'super_admin'
    or (v_claims #>> '{firebase,sign_in_second_factor}') is distinct from 'totp'
    or coalesce(v_claims->>'sub','') = ''
  then raise exception 'forbidden: Firebase Super Admin with TOTP required' using errcode = '42501'; end if;
  return v_claims->>'sub';
end;
$$;

create or replace function public.publish_page_layout(
  p_page_key text,
  p_expected_version bigint,
  p_note text default ''
)
returns bigint
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  v_actor text := public.assert_firebase_totp_super_admin();
  v_draft public.page_layout_drafts%rowtype;
  v_version bigint;
begin
  if p_page_key not in ('home','belanjaku') then
    raise exception 'unsupported page key' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_page_key, 0));
  select * into v_draft from public.page_layout_drafts
    where page_key = p_page_key for update;
  if not found then raise exception 'draft not found' using errcode = 'P0002'; end if;
  if v_draft.version <> p_expected_version then
    raise exception 'draft version conflict: expected %, actual %', p_expected_version, v_draft.version
      using errcode = '40001';
  end if;
  if not public.is_valid_page_layout(p_page_key, v_draft.config) then
    raise exception 'invalid layout configuration' using errcode = '22023';
  end if;
  select greatest(
    coalesce((select max(version) from public.page_layout_history where page_key=p_page_key),0),
    coalesce((select version from public.page_layout_live where page_key=p_page_key),0)
  ) + 1 into v_version;
  insert into public.page_layout_live(page_key,config,version,published_by,published_at)
    values (p_page_key,v_draft.config,v_version,v_actor,now())
    on conflict (page_key) do update set config=excluded.config,
      version=excluded.version,published_by=excluded.published_by,published_at=excluded.published_at;
  insert into public.page_layout_history(page_key,version,config,published_by,published_at,note)
    values (p_page_key,v_version,v_draft.config,v_actor,now(),left(coalesce(p_note,''),500));
  return v_version;
end;
$$;

create or replace function public.rollback_page_layout(
  p_page_key text,
  p_to_version bigint
)
returns bigint
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  v_actor text := public.assert_firebase_totp_super_admin();
  v_config jsonb;
  v_version bigint;
begin
  if p_page_key not in ('home','belanjaku') then
    raise exception 'unsupported page key' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_page_key, 0));
  select config into v_config from public.page_layout_history
    where page_key=p_page_key and version=p_to_version;
  if not found then raise exception 'history version not found' using errcode = 'P0002'; end if;
  if not public.is_valid_page_layout(p_page_key,v_config) then
    raise exception 'historical layout is invalid' using errcode = '22023';
  end if;
  select greatest(
    coalesce((select max(version) from public.page_layout_history where page_key=p_page_key),0),
    coalesce((select version from public.page_layout_live where page_key=p_page_key),0)
  ) + 1 into v_version;
  insert into public.page_layout_live(page_key,config,version,published_by,published_at)
    values (p_page_key,v_config,v_version,v_actor,now())
    on conflict (page_key) do update set config=excluded.config,
      version=excluded.version,published_by=excluded.published_by,published_at=excluded.published_at;
  insert into public.page_layout_history(page_key,version,config,published_by,published_at,note)
    values (p_page_key,v_version,v_config,v_actor,now(),'Rollback ke versi '||p_to_version);
  return v_version;
end;
$$;

revoke all on function public.publish_page_layout(text,bigint,text) from public, anon;
revoke all on function public.rollback_page_layout(text,bigint) from public, anon;
grant execute on function public.publish_page_layout(text,bigint,text) to authenticated;
grant execute on function public.rollback_page_layout(text,bigint) to authenticated;
