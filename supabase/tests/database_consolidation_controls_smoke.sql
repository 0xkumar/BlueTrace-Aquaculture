\set ON_ERROR_STOP on
-- New-record controls restored by the combined upgrade. No historical fixtures.
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_consolidation(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,phone_confirmed_at,raw_user_meta_data) values
 ('ce100000-0000-4000-8000-000000000001','+919700019911',now(),'{"full_name":"Consolidation owner"}'),
 ('ce100000-0000-4000-8000-000000000002','+919700019912',now(),'{"full_name":"Read-only worker"}'),
 ('ce100000-0000-4000-8000-000000000003','+919700019913',now(),'{"full_name":"Other farm owner"}');
select set_config('request.jwt.claim.sub','ce100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.create_farm_workspace('Consolidation farm','Coast','ce200000-0000-4000-8000-000000000001');
select public.create_pond_with_initial_costs(jsonb_build_object(
 'farm_id','ce200000-0000-4000-8000-000000000001','name','Consolidation pond',
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null) pond \gset
select set_config('test.consolidation.pond',:'pond',true);
select public.start_pond_crop(:'pond','ce300000-0000-4000-8000-000000000001',100000,current_date-85,
 date_trunc('month',current_date-85)::date,3,'Test hatchery','VANNAMEI',0,false,'Consolidation crop');
select public.save_farmer_report_selection_with_filters('ce200000-0000-4000-8000-000000000001',
 'Saved report',array['ce300000-0000-4000-8000-000000000001'::uuid],
 '{"blocks":[],"ponds":[],"search":"Consolidation","from":"2026-01-01","to":"2026-12-31"}') report \gset
select pg_temp.check_consolidation((:'report'::jsonb->'filters'->>'search')='Consolidation','Saved Report filters round trip');
select set_config('test.consolidation.report',:'report'::jsonb->>'id',true);
do $$ begin
 begin
  perform public.save_farmer_report_selection_with_filters('ce200000-0000-4000-8000-000000000001',
   'Invalid report',array['ce300000-0000-4000-8000-000000000001'::uuid],
   '{"blocks":[],"ponds":[],"search":"","from":"2026-02-31"}');
  raise exception 'FAILED: invalid report date accepted';
 exception when invalid_parameter_value then null; end;
end $$;
select public.add_store_purchase('ce400000-0000-4000-8000-000000000001',
 'ce200000-0000-4000-8000-000000000001','Feed','Consolidation feed','Consolidation feed',1,
 10,'bags',25,'bags',2500,'1',current_date) product \gset
select set_config('test.consolidation.product',:'product',true);
do $$ begin
 begin
  perform public.save_pond_record_entries(current_setting('test.consolidation.pond')::uuid,true,
   jsonb_build_array(jsonb_build_object('id','ce500000-0000-4000-8000-000000000001',
   'date',current_date-1,'name','Feed 1','session',1,'quantity',10,
   'inventory_product_id',current_setting('test.consolidation.product')::uuid)));
  raise exception 'FAILED: feed used stock before its purchase date';
 exception when invalid_parameter_value then
  if position('purchased on or before' in sqlerrm)=0 and position('before its purchase date' in sqlerrm)=0 then raise; end if;
 end;
end $$;
select pg_temp.check_consolidation((select count(*)=0 from public.pond_feed_entries where pond_id=:'pond'),
 'Rejected backdated feed leaves no entry');
select pg_temp.check_consolidation((select sum(remaining)=250 from public.inventory_receipts where product_id=:'product'),
 'Rejected backdated feed preserves all purchased stock');
select public.save_pond_record_entries(:'pond',true,jsonb_build_array(jsonb_build_object(
 'id','ce500000-0000-4000-8000-000000000001','date',current_date,'name','Feed 1','session',1,
 'quantity',10,'inventory_product_id',:'product')));
select pg_temp.check_consolidation((select sum(remaining)=240 from public.inventory_receipts where product_id=:'product'),
 'Feed can use stock on its purchase day');
reset role;
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level,status) values
 ('ce600000-0000-4000-8000-000000000001','ce200000-0000-4000-8000-000000000001',
 'ce100000-0000-4000-8000-000000000002','WORKER','READ','ACTIVE');
select set_config('request.jwt.claim.sub','ce100000-0000-4000-8000-000000000002',true);
set local role authenticated;
select pg_temp.check_consolidation(public.can_access_pond(:'pond') and not public.can_write_pond(:'pond'),
 'A worker with READ defaults can view but cannot write');
do $$ begin
 begin
  perform public.save_pond_record_entries(current_setting('test.consolidation.pond')::uuid,true,'[]');
  raise exception 'FAILED: read-only worker could save feed';
 exception when insufficient_privilege then null; end;
 begin
  perform public.save_farmer_report_selection_with_filters('ce200000-0000-4000-8000-000000000001',
   'Take over',array['ce300000-0000-4000-8000-000000000001'::uuid],
   '{"blocks":[],"ponds":[],"search":""}',
   current_setting('test.consolidation.report')::uuid);
  raise exception 'FAILED: read-only worker replaced another owner report';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','ce100000-0000-4000-8000-000000000003',true);
set local role authenticated;
select public.create_farm_workspace('Foreign farm','Coast','ce200000-0000-4000-8000-000000000003');
select public.create_pond_with_initial_costs(jsonb_build_object(
 'farm_id','ce200000-0000-4000-8000-000000000003','name','Foreign pond',
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null) foreign_pond \gset
select set_config('test.consolidation.foreign',:'foreign_pond',true);
do $$ begin
 begin
  perform public.save_farmer_report_selection_with_filters('ce200000-0000-4000-8000-000000000001',
   'Foreign selection',array['ce300000-0000-4000-8000-000000000001'::uuid],
   '{"blocks":[],"ponds":[],"search":""}');
  raise exception 'FAILED: foreign owner saved another farm report';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 begin
  insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
   values('ce600000-0000-4000-8000-000000000001',current_setting('test.consolidation.foreign')::uuid,'WRITE');
  raise exception 'FAILED: cross-farm pond assignment accepted';
 exception when check_violation then null; end;
 begin
  update public.farms set timezone='Invalid/Timezone' where id='ce200000-0000-4000-8000-000000000001';
  raise exception 'FAILED: invalid farm timezone accepted';
 exception when invalid_parameter_value then null; end;
 begin
  insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by)
   values(current_setting('test.consolidation.pond')::uuid,current_date,'Other','NaN'::numeric,
   'ce100000-0000-4000-8000-000000000001');
  raise exception 'FAILED: NaN expense accepted';
 exception when check_violation then null; end;
end $$;
set local role anon;
do $$ begin
 begin
  perform public.can_access_pond(current_setting('test.consolidation.pond')::uuid);
  raise exception 'FAILED: anonymous access helper execution accepted';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
\echo Consolidation permission, reporting and purchase-date checks passed.
