-- BlueTrace pending update 04/06: Store purchase dates.
-- Existing project only: run files 01 through 06 in order. Safe to reapply.
-- Changes database definitions/permissions only. No business rows are reset,
-- deleted, merged or rewritten; Auth accounts and other farms are preserved.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='120s';
SET LOCAL search_path=public,extensions;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;
-- Retain the already-installed pond identity and reset protections.
DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"prevent_duplicate_pond_identity()":["197d62ff0f3045e5b14031c53d3ffb7d"],"capture_pond_activity()":["08a20cf967894813af0728195fced9e8"],"guard_reset_workspace_write()":["3bf5cd20109e7770b6c08d4e0d2ba581"],"reset_farm_data(uuid,uuid,text)":["883a777b81c176aa808ad504653469a0"]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"guard_store_purchase_usage_date()":["97e846a384d63c44b4a88e535a211b2f",null],"store_receipt_purchase_date(uuid)":["28038a1d660248178fe8c781a1a46c62",null],"redate_inventory_usage(uuid,date)":["5bf714f205d9e3145cb7843b21567afa",null],"resize_inventory_usage(uuid,numeric)":["d28295d6ca4806804ee624046c4100c0","b9196314c30f10b7ac829c9de722317c"]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

CREATE OR REPLACE FUNCTION public.guard_store_purchase_usage_date()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_day date; v_purchase date; v_product uuid;
begin
 if tg_table_name='inventory_allocations' then
  if tg_op='UPDATE' and new.receipt_id=old.receipt_id and new.usage_id=old.usage_id
    and new.quantity<=old.quantity then return new; end if;
  select activity_date,product_id into v_day,v_product from public.inventory_usage where id=new.usage_id;
  perform 1 from public.inventory_products where id=v_product for update;
  perform 1 from public.inventory_receipts where id=new.receipt_id for update;
  v_purchase:=public.store_receipt_purchase_date(new.receipt_id);
  if v_purchase is null or v_day<v_purchase then
   raise exception 'Store stock cannot be used before its purchase date. Choose a later usage date or correct the Store purchase date.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_usage' then
  if new.activity_date is not distinct from old.activity_date then return new; end if;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a where a.usage_id=new.id
    and new.activity_date<public.store_receipt_purchase_date(a.receipt_id)) then
   raise exception 'Store stock cannot be used before its purchase date. Save the date correction through the pond records form to reallocate eligible stock.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_receipts' then
  if (new.record_date,new.received_at) is not distinct from (old.record_date,old.received_at) then return new; end if;
  select coalesce(new.record_date,(new.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
    into v_purchase from public.inventory_products p join public.farms f on f.id=p.farm_id where p.id=new.product_id;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id
    where a.receipt_id=new.id and u.activity_date<v_purchase) then
   raise exception 'The purchase date cannot be later than pond usage supplied by this purchase. Correct the usage date first.' using errcode='22023';
  end if;
 end if;
 return new;
end $function$
;
REVOKE ALL ON FUNCTION public.guard_store_purchase_usage_date() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.redate_inventory_usage(p_usage uuid, p_day date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u public.inventory_usage; a record; v_released numeric:=0;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 if p_day is not distinct from u.activity_date then return; end if;
 perform 1 from public.inventory_products where id=u.product_id for update;
 if public.store_activity_is_protected(u.crop_id,u.activity_date)
    or public.store_activity_is_protected(u.crop_id,p_day) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 for a in select x.* from public.inventory_allocations x
   where x.usage_id=u.id and public.store_receipt_purchase_date(x.receipt_id)>p_day
   order by x.receipt_id,x.id for update loop
  update public.inventory_receipts set remaining=remaining+a.quantity where id=a.receipt_id;
  delete from public.inventory_allocations where id=a.id;
  v_released:=v_released+a.quantity;
 end loop;
 update public.inventory_usage set activity_date=p_day,quantity=quantity-v_released,
   cost=(select round(coalesce(sum(quantity*unit_cost),0),2) from public.inventory_allocations where usage_id=u.id)
   where id=u.id;
end $function$
;
REVOKE ALL ON FUNCTION public.redate_inventory_usage(uuid,date) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.resize_inventory_usage(p_usage uuid, p_quantity numeric)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u public.inventory_usage; a record; r record; delta numeric; take numeric; v_cost numeric;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 perform 1 from public.inventory_products where id=u.product_id for update;
 delta:=p_quantity-u.quantity;
 if delta<>0 and public.store_activity_is_protected(u.crop_id,u.activity_date) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 if delta>0 then
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null) then
   raise exception 'Not enough stock. Reduce the quantity or add stock first.' using errcode='22023';
  end if;
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null
      and public.store_receipt_purchase_date(id)<=u.activity_date) then
   raise exception 'Not enough Store stock purchased on or before the usage date. Choose a later date, add eligible stock, unblock a purchase, or reduce the quantity.' using errcode='22023';
  end if;
  for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0
    and usage_blocked_at is null and public.store_receipt_purchase_date(id)<=u.activity_date
    order by received_at,fifo_sequence,id for update loop
   take:=least(delta,r.remaining);
   insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost)
    values(u.id,r.id,take,coalesce(r.frozen_unit_cost,r.total_cost/r.quantity));
   update public.inventory_receipts set remaining=remaining-take where id=r.id;
   delta:=delta-take; exit when delta=0;
  end loop;
 elsif delta<0 then
  delta:=-delta;
  for a in select * from public.inventory_allocations where usage_id=u.id order by id desc for update loop
   take:=least(delta,a.quantity);
   update public.inventory_receipts set remaining=remaining+take where id=a.receipt_id;
   if take=a.quantity then delete from public.inventory_allocations where id=a.id;
   else update public.inventory_allocations set quantity=quantity-take where id=a.id; end if;
   delta:=delta-take; exit when delta=0;
  end loop;
 end if;
 select round(coalesce(sum(quantity*unit_cost),0),2) into v_cost from public.inventory_allocations where usage_id=u.id;
 update public.inventory_usage set quantity=p_quantity,cost=v_cost,entered_by=auth.uid() where id=u.id;
 return v_cost;
