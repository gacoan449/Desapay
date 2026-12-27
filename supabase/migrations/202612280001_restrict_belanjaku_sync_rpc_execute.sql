begin;

revoke all on function public.sync_belanjaku_area(
  text, text, text, boolean, timestamptz
) from public, anon, authenticated;
grant execute on function public.sync_belanjaku_area(
  text, text, text, boolean, timestamptz
) to service_role;

revoke all on function public.sync_belanjaku_product(
  text, text, text, bigint, bigint, boolean, text, timestamptz
) from public, anon, authenticated;
grant execute on function public.sync_belanjaku_product(
  text, text, text, bigint, bigint, boolean, text, timestamptz
) to service_role;

revoke all on function public.sync_belanjaku_voucher(
  text, text, bigint, bigint, bigint, bigint, bigint,
  timestamptz, timestamptz, boolean, timestamptz
) from public, anon, authenticated;
grant execute on function public.sync_belanjaku_voucher(
  text, text, bigint, bigint, bigint, bigint, bigint,
  timestamptz, timestamptz, boolean, timestamptz
) to service_role;

commit;
