begin;

-- Operational fields only. Financial columns retain their existing grants/RLS.
grant select(id,updated_at) on public.pond_feed_entries to authenticated;
grant select(id,treatment_date,application_date,display_name_snapshot,quantity,unit,inventory_product_id,updated_at,created_at) on public.pond_application_entries to authenticated;

-- One Save commits every submitted entry and its FIFO Store usage together.
-- Existing rows omitted from a batch are preserved; IDs protect new feedings
-- from overwriting a session added by another device.
create or replace function public.save_pond_record_entries(p_pond uuid,p_feed boolean,p_entries jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  pond public.ponds; item public.inventory_products; old_feed public.pond_feed_entries;
  old_treatment public.pond_application_entries; product public.feed_products;
  entry jsonb; entry_id uuid; item_id uuid; v_product uuid; entry_date date;
  qty numeric; num integer; name text; unit text; price numeric; amount numeric;
  today date; crop uuid; old_setting text; same boolean; saved_ids uuid[]:='{}';
  dates date[]:='{}'; u public.inventory_usage; target record; r record;
  target_qty numeric; cost numeric; cumulative numeric; allocated numeric;
  row_cost numeric; result jsonb;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=pond.farm_id;
  select id into crop from public.pond_crop_cycles where pond_id=pond.id and closed_at is null;
  if p_feed is null or pond.status is distinct from 'ACTIVE' or pond.stocking_date is null or coalesce(pond.total_stocked_pl,0)<=0 or crop is null then
    raise exception 'Start an active pond cycle first' using errcode='22023';
  end if;
  if p_entries is null or jsonb_typeof(p_entries)<>'array' then raise exception 'Provide record entries' using errcode='22023'; end if;
  if jsonb_array_length(p_entries) not between 1 and 100 then raise exception 'Save between 1 and 100 entries at a time' using errcode='22023'; end if;
  if (select count(distinct e->>'id') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries) then raise exception 'Duplicate entry IDs' using errcode='22023'; end if;
  if p_feed and (select count(distinct (e->>'date',e->>'session')) from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries) then raise exception 'Duplicate feedings' using errcode='22023'; end if;

  -- Every Store writer locks products before receipt lots. Lock all old/new
  -- products in a stable order, including legacy day allocations and corrections.
  perform 1 from public.inventory_products ip where ip.id in (
    select nullif(e->>'inventory_product_id','')::uuid from jsonb_array_elements(p_entries) e
    union select iu.product_id from public.inventory_usage iu where iu.pond_id=pond.id and (
      (p_feed and iu.source='Feed' and iu.activity_date in (select (e->>'date')::date from jsonb_array_elements(p_entries) e)) or
      (not p_feed and iu.source_key in (select 'treatment:'||(e->>'id') from jsonb_array_elements(p_entries) e)))) order by ip.id for update;
  old_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);

  for entry in select value from jsonb_array_elements(p_entries) loop
    entry_id:=(entry->>'id')::uuid; entry_date:=(entry->>'date')::date;
    qty:=(entry->>'quantity')::numeric; num:=(entry->>'session')::integer;
    item_id:=nullif(entry->>'inventory_product_id','')::uuid;
    v_product:=nullif(entry->>'feed_product_id','')::uuid;
    name:=btrim(entry->>'name'); unit:=''; price:=null; amount:=null;
    item.id:=null; product.id:=null;
    if entry_id is null or entry_date is null or entry_date<pond.stocking_date or entry_date>today
      or qty is null or qty<=0 or qty>999999999 or qty<>round(qty,3)
      or length(coalesce(name,'')) not between 1 and 120 or (p_feed and (num is null or num<1)) then
      raise exception 'Choose a cycle date, product and positive quantity with up to 3 decimal places' using errcode='22023';
    end if;
    if item_id is not null then
      select * into item from public.inventory_products where id=item_id and farm_id=pond.farm_id and (case when p_feed then category='Feed' else category<>'Feed' end);
      if item.id is null then raise exception 'Select a product from this farm Store' using errcode='22023'; end if;
      name:=item.name; unit:=item.unit;
    end if;
    if p_feed then
      select * into old_feed from public.pond_feed_entries where id=entry_id;
      if old_feed.id is not null and (old_feed.pond_id<>pond.id or old_feed.feed_date<>entry_date or old_feed.session_number<>num) then
        raise exception 'This feeding belongs to another pond or date' using errcode='22023';
      end if;
      if exists(select 1 from public.pond_feed_entries where pond_id=pond.id and feed_date=entry_date and session_number=num and id<>entry_id) then
        raise exception 'Another feeding was added. Reload this date before saving.' using errcode='40001';
      end if;
      if item_id is not null then v_product:=item.feed_product_id;
      elsif v_product is not null then
        -- An unchanged historical catalog product remains editable, including
        -- inactive products; typing a new name sends no catalog ID.
        if old_feed.feed_product_id is distinct from v_product then raise exception 'Choose a Store product or type an outside product name' using errcode='22023'; end if;
        price:=case when old_feed.inventory_product_id is null then old_feed.unit_price_snapshot end;
      else
        insert into public.feed_products(brand,product_name,stage,active) values('',name,'FARMER_MANUAL_NAME',false) on conflict(brand,product_name) do nothing;
        select * into product from public.feed_products where brand='' and product_name=name;
        if product.stage is distinct from 'FARMER_MANUAL_NAME' then raise exception 'This name belongs to the feed catalog' using errcode='22023'; end if;
        v_product:=product.id;
        if old_feed.feed_product_id=v_product and old_feed.inventory_product_id is null then price:=old_feed.unit_price_snapshot; end if;
      end if;
      same:=old_feed.id is not null and old_feed.quantity_kg=qty and old_feed.inventory_product_id is not distinct from item_id and old_feed.feed_product_id=v_product;
      if old_feed.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from old_feed.updated_at and not same then
        raise exception 'This entry changed elsewhere. Reload before editing it.' using errcode='40001';
      end if;
      insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,inventory_product_id,entered_by)
      values(entry_id,pond.id,entry_date,num,coalesce(nullif(entry->>'session_label',''),'Feed '||num),v_product,qty,price,round(qty*price,2),item_id,auth.uid())
      on conflict(id) do update set feed_product_id=excluded.feed_product_id,quantity_kg=excluded.quantity_kg,unit_price_snapshot=excluded.unit_price_snapshot,
        cost_snapshot=excluded.cost_snapshot,inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=clock_timestamp();
      update public.pond_feed_day_details set fasting=false,entered_by=auth.uid() where pond_id=pond.id and feed_date=entry_date and fasting;
      dates:=array_append(dates,entry_date);
    else
      select * into old_treatment from public.pond_application_entries where id=entry_id;
      if old_treatment.id is not null and (old_treatment.pond_id<>pond.id or coalesce(old_treatment.treatment_date,(old_treatment.application_date at time zone 'Asia/Kolkata')::date)<pond.stocking_date) then
        raise exception 'This treatment belongs to another pond cycle' using errcode='22023';
      end if;
      if item_id is null then
        -- New outside treatments have unknown units/costs. Retain known historic
        -- units and prices only when correcting that same outside product.
        if old_treatment.inventory_product_id is null and old_treatment.display_name_snapshot=name then unit:=old_treatment.unit; amount:=old_treatment.amount; end if;
      end if;
      same:=old_treatment.id is not null and old_treatment.quantity=qty and old_treatment.inventory_product_id is not distinct from item_id and old_treatment.treatment_date=entry_date and old_treatment.display_name_snapshot=name;
      if old_treatment.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from old_treatment.updated_at and not same then
        raise exception 'This entry changed elsewhere. Reload before editing it.' using errcode='40001';
      end if;
      insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,product_type,inventory_product_id,entered_by)
      values(entry_id,pond.id,coalesce(old_treatment.application_date,now()),entry_date,name,qty,coalesce(unit,''),amount,null,item_id,auth.uid())
      on conflict(id) do update set treatment_date=excluded.treatment_date,display_name_snapshot=excluded.display_name_snapshot,quantity=excluded.quantity,
        unit=excluded.unit,amount=excluded.amount,product_type=null,inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=clock_timestamp();
    end if;
    saved_ids:=array_append(saved_ids,entry_id);
  end loop;

  if p_feed then
    -- Adopt the previous single-product daily ledger without releasing lots.
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and activity_date=any(dates) and source_key='feed:'||pond.id||':'||activity_date;
  end if;
  -- Return reductions first. A product change can then use the returned stock
  -- in another entry in this same batch.
  for u in select * from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and activity_date=any(dates)) or (not p_feed and source_key=any(select 'treatment:'||id from unnest(saved_ids) id))) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into target_qty from public.pond_feed_entries where pond_id=pond.id and feed_date=u.activity_date and inventory_product_id=u.product_id;
    else
      select coalesce(sum(quantity),0) into target_qty from public.pond_application_entries where 'treatment:'||id=u.source_key and inventory_product_id=u.product_id;
    end if;
    if target_qty<u.quantity then perform public.resize_inventory_usage(u.id,target_qty); end if;
    if target_qty=0 then delete from public.inventory_usage where id=u.id; end if;
  end loop;
  for target in
    select 'feed:'||pond.id||':'||feed_date||':'||inventory_product_id as key,inventory_product_id as product_id,feed_date as date,sum(quantity_kg) as quantity
      from public.pond_feed_entries where p_feed and pond_id=pond.id and feed_date=any(dates) and inventory_product_id is not null group by feed_date,inventory_product_id
    union all
    select 'treatment:'||id,inventory_product_id,treatment_date,quantity from public.pond_application_entries where not p_feed and id=any(saved_ids) and inventory_product_id is not null
    order by product_id,key
  loop
    select * into u from public.inventory_usage where source_key=target.key;
    if u.id is null then
      insert into public.inventory_usage(product_id,pond_id,crop_id,activity_date,source,source_key,entered_by) values(target.product_id,pond.id,crop,target.date,case when p_feed then 'Feed' else 'Treatment' end,target.key,auth.uid()) returning * into u;
    end if;
    update public.inventory_usage set activity_date=target.date where id=u.id;
    cost:=public.resize_inventory_usage(u.id,target.quantity);
    if p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and feed_date=target.date and inventory_product_id=target.product_id order by session_number loop
        cumulative:=cumulative+r.quantity_kg;row_cost:=round(cost*cumulative/target.quantity,2)-allocated;allocated:=allocated+row_cost;
        update public.pond_feed_entries set cost_snapshot=row_cost,unit_price_snapshot=round(cost/target.quantity,2) where id=r.id;
      end loop;
    else
      update public.pond_application_entries set amount=cost where 'treatment:'||id=target.key;
    end if;
  end loop;
  for entry_id in select unnest(saved_ids) loop
    insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'RECORD_SAVED',case when p_feed then 'pond_feed_entry' else 'pond_application_entry' end,entry_id);
  end loop;
  if p_feed then
    select jsonb_agg(jsonb_build_object('id',e.id,'date',e.feed_date,'session',e.session_number,'session_label',e.session_label,'name',coalesce(ip.name,concat_ws(' · ',nullif(f.brand,''),f.product_name)),
      'quantity',e.quantity_kg,'unit','kg','feed_product_id',e.feed_product_id,'inventory_product_id',e.inventory_product_id,'revision',e.updated_at) order by e.session_number)
      into result from public.pond_feed_entries e join public.feed_products f on f.id=e.feed_product_id left join public.inventory_products ip on ip.id=e.inventory_product_id where e.id=any(saved_ids);
  else
    select jsonb_agg(jsonb_build_object('id',e.id,'date',e.treatment_date,'name',e.display_name_snapshot,'quantity',e.quantity,'unit',e.unit,'inventory_product_id',e.inventory_product_id,'revision',e.updated_at) order by e.treatment_date,e.created_at)
      into result from public.pond_application_entries e where e.id=any(saved_ids);
  end if;
  perform set_config('aqualedger.inventory_write',old_setting,true);
  perform set_config('aqualedger.inline_record_write','',true);
  return coalesce(result,'[]'::jsonb);
