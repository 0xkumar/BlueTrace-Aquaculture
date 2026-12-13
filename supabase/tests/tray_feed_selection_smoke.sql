\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$ begin if v is distinct from true then raise exception 'FAILED: %',label;end if;end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1100000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Inline owner"}'),
 ('a1100000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values('a1200000-0000-0000-0000-000000000001','Inline farm','a1100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1300000-0000-0000-0000-000000000001','farm_id','a1200000-0000-0000-0000-000000000001','name','Inline pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI');
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000001','a1200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,4,'bags',25,'bags',1000) feed_a \gset
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000002','a1200000-0000-0000-0000-000000000001','Feed','CP','CP',3,4,'bags',25,'bags',2000) feed_b \gset
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000003','a1200000-0000-0000-0000-000000000001','Probiotics','GutPro',null,null,10,'kg',1,'packets',1000) bio \gset
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Morning','session',1,'quantity',12.5),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000002','date',current_date,'name','Afternoon I','session',2,'quantity',8),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000003','date',current_date,'name','Afternoon II','session',3,'quantity',6)));
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',75,'readings',array['EMPTY','FEW','EMPTY','LOT'])));
select pg_temp.check_it((select count(*)=1 and min(feed_number)=2 from public.pond_tray_checks),'Feed 2 can be recorded first');
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',75,'readings',array['EMPTY','FEW','EMPTY','LOT'])));
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',90,'readings',array['FEW','EMPTY','LOT','EMPTY'])));
select pg_temp.check_it((select count(*)=2 from public.pond_tray_checks),'Feed 1 can follow Feed 2; retry does not duplicate');
-- The shared Edit/Save changes both observations in one transaction.
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(
 jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',105,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'readings',array['EMPTY','EMPTY','LOT','EMPTY']),
 jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',90,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000002'),'readings',array['EMPTY','FEW','EMPTY','LOT'])));
select pg_temp.check_it((select min(check_after_minutes)=90 and max(check_after_minutes)=105 from public.pond_tray_checks),'Both edits committed');
do $$ begin
 begin
  perform public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(
   jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',120,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'readings',array['EMPTY','EMPTY','LOT','EMPTY']),
   jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',120,'expected_revision','2000-01-01','readings',array['EMPTY','FEW','EMPTY','LOT'])));
  raise exception 'FAILED: stale second row accepted';
 exception when sqlstate '40001' then null;end;
 perform pg_temp.check_it((select check_after_minutes=105 from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'Stale second row rolls back first edit');
 begin
  perform public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(
   jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',3,'check_after_minutes',60,'readings',array['EMPTY','FEW','EMPTY','LOT']),
   jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',4,'check_after_minutes',60,'readings',array['EMPTY','FEW','EMPTY','LOT'])));
  raise exception 'FAILED: unrecorded feed accepted';
 exception when sqlstate '22023' then null;end;
 perform pg_temp.check_it(not exists(select 1 from public.pond_tray_checks where feed_number=3),'Invalid batch leaves new observation unsaved');
 begin
  perform public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',2,'check_after_minutes',60,'readings',array['EMPTY','FEW','EMPTY','LOT'])));
  raise exception 'FAILED: duplicate feed observation accepted';
 exception when sqlstate '40001' then null;end;
end $$;
-- Feed corrections can exchange numbers atomically, regardless of update order.
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(
 jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',2,'check_after_minutes',105,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'readings',array['EMPTY','EMPTY','LOT','EMPTY']),
 jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',1,'check_after_minutes',90,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000002'),'readings',array['EMPTY','FEW','EMPTY','LOT'])));
select pg_temp.check_it((select feed_number=2 from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'Identity retained during feed correction');
-- An old observation remains editable even if no feed row exists anymore.
select public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000009','feeding_date',current_date,'feed_number',9,'check_after_minutes',75,'readings',array['EMPTY','FEW','EMPTY','LOT']));
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000009','feeding_date',current_date,'feed_number',9,'check_after_minutes',90,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000009'),'readings',array['EMPTY','FEW','EMPTY','LOT'])));
select pg_temp.check_it((select check_after_minutes=90 from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000009'),'Historical observation remains correctable');
select pg_temp.check_it((select count(*)=3 and sum(quantity_kg)=26.5 from public.pond_feed_entries),'Tray selection never changes feed quantities');
select pg_temp.check_it((select bool_and(remaining=quantity) from public.inventory_receipts),'Tray edits never deduct Store stock');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin
 perform public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001','[]'::jsonb);
 raise exception 'FAILED: other farmer saved observations';
 exception when insufficient_privilege then null;end;end $$;
rollback;
