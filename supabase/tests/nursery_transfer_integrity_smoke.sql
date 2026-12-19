\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_nursery(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.make_pond(label text) returns uuid language plpgsql as $$
begin return public.create_pond_with_initial_costs(jsonb_build_object(
 'farm_id','dd020000-0000-0000-0000-000000000001','name',label,
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null); end $$;
create function pg_temp.make_source(label text,opening numeric default 0,stock bigint default 500000) returns uuid language plpgsql as $$
declare p uuid; begin p:=pg_temp.make_pond(label);
 perform public.start_pond_crop(p,gen_random_uuid(),stock,current_date-25,date_trunc('month',current_date)::date,
 3,'Original hatchery','VANNAMEI',opening,false,'Audit crop'); return p; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('dd010000-0000-0000-0000-000000000001','+919700009902','{"full_name":"Nursery integrity owner"}'),
 ('dd010000-0000-0000-0000-000000000002','+919700009903','{"full_name":"Other nursery owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('dd020000-0000-0000-0000-000000000001','Nursery integrity farm','dd010000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','dd010000-0000-0000-0000-000000000001',true);
set local role authenticated;

select pg_temp.make_source('Opening feed source',1000) feed_source \gset
select pg_temp.make_pond('Opening feed destination') feed_target \gset
update public.ponds set map_boundary_geojson='{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb where id=:'feed_target';
select public.add_inventory_purchase(gen_random_uuid(),'dd020000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.save_pond_record_entries(:'feed_source',true,jsonb_build_array(jsonb_build_object(
 'id',gen_random_uuid(),'date',current_date,'session',1,'name','Avanti Feed 2','quantity',100,'inventory_product_id',:'feed_item')));
select public.preview_nursery_shift(:'feed_source',:'feed_target',100000,current_date) feed_quote \gset
select pg_temp.check_nursery((:'feed_quote'::jsonb->>'inherited_feed_kg')::numeric=220,'Opening and daily feed inherited exactly once');
select pg_temp.check_nursery((:'feed_quote'::jsonb->>'doc_on_shift_date')::integer=25 and
 (:'feed_quote'::jsonb->>'doc_next_day')::integer=26,'Tomorrow is DOC plus one');
select count(*) before_pond_count from public.ponds \gset
select gen_random_uuid() feed_request \gset
select public.shift_nursery_crop_with_measurements(:'feed_request',:'feed_source',:'feed_target',100000,current_date,250,2.5,'g') feed_destination \gset
select pg_temp.check_nursery(:'feed_destination'::uuid=:'feed_target'::uuid and
 (select count(*) from public.ponds)=:'before_pond_count'::integer,'Existing physical pond identity and count preserved');
select pg_temp.check_nursery((select map_boundary_geojson is not null and pin_latitude is not null and total_stocked_pl=100000
 from public.ponds where id=:'feed_target'),'Destination outline and pin survive');
select pg_temp.check_nursery((select c.check_tray_count=3 and c.hatchery_name='Original hatchery' and c.crop_name='Audit crop'
 and c.batch_month=date_trunc('month',current_date)::date from public.pond_crop_cycles c
 join public.pond_nursery_transfers t on t.destination_crop_id=c.id where t.id=:'feed_request'),'New crop metadata is complete');

-- Two siblings and a grandchild must all follow one expense correction.
select pg_temp.make_source('Expense source') expense_source \gset
select pg_temp.make_pond('Expense destination B') expense_target \gset
select pg_temp.make_pond('Expense destination C') expense_child \gset
select pg_temp.make_pond('Expense sibling') expense_sibling \gset
select id expense_crop from public.pond_crop_cycles where pond_id=:'expense_source' and closed_at is null \gset
select gen_random_uuid() expense_entry,gen_random_uuid() expense_transfer,gen_random_uuid() child_transfer,gen_random_uuid() sibling_transfer \gset
select public.save_other_expense_inputs(:'expense_source',:'expense_crop',current_date-3,
 jsonb_build_array(jsonb_build_object('id',:'expense_entry','type','Electricity','amount',100)));
select public.shift_nursery_crop_with_measurements(:'expense_transfer',:'expense_source',:'expense_target',100000,current_date-2,250,2.5,'g');
select public.shift_nursery_crop_with_measurements(:'child_transfer',:'expense_target',:'expense_child',50000,current_date-1,125,2.5,'g');
select public.shift_nursery_crop_with_measurements(:'sibling_transfer',:'expense_source',:'expense_sibling',100000,current_date-1,250,2.5,'g');
select public.save_other_expense_inputs(:'expense_source',:'expense_crop',current_date-3,
 jsonb_build_array(jsonb_build_object('id',:'expense_entry','type','Electricity','amount',200,
 'revision',(select updated_at from public.manual_expenses where id=:'expense_entry'))));
select pg_temp.check_nursery((select other_cost_rupees=40 from public.pond_nursery_transfer_allocations where transfer_id=:'expense_transfer') and
 (select other_cost_rupees=20 from public.pond_nursery_transfer_allocations where transfer_id=:'child_transfer') and
 (select other_cost_rupees=40 from public.pond_nursery_transfer_allocations where transfer_id=:'sibling_transfer'),'Expense edit reaches siblings and grandchildren');
select pg_temp.check_nursery((select sum(v.total_expenditure)=200 from unnest(array[:'expense_source'::uuid,:'expense_target'::uuid,:'expense_child'::uuid,:'expense_sibling'::uuid]) p
 cross join lateral public.get_pond_cycle_financials(p) v),'Farm expenditure conserved after cascade');

-- Force a descendant failure: the root expense and every allocation roll back.
reset role;
create function pg_temp.reject_child_cost() returns trigger language plpgsql as $$
begin if current_setting('nursery.test_reject_child',true)='yes' and new.other_cost_rupees=30 then
 raise exception 'Injected downstream failure' using errcode='22023'; end if; return new; end $$;
create trigger test_reject_child_cost before update on public.pond_nursery_transfer_allocations
 for each row execute function pg_temp.reject_child_cost();
set local role authenticated;
select set_config('nursery.test_reject_child','yes',true);
select set_config('nursery.test_source',:'expense_source',true),set_config('nursery.test_crop',:'expense_crop',true),set_config('nursery.test_expense',:'expense_entry',true);
do $$ begin
 begin
  perform public.save_other_expense_inputs(current_setting('nursery.test_source')::uuid,current_setting('nursery.test_crop')::uuid,current_date-3,
   jsonb_build_array(jsonb_build_object('id',current_setting('nursery.test_expense'),'type','Electricity','amount',300,
    'revision',(select updated_at from public.manual_expenses where id=current_setting('nursery.test_expense')::uuid))));
  raise exception 'FAILED: downstream failure did not roll back';
 exception when sqlstate '22023' then if sqlerrm<>'Injected downstream failure' then raise; end if; end;
end $$;
select set_config('nursery.test_reject_child','no',true);
select pg_temp.check_nursery((select amount=200 from public.manual_expenses where id=:'expense_entry') and
 (select other_cost_rupees=40 from public.pond_nursery_transfer_allocations where transfer_id=:'expense_transfer') and
 (select other_cost_rupees=20 from public.pond_nursery_transfer_allocations where transfer_id=:'child_transfer'),'Expense and descendant allocations roll back together');
select public.save_other_expense_inputs(:'expense_source',:'expense_crop',current_date,
 jsonb_build_array(jsonb_build_object('id',:'expense_entry','type','Electricity','amount',200,
 'revision',(select updated_at from public.manual_expenses where id=:'expense_entry'))));
select pg_temp.check_nursery((select bool_and(other_cost_rupees=0) from public.pond_nursery_transfer_allocations
 where transfer_id in (:'expense_transfer'::uuid,:'child_transfer'::uuid,:'sibling_transfer'::uuid)),'Moving expense after transfers clears historical shares');
select public.delete_other_expense_input(:'expense_source',:'expense_crop',:'expense_entry',
 (select updated_at from public.manual_expenses where id=:'expense_entry'));
select pg_temp.check_nursery((select bool_and(v.total_expenditure=0) from unnest(array[:'expense_source'::uuid,:'expense_target'::uuid,:'expense_child'::uuid,:'expense_sibling'::uuid]) p
 cross join lateral public.get_pond_cycle_financials(p) v),'Deleting expense leaves no negative source or stranded destination costs');

-- Reusing a pond from an earlier generation does not form a crop ancestry cycle.
select public.close_pond_cycle(:'expense_source');
select public.shift_nursery_crop_with_measurements(gen_random_uuid(),:'expense_target',:'expense_source',10000,current_date,25,2.5,'g') returned_pond \gset
select pg_temp.check_nursery(:'returned_pond'::uuid=:'expense_source'::uuid and
 (select count(*)=2 from public.pond_crop_cycles where pond_id=:'expense_source'),'Return transfer preserves old crop on permanent pond');

select pg_temp.make_source('Retry source') retry_source \gset
select pg_temp.make_pond('Retry target') retry_target \gset
select gen_random_uuid() retry_request \gset
select public.shift_nursery_crop_with_measurements(:'retry_request',:'retry_source',:'retry_target',300000,current_date,750,2.5,'g');
select pg_temp.check_nursery(public.shift_nursery_crop_with_measurements(:'retry_request',:'retry_source',:'retry_target',300000,current_date,750,2.5,'g')=:'retry_target'::uuid,'Committed retry returns original destination');

select pg_temp.make_source('Tiny share source',0,1000000000) tiny_source \gset
select pg_temp.make_pond('Tiny share destination') tiny_target \gset
select set_config('nursery.test_source',:'tiny_source',true),set_config('nursery.test_target',:'tiny_target',true);
do $$ begin
 begin perform public.preview_nursery_shift(current_setting('nursery.test_source')::uuid,current_setting('nursery.test_target')::uuid,1,current_date);
  raise exception 'FAILED: tiny preview accepted'; exception when sqlstate '22023' then
  if sqlerrm<>'Transfer Quantity is Too small' then raise; end if; end;
 begin perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),current_setting('nursery.test_source')::uuid,current_setting('nursery.test_target')::uuid,1,current_date,0.001,1,'g');
  raise exception 'FAILED: tiny save accepted'; exception when sqlstate '22023' then
  if sqlerrm<>'Transfer Quantity is Too small' then raise; end if; end;
end $$;
select pg_temp.check_nursery((public.preview_nursery_shift(:'tiny_source',:'tiny_target',5,current_date)->>'share_percent')::numeric>0,'Exact positive rounding boundary remains valid');
select public.shift_nursery_crop_with_measurements(gen_random_uuid(),:'tiny_source',:'tiny_target',999999999,current_date,999999.999,1,'g');
select pg_temp.check_nursery((select total_stocked_pl=999999999 from public.ponds where id=:'tiny_target'),'Large valid share does not round to 100 percent');

select set_config('request.jwt.claim.sub','dd010000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.reconcile_nursery_crop(current_setting('nursery.test_crop')::uuid);
  raise exception 'FAILED: private helper exposed'; exception when insufficient_privilege then null; end;
 begin perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),current_setting('nursery.test_source')::uuid,current_setting('nursery.test_target')::uuid,5,current_date,0.005,1,'g');
  raise exception 'FAILED: foreign owner transfer accepted'; exception when insufficient_privilege then null; end;
end $$;
rollback;
