\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.check_overview(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('b9100000-0000-0000-0000-000000000001','+919700019101','{"full_name":"Overview owner"}'),
 ('b9100000-0000-0000-0000-000000000002','+919700019102','{"full_name":"Other owner"}'),
 ('b9100000-0000-0000-0000-000000000003','+919700019103','{"full_name":"Restricted worker"}'),
 ('b9100000-0000-0000-0000-000000000004','+919700019104','{"full_name":"Technician"}');
update public.profiles set user_type='TECHNICIAN' where id='b9100000-0000-0000-0000-000000000004';
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b9200000-0000-0000-0000-000000000001','Overview farm','b9100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name) values
 ('b9500000-0000-0000-0000-000000000001','Overview','Grower');

create function pg_temp.overview_pond(n integer,doc integer default 60,opening numeric default 100)
returns uuid language plpgsql as $$
declare pid uuid:=('b9300000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid;
begin
  perform public.create_pond_with_initial_costs(jsonb_build_object(
    'id',pid,'farm_id','b9200000-0000-0000-0000-000000000001',
    'name','Overview pond '||n,'species','VANNAMEI','area',1,'area_unit','acre',
    'depth',5,'depth_unit','feet','check_tray_count',3),null,null);
  perform public.start_pond_cycle(pid,
    ('b9400000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
    100000,current_date-doc,date_trunc('month',current_date)::date,
    3,'Overview hatchery','VANNAMEI',opening,false);
  return pid;
end $$;
create function pg_temp.overview_row(pid uuid) returns jsonb language sql as $$
  select row from jsonb_array_elements(public.get_running_farm_overview_inputs()) row
  where row->>'pond_id'=pid::text
$$;

select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000001',true);
-- Ten current crops, five above 200 and five at/below 200. The RPC returns
-- all ten operational rows so only value eligibility filters at the client.
do $$ declare n integer; pid uuid; counts numeric[]:=array[40,50,100,160,200,220,240,260,280,300]; begin
  for n in 1..10 loop
    pid:=pg_temp.overview_pond(n);
    insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
      values(pid,current_date,counts[n],auth.uid());
    insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by) values
      (pid,current_date-1,1,'b9500000-0000-0000-0000-000000000001',10,50,auth.uid()),
      (pid,current_date,1,'b9500000-0000-0000-0000-000000000001',10,50,auth.uid());
  end loop;
end $$;
set local role authenticated;
do $$ declare rows jsonb; row jsonb; m record; begin
  rows:=public.get_running_farm_overview_inputs();
  perform pg_temp.check_overview(jsonb_array_length(rows)=10,'All ten running ponds are returned');
  perform pg_temp.check_overview((select count(*)=5 from jsonb_array_elements(rows) r where (r->>'count_value')::numeric>200),
    'Five over-200 ponds remain available for biomass, feed and survival');
  perform pg_temp.check_overview((select count(*)=5 from jsonb_array_elements(rows) r where (r->>'count_value')::numeric<=200),
    'Exactly five ponds including count 200 are valuation candidates');
  perform pg_temp.check_overview((select sum((r->>'total_feed_kg')::numeric)=1100 from jsonb_array_elements(rows) r),
    'Opening feed plus current feed is counted once per crop');
  for row in select * from jsonb_array_elements(rows) loop
    select * into m from public.get_pond_operational_metrics((row->>'pond_id')::uuid);
    perform pg_temp.check_overview((row->>'biomass_kg')::numeric=m.estimated_biomass_kg
      and (row->>'estimated_population')::bigint=m.estimated_population
      and (row->>'survival_percent')::numeric=m.estimated_survival_percent,
      'Farm biology matches the authoritative Pond Insights estimate');
    perform pg_temp.check_overview((row->>'available_pl')::bigint=100000
      and (row->>'total_feed_complete')::boolean and (row->>'can_view_value')::boolean,
      'Complete feed and stock are available to the owner');
    perform pg_temp.check_overview(not (row ? 'feed_cost') and not (row ? 'price_per_kg'),
      'The operational RPC returns no financial amounts');
  end loop;
end $$;
reset role;

-- Missing biology does not suppress known feed. Missing prior feed remains
-- explicitly incomplete instead of being silently counted as zero.
select pg_temp.overview_pond(11);
select pg_temp.overview_pond(12,60,0);
set local role authenticated;
select pg_temp.check_overview((pg_temp.overview_row('b9300000-0000-0000-0000-000000000011')->>'biomass_kg') is null
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000011')->>'total_feed_kg')::numeric=100
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000011')->>'total_feed_complete')::boolean,
  'Missing count/feed estimate does not erase a complete opening-feed total');
reset role;
-- An imported legacy crop can lack a required opening balance.
update public.pond_crop_cycles set previous_feed_kg=null,previous_feed_through=null
  where id='b9400000-0000-0000-0000-000000000012';
set local role authenticated;
select pg_temp.check_overview(not (pg_temp.overview_row('b9300000-0000-0000-0000-000000000012')->>'total_feed_complete')::boolean,
  'Missing legacy opening feed is explicitly incomplete');
reset role;

-- Closed and unstocked physical ponds never enter running totals.
select pg_temp.overview_pond(13);
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='b9400000-0000-0000-0000-000000000013';
update public.ponds set status='CLOSED',closed_at=clock_timestamp() where id='b9300000-0000-0000-0000-000000000013';
select public.create_pond_with_initial_costs(jsonb_build_object('id','b9300000-0000-0000-0000-000000000014',
  'farm_id','b9200000-0000-0000-0000-000000000001','name','Unstocked overview',
  'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
set local role authenticated;
select pg_temp.check_overview(pg_temp.overview_row('b9300000-0000-0000-0000-000000000013') is null
  and pg_temp.overview_row('b9300000-0000-0000-0000-000000000014') is null,
  'Closed and unstocked ponds are excluded');
reset role;

-- A same-day close/restart must not borrow the old crop's count or feed,
-- even though both old and new rows share the same calendar start date.
select pg_temp.overview_pond(15,0,null);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
  values('b9300000-0000-0000-0000-000000000015',current_date,50,auth.uid());
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by)
  values('b9300000-0000-0000-0000-000000000015',current_date,1,'b9500000-0000-0000-0000-000000000001',90,50,auth.uid());
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='b9400000-0000-0000-0000-000000000015';
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date)
  values('b9400000-0000-0000-0000-000000000115','b9300000-0000-0000-0000-000000000015','VANNAMEI',current_date);
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by)
  values('b9300000-0000-0000-0000-000000000015',current_date,2,'b9500000-0000-0000-0000-000000000001',4,50,auth.uid());
