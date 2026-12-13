\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('a6100000-0000-0000-0000-000000000001','+919700000161','{"full_name":"PL owner"}'),
('a6100000-0000-0000-0000-000000000002','+919700000162','{"full_name":"PL write manager"}'),
('a6100000-0000-0000-0000-000000000003','+919700000163','{"full_name":"PL read manager"}'),
('a6100000-0000-0000-0000-000000000004','+919700000164','{"full_name":"Foreign PL owner"}'),
('a6100000-0000-0000-0000-000000000005','+919700000165','{"full_name":"PL technician"}');
update public.profiles set user_type='TECHNICIAN' where id='a6100000-0000-0000-0000-000000000005';
insert into public.farms(id,name,owner_user_id) values
('a6200000-0000-0000-0000-000000000001','PL farm','a6100000-0000-0000-0000-000000000001'),
('a6200000-0000-0000-0000-000000000002','Foreign PL farm','a6100000-0000-0000-0000-000000000004');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
('a6200000-0000-0000-0000-000000000001','a6100000-0000-0000-0000-000000000002','MANAGER','WRITE'),
('a6200000-0000-0000-0000-000000000001','a6100000-0000-0000-0000-000000000003','MANAGER','READ'),
('a6200000-0000-0000-0000-000000000001','a6100000-0000-0000-0000-000000000005','MANAGER','WRITE');
create temporary table pl_untouched as select
  (select count(*) from public.seed_agreements) agreements,
  (select count(*) from public.pond_seed_stockings) stockings,
  (select count(*) from public.inventory_receipts) receipts;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000001',true);
set local role authenticated;
-- These quantity regressions also run at pre-valuation upgrade boundaries.
-- The current API's value and redaction are covered by store_pl_balance_value_smoke.sql.
select pg_temp.check_it((public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001')-'remaining_cost')=
  '{"purchased_pl":0,"bonus_pl":0,"total_pl":0}'::jsonb,'New farm has a zero PL balance');
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000001','a6200000-0000-0000-0000-000000000001',current_date-1,false,100000,10000,0.12,12500.25,1200);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000001','a6200000-0000-0000-0000-000000000001',current_date-1,false,100000,10000,0.12,12500.25,1200);
select pg_temp.check_it((public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001')-'remaining_cost')=
  '{"purchased_pl":100000,"bonus_pl":10000,"total_pl":110000}'::jsonb,'Purchase retry creates exactly one balance addition');
select pg_temp.check_it((select record_date=current_date-1 and total_pl=110000 from public.store_pl_records
  where id='a6500000-0000-0000-0000-000000000001'),'Date and total PL persisted');
-- A reused request must match every input, including manual total and transport.
do $$ declare changed jsonb; begin
  for changed in select * from jsonb_array_elements('[{"date":"1999-01-01"},{"removing":true},{"purchased":99999},{"bonus":9999},{"each":0.13},{"price":12500.26},{"transport":1201}]'::jsonb) loop
    begin
      perform public.save_store_pl_record('a6500000-0000-0000-0000-000000000001','a6200000-0000-0000-0000-000000000001',
        coalesce((changed->>'date')::date,current_date-1),coalesce((changed->>'removing')::boolean,false),
        coalesce((changed->>'purchased')::bigint,100000),coalesce((changed->>'bonus')::bigint,10000),
        coalesce((changed->>'each')::numeric,0.12),coalesce((changed->>'price')::numeric,12500.25),coalesce((changed->>'transport')::numeric,1200));
      raise exception 'FAILED: changed PL request accepted: %',changed;
    exception when sqlstate '22023' then null; end;
  end loop;
end $$;
-- Invalid counts, dates, price precision and nonfinite values never reach storage.
do $$ declare invalid jsonb; begin
  for invalid in select * from jsonb_array_elements('[{"date":"1999-12-31"},{"purchased":0,"bonus":0},{"purchased":0,"bonus":10},{"purchased":-1},{"bonus":-1},{"purchased":1000000000},{"bonus":1000000000},{"purchased":9223372036854775807},{"each":-1},{"each":0.1234567},{"each":"NaN"},{"each":"Infinity"},{"price":-1},{"price":1.001},{"price":"NaN"},{"price":10000000000},{"transport":-1},{"transport":1.001}]'::jsonb) loop
    begin
      perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',
        coalesce((invalid->>'date')::date,current_date),false,coalesce((invalid->>'purchased')::bigint,10),coalesce((invalid->>'bonus')::bigint,1),
        coalesce((invalid->>'each')::numeric,0.1),coalesce((invalid->>'price')::numeric,1),coalesce((invalid->>'transport')::numeric,0));
      raise exception 'FAILED: invalid PL input accepted: %',invalid;
    exception when sqlstate '22023' then null; end;
  end loop;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date+2,false,1,0,0,0,0);raise exception 'FAILED: future date accepted';exception when sqlstate '22023' then null;end;
  begin perform public.save_store_pl_record(null,'a6200000-0000-0000-0000-000000000001',current_date,false,1,0,0,0,0);raise exception 'FAILED: null request accepted';exception when sqlstate '22023' then null;end;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',null,false,1,0,0,0,0);raise exception 'FAILED: null date accepted';exception when sqlstate '22023' then null;end;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,null,1,0,0,0,0);raise exception 'FAILED: null mode accepted';exception when sqlstate '22023' then null;end;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,false,1,0,null,0,0);raise exception 'FAILED: null price accepted';exception when sqlstate '22023' then null;end;
  begin update public.store_pl_records set purchased_pl=1;raise exception 'FAILED: direct update accepted';exception when insufficient_privilege then null;end;
  begin delete from public.store_pl_records;raise exception 'FAILED: direct deletion accepted';exception when insufficient_privilege then null;end;
  begin perform total_pl_price from public.store_pl_records;raise exception 'FAILED: quantity access exposed price';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000002',true);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000002','a6200000-0000-0000-0000-000000000001',current_date,false,20000,2000,0.08,1600,0);
