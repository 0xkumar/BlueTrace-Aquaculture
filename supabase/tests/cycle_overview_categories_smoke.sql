\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_category(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label;end if;end $$;
select pg_temp.check_category((select category_snapshot='Probiotics' and category_snapshot_captured
 from public.pond_cycle_record_links where source_table='pond_application_entries' and record_id='ef600000-0000-0000-0000-000000000001'),
 'Backfill captures the known category and reruns preserve it after catalog edits');
select pg_temp.check_category((select category_snapshot is null and category_snapshot_captured
 from public.pond_cycle_record_links where source_table='pond_application_entries' and record_id='ef600000-0000-0000-0000-000000000002'),
 'Manual legacy categories remain explicitly unknown after reruns');
select pg_temp.check_category((select amount=10 and quantity=1 from public.pond_application_entries where id='ef600000-0000-0000-0000-000000000001'),
 'Upgrade changes no saved quantities or money');
-- Isolate the new metadata trigger. Operational inventory workflows retain
-- their own existing full-suite coverage and are not invoked by this fixture.
alter table public.pond_application_entries disable trigger user;
alter table public.pond_application_entries enable trigger capture_pond_cycle_record_link;
insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,inventory_product_id,entered_by) values
 ('ef600000-0000-0000-0000-000000000003','af300000-0000-0000-0000-000000000002',now(),current_date,'New category snapshot',1,'kg',5,'ef500000-0000-0000-0000-000000000001','af100000-0000-0000-0000-000000000001');
select pg_temp.check_category((select category_snapshot='Chemicals' and crop_id='af400000-0000-0000-0000-000000000099'
 from public.pond_cycle_record_links where source_table='pond_application_entries' and record_id='ef600000-0000-0000-0000-000000000003'),
 'New applications capture current category in the actual active cycle');
update public.inventory_products set category='Supplements' where id='ef500000-0000-0000-0000-000000000001';
update public.pond_application_entries set quantity=2 where id='ef600000-0000-0000-0000-000000000003';
select pg_temp.check_category((select category_snapshot='Chemicals' from public.pond_cycle_record_links where source_table='pond_application_entries' and record_id='ef600000-0000-0000-0000-000000000003'),
 'Editing a quantity after catalog changes preserves the saved category');
update public.pond_application_entries set inventory_product_id='ef500000-0000-0000-0000-000000000002' where id='ef600000-0000-0000-0000-000000000003';
select pg_temp.check_category((select category_snapshot='Minerals' and crop_id='af400000-0000-0000-0000-000000000099'
 from public.pond_cycle_record_links where source_table='pond_application_entries' and record_id='ef600000-0000-0000-0000-000000000003'),
 'Selecting a different product updates category but retains crop ownership');
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099');
 perform pg_temp.check_category(exists(select 1 from jsonb_array_elements(h->'applications') a
  where a->>'id'='ef600000-0000-0000-0000-000000000001' and a->>'category_snapshot'='Probiotics'),
  'Archive exposes the historical category rather than the current catalog category');
 perform pg_temp.check_category(exists(select 1 from jsonb_array_elements(h->'applications') a
  where a->>'id'='ef600000-0000-0000-0000-000000000003' and a->>'category_snapshot'='Minerals'),
  'Product-change snapshot is returned by the selected-cycle RPC');
 perform pg_temp.check_category(not exists(select 1 from jsonb_array_elements(
  public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007')->'applications') a
  where a->>'id' like 'ef600000%'),'New categories cannot leak into another cycle');
 begin perform public.pond_cycle_application_category('ef500000-0000-0000-0000-000000000001','af300000-0000-0000-0000-000000000002');
  raise exception 'FAILED: Client may invoke the private category helper';exception when insufficient_privilege then null;end;
 begin perform count(*) from public.pond_cycle_record_links;raise exception 'FAILED: Client may read private snapshots';
  exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099');
 perform pg_temp.check_category(h->'financials'='null'::jsonb,'Read-only members get no financial summary');
 perform pg_temp.check_category(not exists(select 1 from jsonb_array_elements(h->'applications') a where a ? 'amount'),
  'Category export does not expose treatment prices');
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_pond_cycle_history('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099');
  raise exception 'FAILED: Other owner may read the selected cycle';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
