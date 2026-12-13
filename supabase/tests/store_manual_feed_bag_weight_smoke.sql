\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('bc100000-0000-0000-0000-000000000001','+919700002401','{"full_name":"Manual bag owner"}'),
 ('bc100000-0000-0000-0000-000000000002','+919700002402','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('bc200000-0000-0000-0000-000000000001','Manual bag farm','bc100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','bc100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare w numeric; product uuid; request uuid; invalid numeric; begin
 foreach w in array array[0.001,0.5,12.5,17.125,30]::numeric[] loop
  request:=gen_random_uuid();
  product:=public.add_store_purchase(request,'bc200000-0000-0000-0000-000000000001','Feed',
   'CP','CP',null,8,'bags',w,'bags',100,'9-Manual',current_date);
  perform public.add_store_purchase(request,'bc200000-0000-0000-0000-000000000001','Feed',
   'CP','CP',null,8,'bags',w,'bags',100,'9-Manual',current_date);
  perform pg_temp.check_it(exists(select 1 from public.inventory_products where id=product
   and package_weight=w and package_unit='bags' and unit='kg'),'Custom weight and bag identity');
  perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where id=request
   and quantity=8*w and remaining=8*w and total_cost=800),'Exact kg conversion and per-bag cost');
  perform pg_temp.check_it((select count(*)=1 from public.inventory_receipts where id=request),'Retry does not duplicate receipt');
 end loop;
 request:=gen_random_uuid();
 product:=public.add_store_purchase(request,'bc200000-0000-0000-0000-000000000001','Feed',
  'CP','CP',null,50,'kg',12.5,'bags',100,'9-Manual',current_date);
 perform pg_temp.check_it(exists(select 1 from public.inventory_receipts where id=request
  and quantity=50 and total_cost=400),'Legacy kg input retains per-bag price conversion');
 perform public.edit_inventory_purchase(gen_random_uuid(),'bc200000-0000-0000-0000-000000000001',request,
  50,'kg',null,current_date,0,
  jsonb_build_object('category','Feed','brand','CP','feed_code','9-Manual','package_weight',17.25));
 perform pg_temp.check_it(exists(select 1 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
  where r.id=request and r.quantity=50 and r.total_cost=400 and p.package_weight=17.25),'Custom weight correction retains receipt and base-unit cost');
 foreach invalid in array array[0,-1,12.3456,1000000000,'NaN'::numeric,'Infinity'::numeric] loop
  begin
   perform public.add_store_purchase(gen_random_uuid(),'bc200000-0000-0000-0000-000000000001','Feed',
    'CP','CP',null,8,'bags',invalid,'bags',100,'9-Manual',current_date);
   raise exception 'FAILED: invalid weight accepted';
  exception when others then if sqlerrm like 'FAILED:%' then raise; end if; end;
 end loop;
 begin
  perform public.add_store_purchase(gen_random_uuid(),'bc200000-0000-0000-0000-000000000001','Feed',
   'CP','CP',null,1.111,'bags',12.125,'bags',100,'9-Manual',current_date);
  raise exception 'FAILED: converted stock silently rounded';
 exception when others then if sqlerrm like 'FAILED:%' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','bc100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.add_store_purchase(gen_random_uuid(),'bc200000-0000-0000-0000-000000000001','Feed',
   'CP','CP',null,8,'bags',12.5,'bags',100,'9-Manual',current_date);
  raise exception 'FAILED: another owner added Feed';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
