\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
insert into auth.users(id,phone,raw_user_meta_data) values ('ac010000-0000-0000-0000-000000000001','+919700009910','{"full_name":"Calculation regression"}');
insert into public.farms(id,name,owner_user_id,timezone) values ('ac020000-0000-0000-0000-000000000001','Calculation regression','ac010000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','ac010000-0000-0000-0000-000000000001',true);
set local role authenticated;
create function pg_temp.pond(label text) returns uuid language plpgsql as $$ begin return public.create_pond_with_initial_costs(jsonb_build_object('farm_id','ac020000-0000-0000-0000-000000000001','name',label,'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null); end $$;
create function pg_temp.source(label text,opening numeric,age integer default 25,pl bigint default 500000) returns uuid language plpgsql as $$ declare p uuid; begin p:=pg_temp.pond(label); perform public.start_pond_crop(p,gen_random_uuid(),pl,current_date-age,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',opening,false,'Regression'); return p; end $$;
create function pg_temp.feed(p uuid,item uuid,qty numeric,entry uuid default gen_random_uuid(),revision timestamptz default null,day date default current_date) returns jsonb language sql as $$ select public.save_pond_record_entries(p,true,jsonb_build_array(jsonb_build_object('id',entry,'date',day,'session',1,'name','Avanti Feed 2','quantity',qty,'inventory_product_id',item,'expected_revision',revision))) $$;
create function pg_temp.check(ok boolean,label text) returns void language plpgsql as $$ begin if ok is distinct from true then raise exception 'FAIL %',label; end if; end $$;
do $$
declare src uuid; dst uuid; crop uuid; target uuid; item uuid; oldcrop uuid; newcrop uuid; oldentry uuid; newentry uuid; receipt uuid;
 b jsonb; rec jsonb; metrics record; amount numeric; i integer; shift_day date:=current_date;
begin
 src:=pg_temp.source('Opening 50',50); dst:=pg_temp.pond('Recipient 10');
 select id into crop from public.pond_crop_cycles where pond_id=src and closed_at is null;
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 b:=public.get_pond_crop_feed_breakdown(src);
 perform pg_temp.check((b->>'actual_feed_kg')::numeric=50 and (b->>'total_kg')::numeric=40,'opening counted exactly once, outgoing subtracted');
 perform pg_temp.check((public.get_pond_crop_feed_breakdown(dst)->>'total_kg')::numeric=10,'destination inherits feed');
 perform pg_temp.check((public.get_pond_cycle_history(src,crop)->'cycle'->>'total_feed_kg')::numeric=40,'archive equals current balance');
 select * into metrics from public.get_pond_operational_metrics(src);
 perform pg_temp.check(abs(metrics.fcr-40/metrics.estimated_biomass_kg)<0.000000001,'FCR uses net feed');

 src:=pg_temp.source('Rounding source',.003);
 select id into crop from public.pond_crop_cycles where pond_id=src and closed_at is null;
 perform public.save_other_expense_inputs(src,crop,current_date,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Electricity','amount',.03)));
 for i in 1..4 loop
  target:=pg_temp.pond('Rounded recipient '||i);
  rec:=public.preview_nursery_shift(src,target,100000,current_date);
  perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,target,100000,current_date,250,2.5,'g');
  perform pg_temp.check((rec->>'inherited_feed_kg')::numeric=(select inherited_feed_kg from public.pond_nursery_transfers where destination_pond_id=target),'preview agrees with conserved save');
 end loop;
 perform pg_temp.check((select sum(inherited_feed_kg)=.002 from public.pond_nursery_transfers where source_crop_id=crop),'three grams are conserved');
 perform pg_temp.check((select sum(other_cost_rupees)=.02 from public.pond_nursery_transfer_allocations where source_crop_id=crop),'three paise are conserved');
 perform pg_temp.check((public.get_pond_crop_feed_breakdown(src)->>'total_kg')::numeric=.001,'source retains a gram');
 select total_expenditure into amount from public.get_pond_cycle_financials(src);
 perform pg_temp.check(amount=.01,'source retains a paise');

 item:=public.add_inventory_purchase(gen_random_uuid(),'ac020000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,10,'bags',25,'bags',2500);
 src:=pg_temp.source('Same-day source',50,50,125000); dst:=pg_temp.pond('Biomass recipient');
 perform pg_temp.feed(src,item,48.6);
 perform public.save_sampling_observation(src,gen_random_uuid(),current_date,50,'',null);
 select * into metrics from public.get_pond_operational_metrics(src);
 perform pg_temp.check(metrics.estimated_biomass_kg=2000 and metrics.estimated_survival_percent=80,'baseline estimate verified');
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,25000,current_date,500,20,'g');
 for i in 1..2 loop
  select * into metrics from public.get_pond_operational_metrics(src);
  perform pg_temp.check(metrics.estimated_biomass_kg is null and metrics.estimated_survival_percent is null and metrics.fcr is null,'same-day pre-transfer feed cannot regenerate stale metrics');
  perform pg_temp.check((metrics.calculation_payload_json->>'average_body_weight_g')::numeric=20,'measured weight remains visible');
 end loop;
 -- The recipient is permitted to use feed on arrival day.
 perform pg_temp.feed(dst,item,10);
 perform public.save_sampling_observation(dst,gen_random_uuid(),current_date,50,'',null);
 select * into metrics from public.get_pond_operational_metrics(dst);
 perform pg_temp.check(metrics.estimated_biomass_kg>0,'arrival-day recipient feed remains eligible');

 -- Feed on a later day restores source estimates after a backdated shift.
 src:=pg_temp.source('Next-day source',0,50,125000); dst:=pg_temp.pond('Next-day recipient');
 perform public.save_sampling_observation(src,gen_random_uuid(),current_date,50,'',null);
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,25000,current_date-1,500,20,'g');
 perform pg_temp.feed(src,item,38.88);
 select * into metrics from public.get_pond_operational_metrics(src);
 perform pg_temp.check(metrics.estimated_biomass_kg=1600 and metrics.estimated_survival_percent=80,'next-day source feed restores estimate');

 src:=pg_temp.source('Reuse nursery',0,50,500000); dst:=pg_temp.pond('Reused physical pond');
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 select id into oldcrop from public.pond_crop_cycles where pond_id=dst and closed_at is null;
 oldentry:=gen_random_uuid(); perform pg_temp.feed(dst,item,12,oldentry);
 insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by) values(dst,current_date,'08:00',false,'Old details',auth.uid());
 perform public.save_sampling_observation(dst,gen_random_uuid(),current_date,50,'Old crop',null);
 perform public.close_pond_cycle(dst);
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 select id into newcrop from public.pond_crop_cycles where pond_id=dst and closed_at is null;
 select * into metrics from public.get_pond_operational_metrics(dst);
 perform pg_temp.check(metrics.latest_count_sample_id is null,'old crop count cannot leak into new crop');
 perform pg_temp.check((public.get_pond_crop_feed_breakdown(dst)->>'total_kg')::numeric=0,'new crop excludes old same-day feed');
 newentry:=gen_random_uuid(); perform pg_temp.feed(dst,item,3,newentry);
 insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by) values(dst,current_date,'09:00',false,'New details',auth.uid());
 perform pg_temp.check(jsonb_array_length(public.get_pond_cycle_history(dst,oldcrop)->'feed_days')=1,'old same-day feed details retain their crop');
 perform pg_temp.check(jsonb_array_length(public.get_pond_cycle_history(dst,newcrop)->'feed_days')=1,'new same-day feed details have a distinct crop key');
 perform public.save_sampling_observation(dst,gen_random_uuid(),current_date,100,'New crop',null);
 select feed_cost into amount from public.get_pond_cycle_financials(dst);
 perform pg_temp.check(amount=300,'current crop cost isolated');
 perform pg_temp.check((public.get_pond_cycle_history(dst,oldcrop)->'financials'->>'total_feed_cost_rupees')::numeric=1200,'closed crop cost intact');
 perform pg_temp.check((select (r->>'total_cost')::numeric=300 from jsonb_array_elements(public.get_inventory_pond_usage('ac020000-0000-0000-0000-000000000001')) r where r->>'id'=newcrop::text),'Store cost isolated');
 -- Use the revision returned by the operational row, not a client clock.
 perform pg_temp.feed(dst,item,4,newentry,(select updated_at from public.pond_feed_entries where id=newentry));
 select feed_cost into amount from public.get_pond_cycle_financials(dst);
 perform pg_temp.check(amount=400,'editing current crop resizes only current ledger');
 perform public.delete_pond_record_entry(dst,true,newentry,(select updated_at from public.pond_feed_entries where id=newentry));
 perform pg_temp.check((select quantity_kg=12 from public.pond_feed_entries where id=oldentry),'deleting current feed preserves old crop record');
 perform pg_temp.check((select count(*)=1 from public.inventory_usage where pond_id=dst and source='Feed' and quantity>0),'only old crop inventory usage remains');
 perform pg_temp.check((public.get_pond_crop_feed_breakdown(dst)->>'total_kg')::numeric=0,'current deletion returns balance to zero');
 -- Protected nursery receipt edits must remain rejected without rewriting
 -- either same-day crop or its FIFO quantity.
 src:=pg_temp.source('Reprice nursery',0); dst:=pg_temp.pond('Reprice reused pond');
 item:=public.add_inventory_purchase(gen_random_uuid(),'ac020000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',3,1,'bags',25,'bags',2500);
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 select id into oldcrop from public.pond_crop_cycles where pond_id=dst and closed_at is null;
 perform pg_temp.feed(dst,item,25);
 perform public.close_pond_cycle(dst);
 receipt:=gen_random_uuid();
 perform public.add_inventory_purchase(receipt,'ac020000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',3,1,'bags',25,'bags',2500);
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 perform pg_temp.feed(dst,item,3);
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'ac020000-0000-0000-0000-000000000001',receipt,1,'bags',3750,current_date,0);
  raise exception 'Protected nursery receipt was editable';
 exception when sqlstate '22023' then null; end;
 select feed_cost into amount from public.get_pond_cycle_financials(dst);
 perform pg_temp.check(amount=300,'protected nursery receipt retains its original price');
 perform pg_temp.check((public.get_pond_cycle_history(dst,oldcrop)->'financials'->>'total_feed_cost_rupees')::numeric=2500,'reprice preserves closed crop bill');
 -- Exercise reset with the new foreign keys and crop-specific day/sample rows.
 target:=public.reset_farm_data_completely(gen_random_uuid(),'ac020000-0000-0000-0000-000000000001','Calculation regression');
 perform pg_temp.check((public.preview_farm_reset(target)->>'ponds')::integer=0,'reset accepts crop-owned feed and count dependencies');

end $$;
rollback;