set local role authenticated;
select pg_temp.check_overview((pg_temp.overview_row('b9300000-0000-0000-0000-000000000015')->>'crop_id')='b9400000-0000-0000-0000-000000000115'
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000015')->>'count_value') is null
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000015')->>'total_feed_kg')::numeric=4,
  'Same-day restart keeps the new cycle feed and has no inherited old count');
reset role;

-- Signed nursery feed allocations cancel between two running crops while
-- available stock, and therefore survival weighting, follows the transfer.
insert into public.pond_nursery_transfers(id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,
 shift_date,pl_shifted,source_original_stocked_pl,source_remaining_pl_before,share_percent,inherited_feed_kg,
 source_name_snapshot,destination_name_snapshot,request_new_pond,entered_by) values
 ('b9600000-0000-0000-0000-000000000001','b9300000-0000-0000-0000-000000000001','b9400000-0000-0000-0000-000000000001',
 'b9300000-0000-0000-0000-000000000002','b9400000-0000-0000-0000-000000000002',
 current_date,25000,100000,100000,25,25,'Source','Destination','{}',auth.uid());
set local role authenticated;
select pg_temp.check_overview((pg_temp.overview_row('b9300000-0000-0000-0000-000000000001')->>'total_feed_kg')::numeric=85
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000002')->>'total_feed_kg')::numeric=135
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000001')->>'available_pl')::bigint=75000,
  'Nursery feed follows allocated crops without double counting and stock is net of shifts');
reset role;
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='b9400000-0000-0000-0000-000000000001';
update public.ponds set status='CLOSED',closed_at=clock_timestamp() where id='b9300000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.check_overview(pg_temp.overview_row('b9300000-0000-0000-0000-000000000001') is null
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000002')->>'total_feed_kg')::numeric=135,
  'Closing the source excludes its residual feed and retains the running destination allocation');
reset role;

-- Retained biological estimates remain explicitly identified, while a live
-- current-cycle feed total remains independently complete.
select pg_temp.overview_pond(16);
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by)
  values('b9300000-0000-0000-0000-000000000016',current_date-7,1,'b9500000-0000-0000-0000-000000000001',10,50,auth.uid());
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
  values('b9300000-0000-0000-0000-000000000016',current_date-6,50,auth.uid());
set local role authenticated;
select pg_temp.check_overview((pg_temp.overview_row('b9300000-0000-0000-0000-000000000016')->>'has_retained_estimate')::boolean
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000016')->>'biomass_kg')::numeric>0
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000016')->>'total_feed_complete')::boolean,
  'A matching dated estimate is identified without losing the live feed total');
reset role;

