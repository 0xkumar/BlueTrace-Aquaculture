\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ba100000-0000-0000-0000-000000000001','+919700002301','{"full_name":"Package owner"}'),
 ('ba100000-0000-0000-0000-000000000002','+919700002302','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ba200000-0000-0000-0000-000000000001','Package farm','ba100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ba100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare category text; stock_unit text; package text; product uuid; request uuid; edited jsonb; begin
 foreach category in array array['Probiotics','Minerals','Chemicals','Supplements'] loop
  foreach stock_unit in array array['kg','L'] loop
   foreach package in array array['bottles','buckets','boxes','packets','bags','drums','cans','Sachet'] loop
    request:=gen_random_uuid();
    product:=public.add_store_purchase(request,'ba200000-0000-0000-0000-000000000001',category,
      'Shared package product',null,null,10,stock_unit,0.5,package,2000,null,current_date);
    perform public.add_store_purchase(request,'ba200000-0000-0000-0000-000000000001',category,
      'Shared package product',null,null,10,stock_unit,0.5,package,2000,null,current_date);
    perform pg_temp.check_it((select unit=stock_unit and package_weight=0.5 and package_unit=package
      from public.inventory_products where id=product),'Package metadata and exact stock unit');
    perform pg_temp.check_it((select count(*)=1 from public.inventory_receipts where id=request),'Idempotent purchase');
    perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where id=request
      and quantity=10 and remaining=10 and total_cost=2000),'No second weight conversion; exact total');
    perform public.edit_inventory_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001',request,
      20,stock_unit,null,current_date,0);
    perform pg_temp.check_it((select quantity=20 and total_cost=4000 from public.inventory_receipts where id=request),
      'Quantity edit preserves original base-unit rate');
    edited:=jsonb_build_object('category',category,'name','Corrected package product','package_weight',0.5,'package_unit',package);
    perform public.edit_inventory_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001',request,
      20,stock_unit,null,current_date,1,edited);
    perform pg_temp.check_it(exists(select 1 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
      where r.id=request and p.unit=stock_unit and p.package_weight=0.5 and p.package_unit=package),'Product corrections retain package and kg/L');
   end loop;
  end loop;
 end loop;
 product:=public.add_store_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001','Feed',
   'Avanti', 'Avanti',null,1000,'kg',25,'bags',1550,'9-Special',current_date);
 perform pg_temp.check_it(exists(select 1 from public.inventory_products where id=product and brand='Avanti'
   and feed_code='9-Special' and feed_number is null),'Listed brand accepts manual Feed number');
 perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where product_id=product
   and quantity=1000 and total_cost=62000),'Feed Kgs retains per-bag cost contract');
 perform public.edit_inventory_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001',
   (select id from public.inventory_receipts where product_id=product limit 1),1000,'kg',null,current_date,0,
   jsonb_build_object('category','Feed','brand','CP','feed_code','My-Custom-4','package_weight',25));
 perform pg_temp.check_it(exists(select 1 from public.inventory_products where brand='CP' and feed_code='My-Custom-4'),
   'Manual Feed number also works for unused-product correction');
 -- The older APK still submits package counts and unweighted liters.
 product:=public.add_store_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001','Probiotics',
   'Legacy packets',null,null,4,'packets',0.5,'packets',800,null,current_date);
 perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where product_id=product and quantity=2 and total_cost=800),
   'Legacy package-count requests remain compatible');
 product:=public.add_store_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001','Minerals',
   'Legacy liquid',null,null,2.5,'L',null,null,300.63,null,current_date);
 perform pg_temp.check_it((select unit='L' and package_weight is null from public.inventory_products where id=product),
   'Legacy unweighted liquids remain compatible');
 begin
  perform public.add_store_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001','Chemicals',
    'Invalid package',null,null,1,'L',0.5,'Enter Manually',100,null,current_date);
  raise exception 'FAILED: manual sentinel accepted as a package';
 exception when raise_exception then if sqlerrm like 'FAILED:%' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','ba100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.add_store_purchase(gen_random_uuid(),'ba200000-0000-0000-0000-000000000001','Chemicals',
    'Unauthorized',null,null,1,'L',0.5,'bottles',100,null,current_date);
  raise exception 'FAILED: another owner added stock';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
