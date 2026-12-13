\set ON_ERROR_STOP on
begin;
create function pg_temp.check_selection(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('e2b10000-0000-0000-0000-000000000001','+919700009901','{"full_name":"Selection owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('e2b20000-0000-0000-0000-000000000001','Selection farm','e2b10000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','e2b10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','e2b30000-0000-0000-0000-000000000001',
 'farm_id','e2b20000-0000-0000-0000-000000000001','name','Pond A','species','VANNAMEI',
 'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_cycle('e2b30000-0000-0000-0000-000000000001','e2b40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Hatchery','VANNAMEI',0);
select public.add_store_purchase_with_notice('e2b50000-0000-0000-0000-000000000001','e2b20000-0000-0000-0000-000000000001',
 'Minerals','XYZ',null,null,10,'kg',1,'bags',100,null,current_date);
select public.add_store_purchase_with_notice('e2b50000-0000-0000-0000-000000000002','e2b20000-0000-0000-0000-000000000001',
 'Probiotics',' xyz ',null,null,10,'kg',1,'bags',100,null,current_date) as notice \gset
select pg_temp.check_selection(:'notice'::jsonb->'conflicting_categories'='["Minerals"]'::jsonb,'Cross-category warning allows saving');
select public.add_store_purchase('e2b50000-0000-0000-0000-000000000003','e2b20000-0000-0000-0000-000000000001',
 'Minerals','XYZ',null,null,5,'kg',1,'bags',50,null,current_date);
select public.add_store_purchase('e2b50000-0000-0000-0000-000000000004','e2b20000-0000-0000-0000-000000000001',
 'Other','Never used',null,null,2,'kg',1,'bags',20,null,current_date) as deleted_product \gset
select public.delete_store_purchase(gen_random_uuid(),'e2b20000-0000-0000-0000-000000000001',
 'e2b50000-0000-0000-0000-000000000004','purchase',0);
reset role;
select pg_temp.check_selection(not public.store_product_selectable(:'deleted_product'),'Deleted unused product is forgotten');
select pg_temp.check_selection(not exists(select 1 from public.inventory_products where id=:'deleted_product'),
 'Never-used product definition is removed');
select pg_temp.check_selection((select before_value->>'name'='Never used' from public.store_activity_events
 where event_key='store_purchase_deletions:purchase:e2b50000-0000-0000-0000-000000000004'),
 'Deletion audit keeps its immutable product name after the picker definition is forgotten');
set local role authenticated;
do $$ begin
 begin
  perform public.add_store_purchase('e2b50000-0000-0000-0000-000000000004','e2b20000-0000-0000-0000-000000000001',
   'Other','Never used',null,null,2,'kg',1,'bags',20,null,current_date);
  raise exception 'FAILED: deleted request resurrected its product';
 exception when sqlstate '22023' then null; end;
end $$;
select public.add_store_purchase_with_notice('e2b50000-0000-0000-0000-000000000005','e2b20000-0000-0000-0000-000000000001',
 'Minerals','Never used',null,null,3,'kg',0.5,'packets',30,null,current_date) as fresh_notice \gset
select pg_temp.check_selection(:'fresh_notice'::jsonb->'conflicting_categories'='[]'::jsonb,'Deleted unused name causes no warning');
select public.add_store_purchase('e2b50000-0000-0000-0000-000000000006','e2b20000-0000-0000-0000-000000000001',
 'Chemicals','Expire',null,null,1,'L',1,'bottles',20,null,current_date) as empty_pack \gset
select public.add_store_purchase('e2b50000-0000-0000-0000-000000000007','e2b20000-0000-0000-0000-000000000001',
 'Chemicals','Expire',null,null,25,'L',25,'drums',200,null,current_date) as stocked_pack \gset
select public.remove_inventory_stock(gen_random_uuid(),'e2b20000-0000-0000-0000-000000000001',:'empty_pack',1,'L');
reset role;
update public.inventory_products set out_of_stock_since=now()-interval '6 months 1 day' where id=:'empty_pack';
select pg_temp.check_selection(not public.store_product_selectable(:'empty_pack'),'Old empty pack expires');
select pg_temp.check_selection(public.store_product_selectable(:'stocked_pack'),'Other pack of same name stays available');
set local role authenticated;
select public.add_store_purchase('e2b50000-0000-0000-0000-000000000008','e2b20000-0000-0000-0000-000000000001',
 'Chemicals','Expire',null,null,1,'L',1,'bottles',20,null,current_date);
select public.set_store_purchase_blocked(gen_random_uuid(),'e2b20000-0000-0000-0000-000000000001',
 'e2b50000-0000-0000-0000-000000000008',true,0);
reset role;
select pg_temp.check_selection((select out_of_stock_since is null from public.inventory_products where id=:'empty_pack'),
 'Restock resets the timer and blocked stock is not empty');
select product_id as original_product from public.inventory_receipts where id='e2b50000-0000-0000-0000-000000000001' \gset
update public.inventory_receipts set record_date=null where id='e2b50000-0000-0000-0000-000000000001';
set local role authenticated;
select public.save_inventory_treatment('e2b60000-0000-0000-0000-000000000001',
 'e2b30000-0000-0000-0000-000000000001',(now() at time zone 'Asia/Kolkata')::date,:'original_product',2);
reset role;
create temp table original_pond_record as select to_jsonb(e) value from public.pond_application_entries e
 where id='e2b60000-0000-0000-0000-000000000001';
set local role authenticated;
select public.edit_inventory_purchase('e2b70000-0000-0000-0000-000000000001','e2b20000-0000-0000-0000-000000000001',
 'e2b50000-0000-0000-0000-000000000001',10,'kg',null,(now() at time zone 'Asia/Kolkata')::date,0,'{"category":"Supplements","category_only":true}');
select public.edit_inventory_purchase('e2b70000-0000-0000-0000-000000000001','e2b20000-0000-0000-0000-000000000001',
 'e2b50000-0000-0000-0000-000000000001',10,'kg',null,(now() at time zone 'Asia/Kolkata')::date,0,'{"category":"Supplements","category_only":true}');
reset role;
select pg_temp.check_selection((select p.category='Supplements' and r.remaining=8 and r.revision=1 and r.total_cost=100
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 where r.id='e2b50000-0000-0000-0000-000000000001'),'Only selected used purchase moves; retry is idempotent');
select pg_temp.check_selection((select p.category='Minerals' and r.remaining=5 from public.inventory_receipts r
 join public.inventory_products p on p.id=r.product_id where r.id='e2b50000-0000-0000-0000-000000000003'),
 'Other purchase stays in its original category');
select pg_temp.check_selection((select u.product_id=:'original_product'::uuid from public.inventory_usage u
 where u.source_key='treatment:e2b60000-0000-0000-0000-000000000001'),'Earlier usage keeps original product/category');
select pg_temp.check_selection((select to_jsonb(e)=(select value from original_pond_record)
 from public.pond_application_entries e where id='e2b60000-0000-0000-0000-000000000001'),'Earlier pond report source unchanged');
select product_id as moved_product from public.inventory_receipts where id='e2b50000-0000-0000-0000-000000000001' \gset
set local role authenticated;
select public.save_inventory_treatment('e2b60000-0000-0000-0000-000000000002',
 'e2b30000-0000-0000-0000-000000000001',(now() at time zone 'Asia/Kolkata')::date,:'moved_product',1);
reset role;
select pg_temp.check_selection((select p.category='Supplements' from public.inventory_usage u
 join public.inventory_products p on p.id=u.product_id where u.source_key='treatment:e2b60000-0000-0000-0000-000000000002'),
 'Future use belongs to the new category');
update public.pond_crop_cycles set closed_at=now() where id='e2b40000-0000-0000-0000-000000000001';
set local role authenticated;
select public.edit_inventory_purchase('e2b70000-0000-0000-0000-000000000002','e2b20000-0000-0000-0000-000000000001',
 'e2b50000-0000-0000-0000-000000000001',10,'kg',null,(now() at time zone 'Asia/Kolkata')::date,1,'{"category":"Other","category_only":true}');
do $$ begin
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'e2b20000-0000-0000-0000-000000000001',
   'e2b50000-0000-0000-0000-000000000001',10,'kg',null,current_date,0,'{"category":"Minerals","category_only":true}');
  raise exception 'FAILED: stale category edit accepted';
 exception when sqlstate '40001' then null; end;
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'e2b20000-0000-0000-0000-000000000001',
   'e2b50000-0000-0000-0000-000000000001',10,'kg',null,current_date,2,'{"category":"Feed","category_only":true}');
  raise exception 'FAILED: treatment converted to Feed';
 exception when sqlstate '22023' then null; end;
end $$;
reset role;
select pg_temp.check_selection((select to_jsonb(e)=(select value from original_pond_record)
 from public.pond_application_entries e where id='e2b60000-0000-0000-0000-000000000001'),
 'Category correction after closing a cycle preserves past records');
select pg_temp.check_selection((select record_date is null from public.inventory_receipts where id='e2b50000-0000-0000-0000-000000000001'),
 'Category-only correction preserves a legacy missing purchase date');
rollback;
