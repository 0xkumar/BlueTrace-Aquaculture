\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('c8100000-0000-4000-8000-000000000001','+919710000081','{"full_name":"Price admin"}'),
('c8100000-0000-4000-8000-000000000002','+919710000082','{"full_name":"Price farmer"}'),
('c8100000-0000-4000-8000-000000000003','+919710000083','{"full_name":"Price technician"}'),
('c8100000-0000-4000-8000-000000000004','+919710000084','{"full_name":"Suspended price admin"}');
update public.profiles set user_type='ADMIN' where id in ('c8100000-0000-4000-8000-000000000001','c8100000-0000-4000-8000-000000000004');
update public.profiles set user_type='TECHNICIAN' where id='c8100000-0000-4000-8000-000000000003';
update public.profiles set status='SUSPENDED' where id='c8100000-0000-4000-8000-000000000004';
insert into public.reference_shrimp_prices(id,species,count_value,price_per_kg,market_location,price_date,created_by,created_at) values
('c8200000-0000-4000-8000-000000000001','VANNAMEI',30,430,'India','2026-10-12','c8100000-0000-4000-8000-000000000001','2026-10-12T01:00:00Z'),
('c8200000-0000-4000-8000-000000000002','VANNAMEI',40,370,'India','2026-10-12','c8100000-0000-4000-8000-000000000001','2026-10-12T01:00:00Z'),
('c8200000-0000-4000-8000-000000000003','VANNAMEI',50,320,'India','2026-10-12','c8100000-0000-4000-8000-000000000001','2026-10-12T01:00:00Z'),
('c8200000-0000-4000-8000-000000000004','TIGER',30,660,'India','2026-10-12','c8100000-0000-4000-8000-000000000001','2026-10-12T01:00:00Z'),
('c8200000-0000-4000-8000-000000000005','VANNAMEI',30,420,'Nellore','2026-10-12','c8100000-0000-4000-8000-000000000001','2026-10-12T01:00:00Z'),
('c8200000-0000-4000-8000-000000000006','VANNAMEI',30,400,'India','2026-10-11','c8100000-0000-4000-8000-000000000001','2026-10-11T01:00:00Z');
select set_config('request.jwt.claim.sub','c8100000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$
declare original jsonb; saved jsonb; next_rows jsonb; current_rows jsonb;
begin
  select jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg)) into original
  from public.reference_shrimp_prices where species='VANNAMEI' and price_date='2026-10-12' and market_location='India';
  next_rows='[{"id":"c8200000-0000-4000-8000-000000000001","count_value":40,"price_per_kg":450.50},{"id":"c8200000-0000-4000-8000-000000000002","count_value":30,"price_per_kg":380},{"id":null,"count_value":60,"price_per_kg":285}]';
  saved=public.save_reference_price_batch('VANNAMEI','2026-10-12','India',original,next_rows);
  perform pg_temp.assert_true(jsonb_array_length(saved)=3,'Add, edit and remove happen in one save');
  perform pg_temp.assert_true((saved->0->>'count_value')::numeric=30,'Returned rows sort by count');
  perform pg_temp.assert_true((select count_value=40 and price_per_kg=450.50 and created_at='2026-10-12T01:00:00Z'::timestamptz and created_by='c8100000-0000-4000-8000-000000000001' from public.reference_shrimp_prices where id='c8200000-0000-4000-8000-000000000001'),'Count swap succeeds and preserves row identity and author metadata');
  perform pg_temp.assert_true(not exists(select 1 from public.reference_shrimp_prices where id='c8200000-0000-4000-8000-000000000003'),'Removed row is deleted');
  perform pg_temp.assert_true((select price_per_kg=660 from public.reference_shrimp_prices where id='c8200000-0000-4000-8000-000000000004'),'Other species is unchanged');
  perform pg_temp.assert_true((select price_per_kg=420 from public.reference_shrimp_prices where id='c8200000-0000-4000-8000-000000000005'),'Other market is unchanged');
  perform pg_temp.assert_true((select price_per_kg=400 from public.reference_shrimp_prices where id='c8200000-0000-4000-8000-000000000006'),'Previous date is unchanged');
  begin
    perform public.save_reference_price_batch('VANNAMEI','2026-10-12','India',original,next_rows);
    raise exception 'FAILED: Stale list overwrote new prices';
  exception when serialization_failure then null; end;
  begin
    perform public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,'[{"id":null,"count_value":30,"price_per_kg":100},{"id":null,"count_value":30,"price_per_kg":200}]');
    raise exception 'FAILED: Duplicate counts saved';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,'[{"id":null,"count_value":30,"price_per_kg":-1}]');
    raise exception 'FAILED: Negative price saved';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,'[{"id":null,"count_value":30,"price_per_kg":1.001}]');
    raise exception 'FAILED: Overprecision price saved';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,'[{"id":"c8200000-0000-4000-8000-000000000004","count_value":30,"price_per_kg":100}]');
    raise exception 'FAILED: Foreign row ID accepted';
  exception when invalid_parameter_value then null; end;
  select jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg) order by count_value,id) into current_rows
  from public.reference_shrimp_prices where species='VANNAMEI' and price_date='2026-10-12' and market_location='India';
  perform pg_temp.assert_true(saved=current_rows,'Failed batch attempts leave every row intact');
  perform pg_temp.assert_true(public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,saved)=saved,'Saving unchanged rows preserves IDs');
  perform pg_temp.assert_true(public.save_reference_price_batch('VANNAMEI','2026-10-12','India',saved,'[]')='[]','Empty final list removes all selected counts');
  saved=public.save_reference_price_batch('VANNAMEI','2026-10-13',null,'[]','[{"id":null,"count_value":25.50,"price_per_kg":0}]');
  perform pg_temp.assert_true((saved->0->>'count_value')::numeric=25.50 and (saved->0->>'price_per_kg')::numeric=0,'New date accepts decimal counts, zero prices and legacy null market');
end $$;
-- Existing authenticated readers can see the published changes but cannot edit.
select set_config('request.jwt.claim.sub','c8100000-0000-4000-8000-000000000002',true);
select pg_temp.assert_true((select count(*)=1 from public.reference_shrimp_prices where price_date='2026-10-13'),'Farmer reads published prices');
do $$
begin
  begin perform public.save_reference_price_batch('VANNAMEI','2026-10-13',null,'[]','[]'); raise exception 'FAILED: Farmer wrote prices'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','c8100000-0000-4000-8000-000000000003',true);
do $$ begin
  begin perform public.save_reference_price_batch('VANNAMEI','2026-10-13',null,'[]','[]'); raise exception 'FAILED: Technician wrote prices'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','c8100000-0000-4000-8000-000000000004',true);
do $$ begin
  begin perform public.save_reference_price_batch('VANNAMEI','2026-10-13',null,'[]','[]'); raise exception 'FAILED: Suspended admin wrote prices'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform public.save_reference_price_batch('VANNAMEI','2026-10-13',null,'[]','[]'); raise exception 'FAILED: Anonymous caller wrote prices'; exception when insufficient_privilege then null; end;
end $$;
rollback;
