\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values ('ad110000-0000-0000-0000-000000000001','+919700006911','{"full_name":"Upgrade reset owner"}');
insert into public.farms(id,name,owner_user_id) values ('ad210000-0000-0000-0000-000000000001','Upgrade reset farm','ad110000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ad110000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ad310000-0000-0000-0000-000000000001','farm_id','ad210000-0000-0000-0000-000000000001','name','Upgrade pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by) values
 ('ad410000-0000-0000-0000-000000000001','ad310000-0000-0000-0000-000000000001',current_date,3,7,auth.uid());
select public.delete_daily_report_observation('ad310000-0000-0000-0000-000000000001','microbiology','ad410000-0000-0000-0000-000000000001',(select updated_at from public.pond_vibrio_reports where id='ad410000-0000-0000-0000-000000000001'));
select public.add_store_purchase('ad510000-0000-0000-0000-000000000001','ad210000-0000-0000-0000-000000000001','Feed','Upgrade Store brand','Upgrade Store brand',null,1,'bags',25,'bags',100,'2',current_date);
reset role;
-- The normal admin form supplies a species scope, even when no stage/price is set.
insert into public.feed_products(id,brand,product_name,species_scope) values ('ad710000-0000-0000-0000-000000000001','Upgrade platform brand','Feed 2','VANNAMEI');
commit;
