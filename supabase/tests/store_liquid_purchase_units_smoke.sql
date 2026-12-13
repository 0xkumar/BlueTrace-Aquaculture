\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('b5100000-0000-0000-0000-000000000001','+919700000151','{"full_name":"Liquid stock owner"}'),
 ('b5100000-0000-0000-0000-000000000002','+919700000152','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('b5200000-0000-0000-0000-000000000001','Liquid stock farm','b5100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','b5100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare category text; liquid uuid; dry uuid; request uuid; row jsonb; begin
 foreach category in array array['Probiotics','Minerals'] loop
   request:=gen_random_uuid();
   liquid:=public.add_store_purchase(request,'b5200000-0000-0000-0000-000000000001',category,
     'Pond balance',null,null,2.5,'L',null,null,300.63,null,current_date-1);
   perform public.add_store_purchase(request,'b5200000-0000-0000-0000-000000000001',category,
     'Pond balance',null,null,2.5,'L',null,null,300.63,null,current_date-1);
   perform pg_temp.check_it((select unit='L' and package_weight is null from public.inventory_products where id=liquid),
     'Liquid stock keeps liters without a kg conversion');
   perform pg_temp.check_it((select count(*)=1 from public.inventory_receipts where product_id=liquid),'Retry saves once');
   perform pg_temp.check_it((select quantity=2.5 and remaining=2.5 and total_cost=300.63 and previous_quantity=0 and quantity_after=2.5
     from public.inventory_receipts where id=request),'New purchase saves exact quantity, cost and before/after snapshots');
   select h into row from jsonb_array_elements(public.get_store_stock_history('b5200000-0000-0000-0000-000000000001')) h
     where h->>'id'=request::text;
   perform pg_temp.check_it(row->>'purchase_unit'='L' and (row->>'purchase_quantity')::numeric=2.5,
     'History preserves the original entered liters');
   dry:=public.add_store_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001',category,
     'Pond balance',null,null,4,'packets',0.5,'packets',800,null,current_date-1);
   perform pg_temp.check_it(dry<>liquid and (select unit='kg' from public.inventory_products where id=dry),
     'Same-name powder and liquid remain distinct stock');
   perform public.add_store_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001',category,
     'Pond balance',null,null,1.25,'L',null,null,150,null,current_date-1);
   perform pg_temp.check_it((select sum(remaining)=3.75 from public.inventory_receipts where product_id=liquid),'Restock adds liters exactly');
   perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where product_id=liquid
     and quantity=1.25 and previous_quantity=2.5 and quantity_after=3.75),'Future restocks record both balances');
   perform public.edit_inventory_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001',request,
     3,'L',null,current_date-1,0);
   perform pg_temp.check_it((select quantity=3 and remaining=3 and total_cost=360.76 and revision=1
     from public.inventory_receipts where id=request),'Liters can be corrected at the saved unit rate');
   perform public.edit_inventory_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001',request,
     3,'L',null,current_date-1,1,jsonb_build_object('category',category,'name','Corrected liquid balance'));
   perform pg_temp.check_it((select p.unit='L' and p.package_weight is null and p.name='Corrected liquid balance'
     from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where r.id=request),
     'Unused liquid product corrections retain liters');
   liquid:=public.add_store_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001',category,
     'Packaged liquid',null,null,2,'L',0.5,'bottles',100,null,current_date-1);
   perform pg_temp.check_it((select unit='L' and package_weight=0.5 and package_unit='bottles'
     from public.inventory_products where id=liquid),'Package size in liters retains liquid identity');
   perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where product_id=liquid
     and quantity=2 and remaining=2 and total_cost=100),'Liquid quantity is not multiplied by package size');
 end loop;
end $$;
select set_config('request.jwt.claim.sub','b5100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
   perform public.add_store_purchase(gen_random_uuid(),'b5200000-0000-0000-0000-000000000001','Minerals',
     'Unauthorized',null,null,1,'L',null,null,100,null,current_date-1);
   raise exception 'FAILED: Another farm owner added stock';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