end $function$
;
REVOKE ALL ON FUNCTION public.resize_inventory_usage(uuid,numeric) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.store_receipt_purchase_date(p_receipt uuid)
 RETURNS date
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(r.record_date,(r.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 join public.farms f on f.id=p.farm_id where r.id=p_receipt
$function$
;
REVOKE ALL ON FUNCTION public.store_receipt_purchase_date(uuid) FROM PUBLIC,anon,authenticated;

DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.inventory_allocations'::regclass AND t.tgname='zz_store_allocation_purchase_date' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER zz_store_allocation_purchase_date BEFORE INSERT OR UPDATE ON public.inventory_allocations FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.inventory_allocations.zz_store_allocation_purchase_date. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "zz_store_allocation_purchase_date" ON "public"."inventory_allocations";
CREATE TRIGGER zz_store_allocation_purchase_date BEFORE INSERT OR UPDATE ON public.inventory_allocations FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.inventory_receipts'::regclass AND t.tgname='zz_store_receipt_purchase_date' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER zz_store_receipt_purchase_date BEFORE UPDATE OF record_date, received_at ON public.inventory_receipts FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.inventory_receipts.zz_store_receipt_purchase_date. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "zz_store_receipt_purchase_date" ON "public"."inventory_receipts";
CREATE TRIGGER zz_store_receipt_purchase_date BEFORE UPDATE OF record_date, received_at ON public.inventory_receipts FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.inventory_usage'::regclass AND t.tgname='zz_store_usage_purchase_date' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER zz_store_usage_purchase_date BEFORE UPDATE OF activity_date ON public.inventory_usage FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.inventory_usage.zz_store_usage_purchase_date. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "zz_store_usage_purchase_date" ON "public"."inventory_usage";
CREATE TRIGGER zz_store_usage_purchase_date BEFORE UPDATE OF activity_date ON public.inventory_usage FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS 04/06: Store purchase dates updated. Existing records preserved.' AS result;
