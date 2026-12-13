\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_history(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.check_history(jsonb_array_length(public.get_pond_cycles('af300000-0000-0000-0000-000000000001'))=10,'All ten cycles are retained');
select pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000001')->0->>'cycle_number')::integer=10,'Newest permanent number is shown first');
select pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000001')->9->>'harvest_date')::date='2023-03-31','Harvest date comes from actual harvest, not the later close date');
select pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000002')->0->>'closed_at') is null
 and (public.get_pond_cycles('af300000-0000-0000-0000-000000000002')->0->>'harvest_date')::date=current_date-2,'Partial harvest remains an open cycle');
do $$ declare h jsonb; kind text; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');
 foreach kind in array array['feeds','applications','counts','feed_days','trays','water_reports','microbiology_reports','stockings'] loop
  perform pg_temp.check_history(jsonb_array_length(h->kind)=1,'Selected crop contains only its own '||kind);
  perform pg_temp.check_history(h->kind->0->>'crop_id'='af400000-0000-0000-0000-000000000007','Stable crop identity for '||kind);
 end loop;
 perform pg_temp.check_history(jsonb_array_length(h->'harvests')=2,'Both actual and deal harvest provenance are retained');
 perform pg_temp.check_history((h->'cycle'->>'total_harvest_kg')::numeric=2 and (h->'cycle'->>'has_overlapping_harvests')::boolean,
  'Harvest summary excludes overlapping deal quantity but preserves its warning');
 perform pg_temp.check_history((h->'financials'->>'total_feed_cost_rupees')::numeric=70,'Recorded historic feed cost is used');
 perform pg_temp.check_history((h->'financials'->>'application_expenses_rupees')::numeric=14,'Recorded historic treatment cost is used');
 perform pg_temp.check_history((h->'financials'->>'seed_and_transport_rupees')::numeric=110,'Historic PL and transportation expense stays in its crop');
 perform pg_temp.check_history((h->'financials'->>'total_expenditure')::numeric=197,'Cycle expenditure excludes the other nine crops');
 perform pg_temp.check_history((h->'financials'->>'realized_harvest_revenue_rupees')::numeric=200,'Overlapping completed deal is not counted twice');
 perform pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000001')->'financials'->>'other_manual_expenses_rupees')::numeric=7,'Initial preparation expense belongs only to the first crop');
 begin
  perform public.get_pond_cycle_history('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000007');
  raise exception 'FAILED: Mismatched pond and crop accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000001')->0->>'total_feed_kg')::numeric=50,
 'Opening feed includes overlapping daily quantities only once');
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000010')->'financials'->>'total_feed_cost_rupees')::numeric=100,
 'Opening quantity overlap does not erase actual recorded cost');
select pg_temp.check_history(not (public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000010')->'financials'->>'costs_complete')::boolean,
 'Unpriced opening feed is flagged without inventing a historical cost');
-- Start a new crop using the real owner workflow; none of the saved ten crops
-- can be replaced by the new pond summary or the new stocking cost.
select public.start_pond_cycle('af300000-0000-0000-0000-000000000001',
 'af400000-0000-0000-0000-000000000011',100000,current_date,date_trunc('month',current_date)::date,2,'Current hatchery','VANNAMEI',null,false);
select public.save_pond_record_entries('af300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','af800000-0000-0000-0000-000000000001','date',current_date,'quantity',9,'session',1,'name','New cycle feed')));
select public.save_pond_record_entries('af300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','af800000-0000-0000-0000-000000000003','date',current_date,'quantity',1,'name','Unpriced treatment')));
insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,entered_by)
 values('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011',current_date,true,1,80,100,100,auth.uid());
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011')->'financials'->>'has_unpriced_feed')::boolean
 and (public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011')->'financials'->>'has_unpriced_applications')::boolean
 and (public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000009')->'financials'->>'has_unpriced_harvests')::boolean
 and not (public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011')->'financials'->>'costs_complete')::boolean,
 'Missing prices are flagged instead of presenting zero as a complete cost');
select pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000001')->0->>'cycle_number')::integer=11,'Next cycle receives number eleven');
select pg_temp.check_history(jsonb_array_length(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011')->'feeds')=1,'New feed is linked immediately at save');
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007')->'financials'->>'total_expenditure')::numeric=197,'Starting eleven does not rewrite cycle seven');
reset role;
-- Renaming a catalog item must not rewrite a completed cycle's product label.
update public.feed_products set brand='Renamed catalog brand',product_name='Renamed catalog item'
  where id='af600000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001',
 'af400000-0000-0000-0000-000000000007')->'feeds'->0->>'display_name_snapshot')='History feed 1',
 'Catalog renames preserve the saved historic feed label');
reset role;
-- A date correction must not renumber the cycle or reclassify its old rows.
update public.pond_crop_cycles set stocking_date=stocking_date+10 where id='af400000-0000-0000-0000-000000000007';
set local role authenticated;
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007')->'cycle'->>'cycle_number')::int=7
 and jsonb_array_length(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007')->'feeds')=1,'Date corrections preserve permanent number and record ownership');
reset role;
-- The two cycles on one day are intentionally a legacy/import scenario. Native
-- crop links and captured legacy record links distinguish them unambiguously.
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='af400000-0000-0000-0000-000000000011';
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,check_tray_count)
 values('af400000-0000-0000-0000-000000000012','af300000-0000-0000-0000-000000000001','VANNAMEI',current_date,2);
set local role authenticated;
select public.save_pond_record_entries('af300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','af800000-0000-0000-0000-000000000002','date',current_date,'quantity',4,'session',2,'name','Next same day cycle feed')));
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000011')->'feeds'->0->>'quantity_kg')::numeric=9
 and (public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000012')->'feeds'->0->>'quantity_kg')::numeric=4,'Same-day records stay in their own cycle');
reset role;
do $$ begin
 begin
  update public.pond_crop_cycles set cycle_number=99 where id='af400000-0000-0000-0000-000000000007';
  raise exception 'FAILED: Cycle number changed';
 exception when sqlstate '22023' then null; end;
end $$;
-- Reconciliation may complete after a newer crop has started. It retains its
-- original link and must not be blocked merely because that crop is closed.
insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg,completed_at)
 values('af700000-0000-0000-0000-000000000002',80,2,100,now());
