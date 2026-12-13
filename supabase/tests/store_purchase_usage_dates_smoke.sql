\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_dates(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'Assertion failed: %',label; end if; end $$;
create function pg_temp.use_dated(p_product uuid,p_day date,p_qty numeric,p_feed boolean default false,p_id uuid default gen_random_uuid())
returns uuid language plpgsql as $$
declare revision timestamptz;
begin
 if p_feed then select updated_at into revision from public.pond_feed_entries where id=p_id;
 else select updated_at into revision from public.pond_application_entries where id=p_id; end if;
 perform public.save_pond_record_entries('d8730000-0000-0000-0000-000000000001',p_feed,
  jsonb_build_array(jsonb_build_object('id',p_id,'date',p_day,'session',1,'name','Dated stock',
   'quantity',p_qty,'inventory_product_id',p_product,'expected_revision',revision)));
 return p_id;
end $$;
create function pg_temp.reject_dates(statement text,label text) returns void language plpgsql as $$
declare rejected boolean:=false;
begin
 begin execute statement;
 exception when sqlstate '22023' then
  if position('purchase' in lower(sqlerrm))=0 then raise; end if;
  rejected:=true;
 end;
 if not rejected then raise exception 'Assertion failed: %',label; end if;
end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('d8710000-0000-0000-0000-000000000001','+919700008701','{"full_name":"Dated stock owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('d8720000-0000-0000-0000-000000000001','Dated stock farm','d8710000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','d8710000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','d8730000-0000-0000-0000-000000000001',
 'farm_id','d8720000-0000-0000-0000-000000000001','name','Dated pond','species','VANNAMEI',
 'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_cycle('d8730000-0000-0000-0000-000000000001','d8740000-0000-0000-0000-000000000001',
 10000,current_date-40,date_trunc('month',current_date-40)::date,4,'Test','VANNAMEI',0);
-- Every supported consumable category rejects earlier usage and accepts its purchase day.
do $$ declare category text; item uuid; receipt uuid; entry uuid; is_feed boolean; begin
 foreach category in array array['Feed','Probiotics','Minerals','Chemicals','Supplements','Other'] loop
  receipt:=gen_random_uuid(); is_feed:=category='Feed';
  item:=public.add_store_purchase(receipt,'d8720000-0000-0000-0000-000000000001',category,
   case when is_feed then 'Avanti' else 'Dated '||category end,
   case when is_feed then 'Avanti' end,null,case when is_feed then 1 else 10 end,
   case when is_feed then 'bags' else 'kg' end,case when is_feed then 25 else 1 end,
   case when is_feed then 'bags' else 'packets' end,100,case when is_feed then '2' end,current_date-10);
  perform pg_temp.reject_dates(format('select pg_temp.use_dated(%L,%L,1,%L)',item,current_date-11,is_feed),category||' earlier usage');
  perform pg_temp.check_dates((select remaining=quantity from public.inventory_receipts where id=receipt),category||' rejection restores lot');
  entry:=pg_temp.use_dated(item,current_date-10,1,is_feed);
  perform pg_temp.use_dated(item,current_date-10,1,is_feed,entry);
  perform pg_temp.check_dates((select remaining=quantity-1 from public.inventory_receipts where id=receipt),category||' purchase-day save and retry deduct once');
  if is_feed then
   perform pg_temp.reject_dates(format('select public.save_inventory_feed_record(%L,%L,null,array[1,0,0,0]::numeric[],1,time ''06:00'','''',%L)',
    'd8730000-0000-0000-0000-000000000001',current_date-11,item),'Legacy feed date guard');
   perform public.save_inventory_feed_record('d8730000-0000-0000-0000-000000000001',current_date-9,null,array[1,0,0,0]::numeric[],1,time '06:00','',item);
  else
   perform pg_temp.reject_dates(format('select public.save_inventory_treatment(gen_random_uuid(),%L,%L,%L,1)',
    'd8730000-0000-0000-0000-000000000001',current_date-11,item),'Legacy treatment date guard');
   perform public.save_inventory_treatment(gen_random_uuid(),'d8730000-0000-0000-0000-000000000001',current_date-10,item,1);
  end if;
 end loop;
end $$;
-- Later stock cannot fund an earlier record or an increase, even if total free stock suffices.
select public.add_store_purchase('d8750000-0000-0000-0000-000000000001','d8720000-0000-0000-0000-000000000001',
 'Probiotics','Reallocation Bio',null,null,5,'kg',1,'packets',50,null,current_date-20) bio \gset
select public.add_store_purchase('d8750000-0000-0000-0000-000000000002','d8720000-0000-0000-0000-000000000001',
 'Probiotics','Reallocation Bio',null,null,10,'kg',1,'packets',300,null,current_date-5);
select pg_temp.reject_dates(format('select pg_temp.use_dated(%L,%L,6)',:'bio',current_date-10),'Later restock cannot fund earlier new treatment');
select pg_temp.use_dated(:'bio',current_date-3,6,false,'d8760000-0000-0000-0000-000000000001');
select pg_temp.check_dates((select amount=80 from public.pond_application_entries where id='d8760000-0000-0000-0000-000000000001'),'Original FIFO costs use early and late receipts');
select pg_temp.reject_dates(format('select pg_temp.use_dated(%L,%L,6,false,%L)',:'bio',current_date-10,'d8760000-0000-0000-0000-000000000001'),'Insufficient eligible correction rolls back');
select pg_temp.check_dates((select treatment_date=current_date-3 and quantity=6 and amount=80 from public.pond_application_entries where id='d8760000-0000-0000-0000-000000000001'),'Rejected correction preserves record');
select pg_temp.check_dates((select remaining=9 from public.inventory_receipts where id='d8750000-0000-0000-0000-000000000002'),'Rejected correction preserves late allocation');
select public.add_store_purchase('d8750000-0000-0000-0000-000000000003','d8720000-0000-0000-0000-000000000001',
 'Probiotics','Reallocation Bio',null,null,3,'kg',1,'packets',60,null,current_date-12);
select pg_temp.use_dated(:'bio',current_date-10,6,false,'d8760000-0000-0000-0000-000000000001');
select pg_temp.check_dates((select treatment_date=current_date-10 and amount=70 from public.pond_application_entries where id='d8760000-0000-0000-0000-000000000001'),'Correction reallocates only ineligible lots with exact cost');
select pg_temp.check_dates((select remaining=10 from public.inventory_receipts where id='d8750000-0000-0000-0000-000000000002'),'Correction restores later receipt');
select pg_temp.check_dates((select quantity=5 and unit_cost=10 from public.inventory_allocations where receipt_id='d8750000-0000-0000-0000-000000000001'),'Earlier allocation and cost snapshot preserved');
select pg_temp.use_dated(:'bio',current_date-10,8,false,'d8760000-0000-0000-0000-000000000001');
select pg_temp.reject_dates(format('select pg_temp.use_dated(%L,%L,9,false,%L)',:'bio',current_date-10,'d8760000-0000-0000-0000-000000000001'),'Later stock cannot fund increase');
select pg_temp.check_dates((select quantity=8 and amount=110 from public.pond_application_entries where id='d8760000-0000-0000-0000-000000000001'),'Rejected increase preserves quantity and cost');
do $$ declare rejected boolean:=false; begin
 begin
  perform pg_temp.use_dated((select product_id from public.inventory_receipts where id='d8750000-0000-0000-0000-000000000001'),
   current_date-10,1000,false,'d8760000-0000-0000-0000-000000000001');
 exception when sqlstate '22023' then
  if sqlerrm<>'Not enough stock. Reduce the quantity or add stock first.' then raise; end if;
  rejected:=true;
 end;
 perform pg_temp.check_dates(rejected,'Overall shortage retains the established stock-recovery message');
end $$;
-- Editing a used purchase later than its use fails atomically through the owner RPC.
select revision original_revision from public.inventory_receipts where id='d8750000-0000-0000-0000-000000000001' \gset
select pg_temp.reject_dates(format('select public.edit_inventory_purchase(gen_random_uuid(),%L,%L,5,''kg'',50,%L,%s,null)',
 'd8720000-0000-0000-0000-000000000001','d8750000-0000-0000-0000-000000000001',current_date-9,:'original_revision'),'Used purchase date edit guard');
select pg_temp.check_dates((select record_date=current_date-20 and revision=:'original_revision'::bigint from public.inventory_receipts where id='d8750000-0000-0000-0000-000000000001'),'Rejected purchase edit preserves revision and date');
reset role;
-- Trigger coverage closes privileged/direct allocation and date-write bypasses.
select pg_temp.reject_dates(format('insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost) select id,%L,1,30 from public.inventory_usage where source_key=%L',
 'd8750000-0000-0000-0000-000000000002','treatment:d8760000-0000-0000-0000-000000000001'),'Direct ineligible allocation insert');
select pg_temp.reject_dates(format('update public.inventory_allocations set receipt_id=%L where receipt_id=%L',
 'd8750000-0000-0000-0000-000000000002','d8750000-0000-0000-0000-000000000003'),'Direct ineligible allocation reassignment');
select pg_temp.reject_dates(format('update public.inventory_usage set activity_date=%L where source_key=%L',
 current_date-21,'treatment:d8760000-0000-0000-0000-000000000001'),'Direct usage date guard');
select pg_temp.reject_dates(format('update public.inventory_receipts set record_date=%L where id=%L',
 current_date-9,'d8750000-0000-0000-0000-000000000001'),'Direct purchase date guard');
-- Timestamp-only legacy receipts use farm-local dates even in a UTC session.
set local role authenticated;
select public.add_store_purchase('d8750000-0000-0000-0000-000000000004','d8720000-0000-0000-0000-000000000001',
 'Chemicals','Legacy timezone stock',null,null,4,'kg',1,'packets',40,null,current_date-6) legacy \gset
reset role;
update public.inventory_receipts set record_date=null,received_at=((current_date-6)::timestamp+interval '20 hours') at time zone 'UTC'
 where id='d8750000-0000-0000-0000-000000000004';
select current_date farm_today \gset
set local time zone 'UTC';
select pg_temp.check_dates(public.store_receipt_purchase_date('d8750000-0000-0000-0000-000000000004')=:'farm_today'::date-5,'Fallback purchase day follows farm timezone');
set local role authenticated;
select pg_temp.reject_dates(format('select pg_temp.use_dated(%L,%L,1)',:'legacy',:'farm_today'::date-6),'Legacy timestamp rejects prior farm day');
select pg_temp.use_dated(:'legacy',:'farm_today'::date-5,1);
reset role;
select pg_temp.reject_dates(format('update public.inventory_receipts set received_at=%L where id=%L',
 (:'farm_today'::date-4)::timestamp at time zone 'UTC','d8750000-0000-0000-0000-000000000004'),'Legacy timestamp purchase edit guard');
select pg_temp.check_dates((select bool_and(r.quantity=r.remaining+coalesce(a.used,0)) from public.inventory_receipts r left join
 (select receipt_id,sum(quantity) used from public.inventory_allocations group by receipt_id) a on a.receipt_id=r.id),'All receipt balances reconcile');
select pg_temp.check_dates((select bool_and(u.quantity=a.used and u.cost=a.cost) from public.inventory_usage u join
 (select usage_id,sum(quantity) used,round(sum(quantity*unit_cost),2) cost from public.inventory_allocations group by usage_id) a on a.usage_id=u.id),'Usage quantities and costs reconcile');
select pg_temp.check_dates(not has_function_privilege('authenticated','public.redate_inventory_usage(uuid,date)','EXECUTE')
 and not has_function_privilege('authenticated','public.resize_inventory_usage(uuid,numeric)','EXECUTE'),'Internal reallocation functions remain private');
rollback;
