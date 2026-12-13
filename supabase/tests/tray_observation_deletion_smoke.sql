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
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',90,'readings',array['FEW','EMPTY','LOT','EMPTY'])));
-- Other farmers cannot delete; anonymous callers cannot execute the RPC.
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin
 perform public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000002',now());
 raise exception 'FAILED: other farmer deleted observation';
 exception when insufficient_privilege then null;end;end $$;
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000001',true);
select pg_temp.check_it(not has_function_privilege('anon','public.delete_feeding_tray_observation(uuid,uuid,timestamp with time zone)','EXECUTE'),'No anonymous delete access');
do $$ begin
 begin
  perform public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000002','2000-01-01');
  raise exception 'FAILED: stale revision deleted observation';
 exception when sqlstate '40001' then null;end;
 begin
  perform public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000002',null);
  raise exception 'FAILED: missing revision deleted observation';
 exception when sqlstate '40001' then null;end;
 perform pg_temp.check_it((select count(*)=2 from public.pond_tray_checks),'Rejected deletes preserve both observations');
end $$;
select public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000002',(select updated_at from public.pond_tray_checks where id='a1800000-0000-0000-0000-000000000002'));
select public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000002',null);
select pg_temp.check_it((select count(*)=1 and min(feed_number)=1 from public.pond_tray_checks),'Delete removes only Feed 2 and can be retried');
-- Both old single-entry and new batch callers are prevented from resurrecting IDs.
do $$ declare payload jsonb; begin
 payload:=jsonb_build_object('id','a1800000-0000-0000-0000-000000000002','feeding_date',current_date,'feed_number',2,'check_after_minutes',75,'readings',array['EMPTY','FEW','EMPTY','LOT']);
 begin
  perform public.save_feeding_tray_observation('a1300000-0000-0000-0000-000000000001',payload);
  raise exception 'FAILED: stale single Save restored deleted observation';
 exception when sqlstate '40001' then null;end;
 begin
  perform public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(
   jsonb_build_object('id','a1800000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',120,'expected_revision',(select updated_at from public.pond_tray_checks where feed_number=1),'readings',array['FEW','EMPTY','LOT','EMPTY']),payload));
  raise exception 'FAILED: stale batch restored deleted observation';
 exception when sqlstate '40001' then null;end;
 perform pg_temp.check_it((select check_after_minutes=90 from public.pond_tray_checks where feed_number=1),'Rejected stale batch rolls back other edits');
end $$;
-- A fresh observation for that feed is allowed after deletion.
select public.save_feeding_tray_observations('a1300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object('id','a1800000-0000-0000-0000-000000000003','feeding_date',current_date,'feed_number',2,'check_after_minutes',105,'readings',array['EMPTY','EMPTY','EMPTY','EMPTY'])));
select pg_temp.check_it((select count(*)=2 and max(check_after_minutes)=105 from public.pond_tray_checks),'Deleted feed can receive a new observation');
select pg_temp.check_it((select count(*)=3 and sum(quantity_kg)=26.5 from public.pond_feed_entries),'Tray deletion preserves actual feed records');
select pg_temp.check_it((select bool_and(remaining=quantity) from public.inventory_receipts),'Tray deletion leaves Store stock unchanged');
reset role;
select pg_temp.check_it((select count(*)=1 from public.audit_logs where entity_id='a1800000-0000-0000-0000-000000000002' and action='RECORD_DELETED' and entity_type='pond_tray_check'),'Deletion audit written once');
-- A current owner cannot delete an observation from an earlier crop.
update public.pond_crop_cycles set closed_at=now() where id='a1400000-0000-0000-0000-000000000001';
insert into public.pond_crop_cycles(id,pond_id,stocking_date,species)
 select 'a1400000-0000-0000-0000-000000000002',pond_id,stocking_date,species from public.pond_crop_cycles where id='a1400000-0000-0000-0000-000000000001';
set local role authenticated;
do $$ begin begin
 perform public.delete_feeding_tray_observation('a1300000-0000-0000-0000-000000000001','a1800000-0000-0000-0000-000000000001',(select updated_at from public.pond_tray_checks where feed_number=1));
 raise exception 'FAILED: previous crop observation deleted';
 exception when sqlstate '22023' then null;end;end $$;
rollback;
