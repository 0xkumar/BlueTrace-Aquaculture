\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$ begin if v is distinct from true then raise exception 'FAILED: %',label;end if;end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1100000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Inline owner"}'),
 ('a1100000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values('a1200000-0000-0000-0000-000000000001','Inline farm','a1100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1300000-0000-0000-0000-000000000001','farm_id','a1200000-0000-0000-0000-000000000001','name','Inline pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
do $$ begin
 if to_regprocedure('public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric)') is not null then
  perform public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI',0);
 else
  perform public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI');
 end if;
end $$;
-- All specified codes create distinct stock, receipts and linked feed products.
do $$ declare brand text; code text; product uuid; request uuid; codes text[]; begin
 foreach brand in array array['Avanti','CP','Sandhya','Devi'] loop
  codes:=case brand when 'Avanti' then array['1','2','3','3SP','3P','3S','3M','3L']
   when 'CP' then array['7701','7702','7703','7703-S','7703-P','7704-S','7704']
   when 'Sandhya' then array['Starter 1','Starter 2','Starter 3','Grower 1','Grower 2','Grower 3','Finisher']
   else array['1C','2C','2P','3SP','3MP','3P','4S','4'] end;
  foreach code in array codes loop
   request:=gen_random_uuid();
   product:=public.add_store_purchase(request,'a1200000-0000-0000-0000-000000000001','Feed',brand,brand,null,2,'bags',25,'bags',1000,code,current_date-1);
   perform pg_temp.check_it((select feed_code=code and feed_product_id is not null from public.inventory_products where id=product),'Exact code persisted');
   perform pg_temp.check_it((select quantity=50 and total_cost=2000 and record_date=current_date-1 from public.inventory_receipts where id=request),'Date, units and price persisted');
   perform public.add_store_purchase(request,'a1200000-0000-0000-0000-000000000001','Feed',brand,brand,null,2,'bags',25,'bags',1000,code,current_date-1);
  end loop;
 end loop;
 perform pg_temp.check_it((select count(*)=30 from public.inventory_receipts),'Purchase retries do not duplicate receipts');
 begin perform public.add_store_purchase(gen_random_uuid(),'a1200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'3SP',current_date); raise exception 'FAILED: wrong company code accepted';exception when raise_exception then if sqlerrm like 'FAILED:%' then raise;end if;end;
 begin perform public.add_store_purchase(gen_random_uuid(),'a1200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'7701',current_date+2); raise exception 'FAILED: future Store date accepted';exception when sqlstate '22023' then null;end;
 select ip.id into product from public.inventory_products ip where ip.brand='CP' and ip.feed_code='7703-S';
 request:=gen_random_uuid();
 perform public.remove_inventory_stock_dated(request,'a1200000-0000-0000-0000-000000000001',product,1,'bags',current_date);
 perform public.remove_inventory_stock_dated(request,'a1200000-0000-0000-0000-000000000001',product,1,'bags',current_date);
 perform pg_temp.check_it((select record_date=current_date and quantity=25 and cost=1000 from public.inventory_removals where id=request),'Dated removal persists once with FIFO cost');
 begin perform public.remove_inventory_stock_dated(request,'a1200000-0000-0000-0000-000000000001',product,1,'bags',current_date-1); raise exception 'FAILED: retry changed date';exception when sqlstate '22023' then null;end;
 perform pg_temp.check_it((select sum(remaining)=25 from public.inventory_receipts where product_id=product),'Removal only consumes requested stock');
 perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','CP 7703-S','session',1,'quantity',5,'inventory_product_id',product)));
 perform pg_temp.check_it((select quantity=5 and cost=200 from public.inventory_usage where product_id=product),'Coded feed saves to pond with FIFO costs');
 perform pg_temp.check_it((select sum(remaining)=20 from public.inventory_receipts where product_id=product),'Pond feed consumes the coded stock correctly');

 perform pg_temp.check_it(exists(select 1 from jsonb_array_elements(public.get_store_stock_history('a1200000-0000-0000-0000-000000000001')) r where r->>'feed_code'='7703-S' and (r->>'record_date')::date=current_date-1),'History exposes feed code and selected date');
end $$;
-- Older numeric products and API remain usable without a dated field.
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000001','a1200000-0000-0000-0000-000000000001','Feed','Legacy CP','CP',2,1,'bags',25,'bags',1000);
select pg_temp.check_it((select count(*)=1 from public.inventory_products where brand='CP' and feed_number=2),'Legacy stock remains separate and removable');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin
 perform public.add_store_purchase(gen_random_uuid(),'a1200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'7701',current_date);
 raise exception 'FAILED: foreign farmer added stock';exception when insufficient_privilege then null;end;end $$;
rollback;
