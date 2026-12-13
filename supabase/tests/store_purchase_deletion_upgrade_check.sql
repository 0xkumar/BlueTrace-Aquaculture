\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','f1e10000-0000-0000-0000-000000000001',true);
do $$ begin
 if not (select ever_used from public.inventory_receipts where id='f1e50000-0000-0000-0000-000000000001') then
  raise exception 'FAILED: existing consumed receipt was not backfilled'; end if;
 if not (select ever_used from public.store_pl_records where id='f1e50000-0000-0000-0000-000000000002') then
  raise exception 'FAILED: existing PL use was not backfilled'; end if;
 if (select ever_used from public.store_pl_records where id='f1e50000-0000-0000-0000-000000000004') then
  raise exception 'FAILED: unused later PL purchase was locked'; end if;
 if exists(select 1 from jsonb_array_elements(public.get_store_edit_history('f1e20000-0000-0000-0000-000000000001')) x
  where x->>'id' in ('f1e50000-0000-0000-0000-000000000001','f1e50000-0000-0000-0000-000000000002') and (x->>'can_delete')::boolean) then
  raise exception 'FAILED: existing used purchase offers deletion'; end if;
end $$;
rollback;