update public.harvests set status='COMPLETED',completed_at=now() where id='af700000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.check_history(jsonb_array_length(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000008')->'harvests')=2
 and jsonb_array_length(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000012')->'harvests')=0,
 'Late harvest reconciliation remains in the original closed cycle');
reset role;
-- Stored allocation costs move with the selected nursery crop, never a pond's
-- later cycle. The allocation has no source record mutations.
insert into public.pond_nursery_transfers(id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,shift_date,pl_shifted,source_original_stocked_pl,source_remaining_pl_before,share_percent,inherited_feed_kg,source_name_snapshot,destination_name_snapshot,request_new_pond,entered_by)
 values('af900000-0000-0000-0000-000000000001','af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007','af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099',current_date-5,100,125000,125000,0.08,2,'Ten cycle pond','Partial harvest pond','{}','af100000-0000-0000-0000-000000000001');
insert into public.pond_nursery_transfer_allocations(transfer_id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,feed_cost_rupees,pl_cost_rupees,transport_cost_rupees,application_cost_rupees,other_cost_rupees)
 values('af900000-0000-0000-0000-000000000001','af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007','af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099',1,2,3,4,5);
set local role authenticated;
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007')->'financials'->>'total_expenditure')::numeric=182,'Outgoing nursery cost is subtracted only from its source crop');
select pg_temp.check_history((public.get_pond_cycle_history('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099')->'financials'->>'total_expenditure')::numeric=15,'Incoming nursery cost appears only in its destination crop');
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');
 perform pg_temp.check_history((public.get_pond_cycles('af300000-0000-0000-0000-000000000001')->2->>'total_feed_kg')::numeric=50,'Operational opening feed total is available without money permissions');
 perform pg_temp.check_history(h->'financials'='null'::jsonb and h->'can_view_financials'='false'::jsonb and h->'expenses'='[]'::jsonb,'Read-only member receives no financial summary or expenses');
 perform pg_temp.check_history(not (h->'feeds'->0 ? 'unit_price_snapshot') and not (h->'feeds'->0 ? 'cost_snapshot'),'Feed financial snapshots are redacted');
 perform pg_temp.check_history(not (h->'applications'->0 ? 'amount'),'Treatment costs are redacted');
 perform pg_temp.check_history(not (h->'harvests'->0 ? 'total_price') and not (h->'harvests'->0 ? 'price_per_kg'),'Harvest revenue is redacted');
 perform pg_temp.check_history(jsonb_array_length(h->'water_reports')=1 and jsonb_array_length(h->'transfers')=1,'Operational reports and transfers remain visible');
 begin
  perform count(*) from public.pond_cycle_record_links;
  raise exception 'FAILED: Member can edit or inspect private assignments';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_pond_cycles('af300000-0000-0000-0000-000000000001');raise exception 'FAILED: Other owner can list cycles';exception when insufficient_privilege then null;end;
 begin perform public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');raise exception 'FAILED: Other owner can read history';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.profiles set status='SUSPENDED' where id='af100000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 begin perform public.get_pond_cycles('af300000-0000-0000-0000-000000000001');raise exception 'FAILED: Inactive owner can list cycles';exception when insufficient_privilege then null;end;
end $$;
rollback;
