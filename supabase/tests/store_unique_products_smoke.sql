\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare product uuid; repeated uuid; receipt uuid:=gen_random_uuid(); variant record; begin
 product:=public.add_store_purchase(receipt,'ca200000-0000-0000-0000-000000000001',
  'Chemicals','  Aqua   Boost ',null,null,10,'kg',0.5,'bottles',200,null,current_date);
 repeated:=public.add_store_purchase(receipt,'ca200000-0000-0000-0000-000000000001',
  'Chemicals','  Aqua   Boost ',null,null,10,'kg',0.5,'bottles',200,null,current_date);
 perform pg_temp.check_it(product=repeated,'request retry stable');
 repeated:=public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Chemicals',E'aQUA\tboost',null,null,5,'kg',0.5,'bottles',150,null,current_date);
 perform pg_temp.check_it(product=repeated,'spacing and case reuse one product');
 for variant in select * from (values
  ('Minerals','kg',0.5,'bottles'),('Chemicals','kg',1.0,'bottles'),
  ('Chemicals','kg',0.5,'packets'),('Chemicals','L',0.5,'bottles')) v(category,unit,weight,package) loop
  begin
   perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
    variant.category,'Aqua Boost',null,null,2,variant.unit,variant.weight,variant.package,100,null,current_date);
   raise exception 'FAILED: different product definition accepted';
  exception when sqlstate '22023' then
   if sqlerrm not like 'This product already exists%' then raise; end if;
  end;
 end loop;
 repeated:=public.add_inventory_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Chemicals',E'AQUA  \t BOOST',null,null,5,'kg',0.5,'bottles',100);
 perform pg_temp.check_it(product=repeated,'legacy purchase API also normalizes names');
 begin
  perform public.add_inventory_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
   'Other','Aqua Boost',null,null,5,'kg',1,'bottles',100);
  raise exception 'FAILED: legacy API created another category';
 exception when sqlstate '22023' then null; end;
 perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000002',
  'Minerals','Aqua Boost',null,null,2,'kg',1,'bags',100,null,current_date);
 perform public.edit_inventory_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',receipt,
  8,'kg',300,current_date,0,null);
 perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where id=receipt and quantity=8 and total_cost=300),'date quantity price edit succeeds');
 perform public.delete_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',receipt,'purchase',1);
 perform pg_temp.check_it(not exists(select 1 from public.inventory_receipts where id=receipt),'unused receipt deletion retained');
 -- Different companies/codes remain distinct; case aliases reuse saved Feed.
 perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Feed','Avanthi','Avanthi',1,2,'bags',25,'bags',1200,'1',current_date);
 perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Feed','CP','CP',1,2,'bags',20,'bags',1100,'1',current_date);
 perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Feed','CP','CP',null,2,'bags',12.5,'bags',700,'9-Special',current_date);
 perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
  'Feed','cp','cp',null,2,'bags',12.5,'bags',800,'9-special',current_date);
 begin
  perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
   'Feed','CP','CP',null,2,'bags',20,'bags',800,'9-special',current_date);
  raise exception 'FAILED: Feed bag size changed';
 exception when sqlstate '22023' then null; end;
end $$;
reset role;
do $$ begin
 begin
  update public.inventory_products set package_weight=3 where name='XYZ';
  raise exception 'FAILED: fixed product metadata changed';
 exception when sqlstate '22023' then null; end;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
   'Other','Foreign add',null,null,1,'kg',null,null,100,null,current_date);
  raise exception 'FAILED: foreign account added stock';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