do $$ begin
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,true,1,0,0,0,0);raise exception 'FAILED: manager removed PL';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000003',true);
select pg_temp.check_it((public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001')-'remaining_cost')=
  '{"purchased_pl":120000,"bonus_pl":12000,"total_pl":132000}'::jsonb,'Read member sees quantity balance, including manager addition');
do $$ begin
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,false,1,0,0,0,0);raise exception 'FAILED: read manager added PL';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.farm_members set default_permission_level='READ' where user_id='a6100000-0000-0000-0000-000000000002';
select pg_temp.check_it((select each_pl_price_rupees=0.12 and total_pl_price=12500.25 and transportation_charges=1200 from public.store_pl_records where id='a6500000-0000-0000-0000-000000000001'),'Canonical rupees, manual price override and separate transportation persist');
-- Trusted SQL mutations also respect the immutable ledger guard.
do $$ begin
  begin update public.store_pl_records set purchased_pl=1;raise exception 'FAILED: immutable ledger changed';exception when insufficient_privilege then null;end;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000002',true);
do $$ begin
  begin perform public.save_store_pl_record('a6500000-0000-0000-0000-000000000002','a6200000-0000-0000-0000-000000000001',current_date,false,20000,2000,0.08,1600,0);raise exception 'FAILED: revoked manager retry authorized';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000004',true);
select pg_temp.check_it((select count(id)=0 from public.store_pl_records),'Cross-farm RLS hides ledger');
do $$ begin
  begin perform public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001');raise exception 'FAILED: foreign balance exposed';exception when insufficient_privilege then null;end;
  begin perform public.save_store_pl_record('a6500000-0000-0000-0000-000000000001','a6200000-0000-0000-0000-000000000001',current_date-1,false,100000,10000,0.12,12500.25,1200);raise exception 'FAILED: foreign retry authorized';exception when insufficient_privilege then null;end;
  begin perform public.save_store_pl_record('a6500000-0000-0000-0000-000000000001','a6200000-0000-0000-0000-000000000002',current_date-1,false,100000,10000,0.12,12500.25,1200);raise exception 'FAILED: request reused across farms';exception when sqlstate '22023' then null;end;
end $$;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000005',true);
select pg_temp.check_it((select count(id)=0 from public.store_pl_records),'Technician cannot read ledger');
do $$ begin
  begin perform public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001');raise exception 'FAILED: technician balance exposed';exception when insufficient_privilege then null;end;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,false,1,0,0,0,0);raise exception 'FAILED: technician added PL';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','a6100000-0000-0000-0000-000000000001',true);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000003','a6200000-0000-0000-0000-000000000001',current_date,true,100000,10000,0,0,0);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000003','a6200000-0000-0000-0000-000000000001',current_date,true,100000,10000,0,0,0);
do $$ begin
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,true,20001,0,0,0,0);raise exception 'FAILED: purchased PL over-removal';exception when sqlstate '22023' then null;end;
  begin perform public.save_store_pl_record(gen_random_uuid(),'a6200000-0000-0000-0000-000000000001',current_date,true,0,2001,0,0,0);raise exception 'FAILED: bonus PL over-removal';exception when sqlstate '22023' then null;end;
end $$;
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000004','a6200000-0000-0000-0000-000000000001',current_date,true,0,100,0,0,0);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000005','a6200000-0000-0000-0000-000000000001',current_date,true,20000,1900,0,0,0);
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000005','a6200000-0000-0000-0000-000000000001',current_date,true,20000,1900,0,0,0);
select pg_temp.check_it((public.get_store_pl_balance('a6200000-0000-0000-0000-000000000001')-'remaining_cost')=
  '{"purchased_pl":0,"bonus_pl":0,"total_pl":0}'::jsonb,'Removal subtracts quantities; a retry succeeds even at zero balance');
select public.save_store_pl_record('a6500000-0000-0000-0000-000000000006','a6200000-0000-0000-0000-000000000001',current_date,false,1,0,0.000001,0,0);
reset role;
select pg_temp.check_it((select each_pl_price_rupees=0.000001 from public.store_pl_records where id='a6500000-0000-0000-0000-000000000006'),'Small canonical rupee price preserves six decimal places');
select pg_temp.check_it((select agreements=(select count(*) from public.seed_agreements)
  and stockings=(select count(*) from public.pond_seed_stockings)
  and receipts=(select count(*) from public.inventory_receipts) from pl_untouched),'PL Store records do not change hatchery agreements, pond stocking or regular inventory');
rollback;
