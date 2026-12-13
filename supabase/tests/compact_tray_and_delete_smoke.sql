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
-- Two saved feedings share one FIFO allocation. Deleting either must leave the other intact.
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Feed A','session',1,'quantity',10,'inventory_product_id',:'feed_a'),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000002','date',current_date,'name','Feed A','session',2,'quantity',12,'inventory_product_id',:'feed_a'),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000003','date',current_date-1,'name','Feed B','session',1,'quantity',8,'inventory_product_id',:'feed_b')));
select updated_at as saved_revision from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000001' \gset
-- A stale deletion is rejected without releasing any stock.
do $$ begin
 begin
  perform public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',true,'a1600000-0000-0000-0000-000000000001','2000-01-01');
  raise exception 'FAILED: stale delete allowed';
 exception when sqlstate '40001' then null;end;
end $$;
select pg_temp.check_it((select remaining=78 from public.inventory_receipts where product_id=:'feed_a'),'Stale delete left stock unchanged');
select public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',true,'a1600000-0000-0000-0000-000000000001',:'saved_revision');
select public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',true,'a1600000-0000-0000-0000-000000000001',:'saved_revision');
select pg_temp.check_it((select remaining=88 from public.inventory_receipts where product_id=:'feed_a'),'Delete/retry restores exactly 10 kg');
select pg_temp.check_it((select quantity=12 from public.inventory_usage where product_id=:'feed_a'),'Shared usage retains other feeding');
reset role;
select pg_temp.check_it((select quantity_kg=12 and cost_snapshot=480 from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000002'),'Remaining cost agrees with FIFO usage');
set local role authenticated;
select pg_temp.check_it((select remaining=92 from public.inventory_receipts where product_id=:'feed_b'),'Other date and product unchanged');
do $$ begin
 begin
  perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object('id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Stale restored feed','session',1,'quantity',10)));
  raise exception 'FAILED: stale editor restored deleted entry';
 exception when sqlstate '40001' then null;end;
end $$;
select public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',true,'a1600000-0000-0000-0000-000000000002',(select updated_at from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000002'));
select pg_temp.check_it((select remaining=100 from public.inventory_receipts where product_id=:'feed_a'),'Last feed deletion returns all stock');
select pg_temp.check_it(not exists(select 1 from public.inventory_usage where product_id=:'feed_a'),'Zero usage is removed');
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','a1700000-0000-0000-0000-000000000001','date',current_date,'name','Bio','quantity',2,'inventory_product_id',:'bio'),
 jsonb_build_object('id','a1700000-0000-0000-0000-000000000002','date',current_date,'name','Outside mineral','quantity',5)));
select public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',false,'a1700000-0000-0000-0000-000000000001',(select updated_at from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000001'));
select pg_temp.check_it((select remaining=10 from public.inventory_receipts where product_id=:'bio'),'Treatment deletion returns Store stock');
select pg_temp.check_it(exists(select 1 from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000002'),'Other treatment preserved');
select public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',false,'a1700000-0000-0000-0000-000000000002',(select updated_at from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000002'));
-- Explicit intervals have no fabricated timestamps and accept the active day even before 2:30am.
select public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',75,'readings',array['EMPTY','FEW','LOT','EMPTY']));
select public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',75,'readings',array['EMPTY','FEW','LOT','EMPTY']));
select public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',150,'readings',array['LOT','LOT','FEW','EMPTY']));
select pg_temp.check_it((select count(*)=2 and bool_and(feeding_at is null and checking_at is null and crop_id is not null) from public.pond_tray_checks),'Two interval observations, retry-safe, no false timestamps');
do $$ declare mins int; begin
 foreach mins in array array[0,74,151] loop
  begin
   perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',3,'check_after_minutes',mins,'readings',array['EMPTY','FEW','LOT','EMPTY']));
   raise exception 'FAILED: invalid interval accepted';
  exception when sqlstate '22023' then null;end;
 end loop;
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',1,'check_after_minutes',60,'readings',array['EMPTY','FEW','LOT','EMPTY']));
  raise exception 'FAILED: feed observation overwritten';
 exception when sqlstate '40001' then null;end;
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id',gen_random_uuid(),'feeding_date',current_date,'feed_number',3,'check_after_minutes',60,'readings',array['EMPTY']));
  raise exception 'FAILED: missing tray accepted';
 exception when sqlstate '22023' then null;end;
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id',gen_random_uuid(),'feeding_date',(now() at time zone 'Asia/Kolkata')::date+1,'feed_number',3,'check_after_minutes',60,'readings',array['EMPTY','FEW','LOT','EMPTY']));
  raise exception 'FAILED: future date accepted';
 exception when sqlstate '22023' then null;end;
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',90,'expected_revision','2000-01-01','readings',array['EMPTY','FEW','LOT','EMPTY']));
  raise exception 'FAILED: stale observation correction accepted';
 exception when sqlstate '40001' then null;end;
end $$;
select public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',90,'expected_revision',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000001'),'readings',array['EMPTY','FEW','LOT','EMPTY']));
-- Older clients can still record exact times without new interval fields.
insert into public.pond_tray_checks(pond_id,feeding_at,checking_at,readings,entered_by) values('a1300000-0000-0000-0000-000000000001',now()-interval '3 hours',now()-interval '1 hour',array['EMPTY','FEW','LOT','EMPTY'],auth.uid());
select pg_temp.check_it((select count(*)=1 from public.pond_tray_checks where feeding_at is not null and feeding_date is not null and feed_number is not null),'Legacy timestamps remain readable');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.delete_pond_record_entry('a1300000-0000-0000-0000-000000000001',true,'a1600000-0000-0000-0000-000000000003',now());
  raise exception 'FAILED: other farmer deleted records';
 exception when insufficient_privilege then null;end;
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','{}'::jsonb);
  raise exception 'FAILED: other farmer wrote observations';
 exception when insufficient_privilege then null;end;
end $$;
rollback;
