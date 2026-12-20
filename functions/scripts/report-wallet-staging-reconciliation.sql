-- READ-ONLY staging reconciliation report. This script does not import or mutate data.
-- Usage:
-- psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v snapshot_id='<UUID>' -f functions/scripts/report-wallet-staging-reconciliation.sql
\set ON_ERROR_STOP on
\if :{?snapshot_id}
\else
  \echo 'ERROR: pass -v snapshot_id=<UUID>'
  \quit 2
\endif

with scoped as (
  select snapshot_id, user_id, source_document_id, legacy_balance, source_updated_at
  from public.wallet_import_staging
  where snapshot_id = :'snapshot_id'::uuid
),
duplicate_users as (
  select user_id from scoped group by user_id having count(*) > 1
),
duplicate_documents as (
  select source_document_id from scoped group by source_document_id having count(*) > 1
),
summary as (
  select
    count(*)::bigint as staging_rows,
    count(distinct user_id)::bigint as distinct_uids,
    count(*) filter (where nullif(btrim(user_id), '') is null)::bigint as missing_uid_rows,
    count(*) filter (where legacy_balance is null or legacy_balance < 0)::bigint as invalid_balance_rows,
    (select count(*) from duplicate_users)::bigint as duplicate_uid_groups,
    (select count(*) from duplicate_documents)::bigint as duplicate_source_document_groups,
    coalesce(sum(legacy_balance::numeric), 0::numeric) as total_legacy_balance_rupiah,
    min(source_updated_at) as oldest_source_updated_at,
    max(source_updated_at) as newest_source_updated_at
  from scoped
)
select *,
  case
    when staging_rows = 0 then 'BLOCKED_EMPTY_SNAPSHOT'
    when missing_uid_rows > 0 or invalid_balance_rows > 0
      or duplicate_uid_groups > 0 or duplicate_source_document_groups > 0
      then 'BLOCKED_DATA_QUALITY'
    when staging_rows <> distinct_uids then 'BLOCKED_UID_COUNT_MISMATCH'
    else 'STAGING_SHAPE_VALID_REQUIRES_EXTERNAL_SOURCE_TOTAL_REVIEW'
  end as reconciliation_status
from summary;

-- Show rows that require manual investigation; empty result is expected for clean staging.
select user_id, source_document_id, legacy_balance, source_updated_at
from public.wallet_import_staging
where snapshot_id = :'snapshot_id'::uuid
  and (nullif(btrim(user_id), '') is null or legacy_balance is null or legacy_balance < 0)
order by source_document_id;