-- Legacy/imported stock ledgers may completely allocate a source that still
-- has an open crop. Its known zero stock must not poison other farm totals.
select pg_temp.overview_pond(17);
insert into public.pond_nursery_transfers(id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,
 shift_date,pl_shifted,source_original_stocked_pl,source_remaining_pl_before,share_percent,inherited_feed_kg,
 source_name_snapshot,destination_name_snapshot,request_new_pond,entered_by) values
 ('b9600000-0000-0000-0000-000000000002','b9300000-0000-0000-0000-000000000017','b9400000-0000-0000-0000-000000000017',
 'b9300000-0000-0000-0000-000000000003','b9400000-0000-0000-0000-000000000003',
 current_date,50000,100000,100000,50,50,'Allocated source','Destination A','{}',auth.uid()),
 ('b9600000-0000-0000-0000-000000000003','b9300000-0000-0000-0000-000000000017','b9400000-0000-0000-0000-000000000017',
 'b9300000-0000-0000-0000-000000000004','b9400000-0000-0000-0000-000000000004',
 current_date,50000,100000,100000,50,50,'Allocated source','Destination B','{}',auth.uid());
set local role authenticated;
select pg_temp.check_overview((pg_temp.overview_row('b9300000-0000-0000-0000-000000000017')->>'available_pl')::bigint=0
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000017')->>'biomass_kg')::numeric=0
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000017')->>'estimated_population')::bigint=0
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000017')->>'survival_percent') is null,
  'An entirely allocated running source contributes known zero stock with no survival denominator');
reset role;

-- The farmer's confirmed example: 100 kg in the source, 40 kg transferred,
-- and 20 kg newly fed at destination means 120 kg while both run, then 60 kg
-- for the running destination after closing the source.
select pg_temp.overview_pond(18,60,100);
select pg_temp.overview_pond(19,60,0);
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by)
  values('b9300000-0000-0000-0000-000000000019',current_date,1,'b9500000-0000-0000-0000-000000000001',20,50,auth.uid());
insert into public.pond_nursery_transfers(id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,
 shift_date,pl_shifted,source_original_stocked_pl,source_remaining_pl_before,share_percent,inherited_feed_kg,
 source_name_snapshot,destination_name_snapshot,request_new_pond,entered_by) values
 ('b9600000-0000-0000-0000-000000000004','b9300000-0000-0000-0000-000000000018','b9400000-0000-0000-0000-000000000018',
 'b9300000-0000-0000-0000-000000000019','b9400000-0000-0000-0000-000000000019',
 current_date,40000,100000,100000,40,40,'100 kg nursery','20 kg grow-out','{}',auth.uid());
set local role authenticated;
select pg_temp.check_overview(
  (pg_temp.overview_row('b9300000-0000-0000-0000-000000000018')->>'total_feed_kg')::numeric
  +(pg_temp.overview_row('b9300000-0000-0000-0000-000000000019')->>'total_feed_kg')::numeric=120,
  '100 kg source plus 20 kg new feed remains 120 kg while both crops run');
reset role;
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='b9400000-0000-0000-0000-000000000018';
update public.ponds set status='CLOSED',closed_at=clock_timestamp() where id='b9300000-0000-0000-0000-000000000018';
set local role authenticated;
select pg_temp.check_overview(pg_temp.overview_row('b9300000-0000-0000-0000-000000000018') is null
  and (pg_temp.overview_row('b9300000-0000-0000-0000-000000000019')->>'total_feed_kg')::numeric=60,
  'Closed source contributes nothing and running destination retains 40 kg inherited plus 20 kg new');
reset role;

-- Restricted operational members see only their assigned ponds and receive
-- a false money-permission flag; strangers receive no farm data.
insert into public.farm_members(id,farm_id,user_id,role,can_view_financials,default_permission_level)
 values('b9700000-0000-0000-0000-000000000001','b9200000-0000-0000-0000-000000000001',
 'b9100000-0000-0000-0000-000000000003','WORKER',false,'READ');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
 values('b9700000-0000-0000-0000-000000000001','b9300000-0000-0000-0000-000000000002','READ');
set local role authenticated;
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000003',true);
select pg_temp.check_overview(jsonb_array_length(public.get_running_farm_overview_inputs())=1
  and not (public.get_running_farm_overview_inputs()->0->>'can_view_value')::boolean,
  'Restricted worker sees only assigned operational crop with no value permission');
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000002',true);
select pg_temp.check_overview(public.get_running_farm_overview_inputs()='[]'::jsonb,'Another owner cannot see these ponds');
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000004',true);
do $$ begin
  begin perform public.get_running_farm_overview_inputs(); raise exception 'FAILED: Technician received farm data';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform public.get_running_farm_overview_inputs(); raise exception 'FAILED: Anonymous caller received farm data';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
