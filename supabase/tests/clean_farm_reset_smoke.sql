\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_clean_reset(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ad100000-0000-0000-0000-000000000001','+919700006901','{"full_name":"Clean reset owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ad200000-0000-0000-0000-000000000001','Clean reset farm','ad100000-0000-0000-0000-000000000001'),
 ('ad200000-0000-0000-0000-000000000002','Other farm','ad100000-0000-0000-0000-000000000001');
insert into public.feed_products(id,brand,product_name,platform_managed) values
 ('ad700000-0000-0000-0000-000000000001','Platform feed','Feed 2',true);
select set_config('request.jwt.claim.sub','ad100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ad300000-0000-0000-0000-000000000001','farm_id','ad200000-0000-0000-0000-000000000001','name','Audit pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by) values
 ('ad400000-0000-0000-0000-000000000001','ad300000-0000-0000-0000-000000000001',current_date,10,20,auth.uid());
select updated_at report_revision from public.pond_vibrio_reports where id='ad400000-0000-0000-0000-000000000001' \gset
select public.delete_daily_report_observation('ad300000-0000-0000-0000-000000000001','microbiology','ad400000-0000-0000-0000-000000000001',:'report_revision');
select public.create_pond_with_initial_costs(jsonb_build_object('id','ad300000-0000-0000-0000-000000000002','farm_id','ad200000-0000-0000-0000-000000000002','name','Other audit pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by) values
 ('ad400000-0000-0000-0000-000000000002','ad300000-0000-0000-0000-000000000002',current_date,8,9,auth.uid());
select public.delete_daily_report_observation('ad300000-0000-0000-0000-000000000002','microbiology','ad400000-0000-0000-0000-000000000002',(select updated_at from public.pond_vibrio_reports where id='ad400000-0000-0000-0000-000000000002'));
select public.add_store_purchase('ad500000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','Feed','Private custom feed','Private custom feed',null,1,'bags',25,'bags',2500,'2',current_date);
select public.add_store_purchase('ad500000-0000-0000-0000-000000000002','ad200000-0000-0000-0000-000000000001','Feed','Shared custom feed','Shared custom feed',null,1,'bags',25,'bags',2500,'2',current_date);
select public.add_store_purchase('ad500000-0000-0000-0000-000000000003','ad200000-0000-0000-0000-000000000002','Feed','Shared custom feed','Shared custom feed',null,1,'bags',25,'bags',2500,'2',current_date);
select public.add_store_purchase('ad500000-0000-0000-0000-000000000004','ad200000-0000-0000-0000-000000000001','Feed','Platform feed','Platform feed',null,1,'bags',25,'bags',2500,'2',current_date);
-- An unused product can already have been forgotten by its normal delete RPC.
select public.add_store_purchase('ad500000-0000-0000-0000-000000000005','ad200000-0000-0000-0000-000000000001','Feed','Forgotten feed','Forgotten feed',null,1,'bags',25,'bags',2500,'2',current_date);
select public.delete_store_purchase('ad510000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','ad500000-0000-0000-0000-000000000005','purchase',0);
reset role;
insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values
 ('ad100000-0000-0000-0000-000000000001','RECORD_DELETED','inventory_receipt','ad500000-0000-0000-0000-000000000005');
insert into public.notifications(user_id,type,title,body,entity_id) values
 ('ad100000-0000-0000-0000-000000000001','test','Deleted report','Old result','ad400000-0000-0000-0000-000000000001');
insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json) values
 ('ad100000-0000-0000-0000-000000000001','TEST','other_farm','ad200000-0000-0000-0000-000000000002',jsonb_build_object('farm_id','ad200000-0000-0000-0000-000000000002','notes','ad200000-0000-0000-0000-000000000001'));
-- Force a late failure and verify the extra cleanup participates in rollback.
create function pg_temp.reject_clean_farm_delete() returns trigger language plpgsql as $$
begin raise exception 'Intentional reset rollback'; end $$;
create trigger clean_reset_rollback before delete on public.farms for each row when(old.id='ad200000-0000-0000-0000-000000000001') execute function pg_temp.reject_clean_farm_delete();
set local role authenticated;
do $$ begin
 begin perform public.reset_farm_data_cleanly('ad600000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','Clean reset farm');
 exception when raise_exception then if sqlerrm<>'Intentional reset rollback' then raise; end if; end;
end $$;
reset role;
select pg_temp.check_clean_reset(exists(select 1 from public.audit_logs where entity_id='ad400000-0000-0000-0000-000000000001'),'Failed reset restores deleted-report history');
select pg_temp.check_clean_reset(exists(select 1 from public.feed_products where brand='Private custom feed'),'Failed reset keeps private catalog definition');
drop trigger clean_reset_rollback on public.farms;
set local role authenticated;
select public.reset_farm_data_cleanly('ad600000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','Clean reset farm')->>'farm_id' fresh_farm \gset
select pg_temp.check_clean_reset(public.reset_farm_data_cleanly('ad600000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','Clean reset farm')->>'farm_id'=:'fresh_farm','Retry returns the same empty farm');
reset role;
select pg_temp.check_clean_reset(not exists(select 1 from public.audit_logs where entity_id in ('ad400000-0000-0000-0000-000000000001','ad500000-0000-0000-0000-000000000005')),'Previously deleted records leave no audit history');
select pg_temp.check_clean_reset(not exists(select 1 from public.notifications where entity_id='ad400000-0000-0000-0000-000000000001'),'Previously deleted report notice removed');
select pg_temp.check_clean_reset(not exists(select 1 from public.feed_products where brand in ('Private custom feed','Forgotten feed')),'Private and already forgotten feed definitions removed');
select pg_temp.check_clean_reset(exists(select 1 from public.feed_products where brand='Shared custom feed'),'Other farm keeps shared feed');
select pg_temp.check_clean_reset(exists(select 1 from public.audit_logs where entity_id='ad400000-0000-0000-0000-000000000002'),'Other farm keeps deleted-report snapshots');
select pg_temp.check_clean_reset(exists(select 1 from public.feed_products where id='ad700000-0000-0000-0000-000000000001'),'Platform catalog is preserved');
select pg_temp.check_clean_reset(exists(select 1 from public.audit_logs where entity_id='ad200000-0000-0000-0000-000000000002'),'Free-text UUID never claims another farm audit');
select pg_temp.check_clean_reset(not exists(select 1 from public.farm_record_origins where farm_id='ad200000-0000-0000-0000-000000000001'),'Reset removes private provenance');
select pg_temp.check_clean_reset((select remaining=25 from public.inventory_receipts where id='ad500000-0000-0000-0000-000000000003'),'Other farm stock remains intact');
select pg_temp.check_clean_reset(not exists(select 1 from public.ponds where farm_id=:'fresh_farm'),'Replacement has zero ponds');
insert into auth.users(id,phone,raw_user_meta_data) values ('ad100000-0000-0000-0000-000000000002','+919700006902','{"full_name":"Other reset actor"}');
select set_config('request.jwt.claim.sub','ad100000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
 begin
  perform public.get_farm_reset_cleanup('ad600000-0000-0000-0000-000000000001','ad200000-0000-0000-0000-000000000001','Clean reset farm');
  raise exception 'FAILED: another actor saw reset cleanup IDs';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.reset_farm_data_cleanly(gen_random_uuid(),'ad200000-0000-0000-0000-000000000002','Other farm');
  raise exception 'FAILED: another actor reset the farm';
 exception when sqlstate '42501' then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','ad100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.reset_farm_data_cleanly(gen_random_uuid(),'ad200000-0000-0000-0000-000000000002','Other farm');
reset role;
select pg_temp.check_clean_reset(not exists(select 1 from public.feed_products where brand='Shared custom feed'),'Last farm reset forgets shared custom name');
select pg_temp.check_clean_reset(exists(select 1 from public.profiles where id='ad100000-0000-0000-0000-000000000001'),'Account survives');
select pg_temp.check_clean_reset(not has_function_privilege('authenticated','public.farm_reset_record_farm(jsonb)','EXECUTE'),'Provenance resolver remains private');
rollback;