end $$;
revoke all on function public.save_pond_record_entries(uuid,boolean,jsonb) from public,anon;
grant execute on function public.save_pond_record_entries(uuid,boolean,jsonb) to authenticated;
-- Old app versions must not resize only one part of a product-group ledger.
create or replace function public.protect_inline_feed_ledger() returns trigger
language plpgsql security definer set search_path='' as $$
declare p uuid; d date;
begin
  if coalesce(current_setting('aqualedger.inline_record_write',true),'')='yes' then
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
  if tg_op='DELETE' then p:=old.pond_id;d:=old.feed_date;else p:=new.pond_id;d:=new.feed_date;end if;
  if exists(select 1 from public.inventory_usage u where u.pond_id=p and u.source='Feed' and u.activity_date=d and u.source_key='feed:'||p||':'||d||':'||u.product_id) then
    raise exception 'Use the updated Add feed page to change this day and keep Store quantities correct.' using errcode='22023';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists protect_inline_feed_ledger on public.pond_feed_entries;
create trigger protect_inline_feed_ledger before insert or update of feed_date,feed_product_id,quantity_kg,inventory_product_id,session_number or delete on public.pond_feed_entries
  for each row execute function public.protect_inline_feed_ledger();
revoke all on function public.protect_inline_feed_ledger() from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
