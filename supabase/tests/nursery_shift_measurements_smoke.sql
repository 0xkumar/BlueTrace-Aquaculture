\set ON_ERROR_STOP on
begin;
create function pg_temp.check_shift(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into public.ponds(id,farm_id,name,species,created_by,status,check_tray_count,boundary_geojson)
select ('d6300000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'af200000-0000-0000-0000-000000000001','Measured pond '||n,'VANNAMEI','af100000-0000-0000-0000-000000000001','CLOSED',2,'{"type":"Polygon","coordinates":[[[81.1,16],[81.101,16],[81.101,16.001],[81.1,16]]]}'::jsonb from generate_series(1,6) n;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.start_pond_cycle('d6300000-0000-0000-0000-000000000001','d6400000-0000-0000-0000-000000000001',500000,current_date-25,date_trunc('month',current_date)::date,2,'Measured hatchery','VANNAMEI',0,false);
select public.start_pond_cycle('d6300000-0000-0000-0000-000000000004','d6400000-0000-0000-0000-000000000004',100000,current_date-10,date_trunc('month',current_date)::date,2,'Measured hatchery','VANNAMEI',0,false);
insert into public.manual_expenses(pond_id,expense_date,category,description,amount,entered_by) values
 ('d6300000-0000-0000-0000-000000000001',current_date-25,'PL purchase','Source PL',1000,auth.uid()),
 ('d6300000-0000-0000-0000-000000000001',current_date-25,'Transportation','Source transportation',200,auth.uid());
select public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000002',10000,current_date,25,2.5,'g') as shifted_destination \gset
select pg_temp.check_shift((select shifted_weight_kg=25 and shrimp_size_value=2.5 and shrimp_size_unit='g' and pl_shifted=10000 from public.pond_nursery_transfers where id='d6500000-0000-0000-0000-000000000001'),'Weight, grams and stock preserved');
select pg_temp.check_shift(public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000002',10000,current_date,25,2.5,'g')=:'shifted_destination'::uuid,'Retry returns same destination');
do $$ begin
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000002',10000,current_date,50,5,'g');raise exception 'FAILED: Retry changed biomass';exception when sqlstate '22023' then null;end;
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000004',10000,current_date,25,2.5,'g');raise exception 'FAILED: Running destination replaced';exception when sqlstate '22023' then null;end;
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001',null,10000,current_date,25,2.5,'g');raise exception 'FAILED: New pond accepted';exception when sqlstate '22023' then null;end;
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000003',999,current_date,25,2.5,'g');raise exception 'FAILED: Mismatched total accepted';exception when sqlstate '22023' then null;end;
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000003',10000,current_date,'NaN'::numeric,2.5,'g');raise exception 'FAILED: Nonfinite weight accepted';exception when sqlstate '22023' then null;end;
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000003',10000,current_date,25.0001,2.5,'g');raise exception 'FAILED: Excess precision accepted';exception when sqlstate '22023' then null;end;
end $$;
select public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000002','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000003',10000,current_date,25,400,'count');
select pg_temp.check_shift((select pl_shifted=10000 and shrimp_size_unit='count' and shifted_weight_kg=25 from public.pond_nursery_transfers where id='d6500000-0000-0000-0000-000000000002'),'Count per kg equivalent');
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('d6300000-0000-0000-0000-000000000001','d6400000-0000-0000-0000-000000000001');
 perform pg_temp.check_shift(jsonb_array_length(h->'transfers')=2,'Source cycle retains both transfers');
 perform pg_temp.check_shift((h->'transfers'->0->>'cost_carried_rupees')::numeric=24,'Owner sees correct carried cost');
 perform pg_temp.check_shift((h->'transfers'->0->>'crop_started_on')::date=current_date-25,'DOC source origin retained');
 perform pg_temp.check_shift((h->'financials'->>'seed_and_transport_transfer_rupees')::numeric=-48,'Signed transferred cost once');
end $$;
-- Exact decimal half cases must agree with the mobile calculation.
select public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000003','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000005',15,current_date,0.145,100,'count');
select public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000004','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000006',2503,current_date,1.001,0.4,'g');
select pg_temp.check_shift((select pl_shifted=15 and shifted_weight_kg=0.145 from public.pond_nursery_transfers where id='d6500000-0000-0000-0000-000000000003') and (select pl_shifted=2503 and shifted_weight_kg=1.001 from public.pond_nursery_transfers where id='d6500000-0000-0000-0000-000000000004'),'Decimal midpoint rounding saves consistently in grams and count');
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('d6300000-0000-0000-0000-000000000001','d6400000-0000-0000-0000-000000000001');
 perform pg_temp.check_shift(not(h->'transfers'->0 ? 'cost_carried_rupees') and h->'financials'='null'::jsonb,'Member cannot see money');
 perform pg_temp.check_shift((h->'transfers'->0->>'shifted_weight_kg')::numeric=25,'Member can see operational weight');
 begin perform public.shift_nursery_crop_with_measurements('d6500000-0000-0000-0000-000000000009','d6300000-0000-0000-0000-000000000001','d6300000-0000-0000-0000-000000000003',10000,current_date,25,400,'count');raise exception 'FAILED: Member shifted crop';exception when insufficient_privilege then null;end;
end $$;
rollback;
