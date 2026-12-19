-- Crop-scoped feed, conserved nursery allocations, and consistent net totals.
begin;

-- Save-time ordering also holds for multiple transfers in one transaction.
alter table public.pond_nursery_transfers alter column created_at set default clock_timestamp();

create or replace function public.current_pond_crop(p_pond uuid) returns uuid
language sql stable security definer set search_path='' as $$
 select id from public.pond_crop_cycles where pond_id=p_pond
 order by (closed_at is null) desc,stocking_date desc,created_at desc,id desc limit 1
$$;
revoke all on function public.current_pond_crop(uuid) from public,anon,authenticated;

-- Preserve recorded quantities, prices, receipt allocations and their ownership.
alter table public.pond_feed_entries add column if not exists crop_id uuid references public.pond_crop_cycles(id);
alter table public.pond_feed_day_details add column if not exists crop_id uuid references public.pond_crop_cycles(id);
alter table public.pond_feed_entries disable trigger user;
alter table public.pond_feed_day_details disable trigger user;
update public.pond_feed_entries e set crop_id=l.crop_id from public.pond_cycle_record_links l
 where l.source_table='pond_feed_entries' and l.record_id=e.id::text and e.crop_id is null;
update public.pond_feed_day_details e set crop_id=l.crop_id from public.pond_cycle_record_links l
 where l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.feed_date::text and e.crop_id is null;
alter table public.pond_feed_entries enable trigger user;
alter table public.pond_feed_day_details enable trigger user;
alter table public.pond_feed_entries drop constraint if exists pond_feed_entries_pond_id_feed_date_session_number_key;
create unique index if not exists pond_feed_entries_crop_session on public.pond_feed_entries(pond_id,crop_id,feed_date,session_number);
alter table public.pond_feed_day_details drop constraint if exists pond_feed_day_details_pkey;
create unique index if not exists pond_feed_day_details_crop_day on public.pond_feed_day_details(pond_id,crop_id,feed_date);
grant select(crop_id) on public.pond_feed_entries,public.pond_feed_day_details to authenticated;
update public.pond_cycle_record_links l set record_id=e.pond_id::text||':'||e.crop_id::text||':'||e.feed_date::text
 from public.pond_feed_day_details e where l.source_table='pond_feed_day_details'
 and l.record_id=e.pond_id::text||':'||e.feed_date::text and e.crop_id is not null;
update public.inventory_usage set source_key='feed:'||pond_id||':'||crop_id||':'||activity_date||':'||product_id
 where source='Feed' and crop_id is not null and source_key is distinct from 'feed:'||pond_id||':'||crop_id||':'||activity_date||':'||product_id;

create or replace function public.bind_feed_record_crop() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
  if new.crop_id is distinct from old.crop_id then
   raise exception 'Feed records cannot move to another crop' using errcode='22023';
  end if;
 else
  new.crop_id:=coalesce(new.crop_id,public.current_pond_crop(new.pond_id));
  if new.crop_id is null or not exists(select 1 from public.pond_crop_cycles c where c.id=new.crop_id and c.pond_id=new.pond_id and c.closed_at is null) then
   raise exception 'Start an active pond crop before recording feed' using errcode='22023';
  end if;
 end if;
 return new;
end $$;
revoke all on function public.bind_feed_record_crop() from public,anon,authenticated;
drop trigger if exists a_bind_feed_record_crop on public.pond_feed_entries;
create trigger a_bind_feed_record_crop before insert or update on public.pond_feed_entries for each row execute function public.bind_feed_record_crop();
drop trigger if exists a_bind_feed_record_crop on public.pond_feed_day_details;
create trigger a_bind_feed_record_crop before insert or update on public.pond_feed_day_details for each row execute function public.bind_feed_record_crop();

-- Count observations also retain crop identity across same-day pond reuse.
alter table public.count_samples add column if not exists crop_id uuid references public.pond_crop_cycles(id);
alter table public.count_samples disable trigger user;
update public.count_samples e set crop_id=l.crop_id from public.pond_cycle_record_links l
 where l.source_table='count_samples' and l.record_id=e.id::text and e.crop_id is null;
alter table public.count_samples enable trigger user;
alter table public.count_samples drop constraint if exists count_samples_pond_id_sample_date_key;
create unique index if not exists count_samples_crop_day on public.count_samples(pond_id,crop_id,sample_date);
grant select(crop_id) on public.count_samples to authenticated;
drop trigger if exists a_bind_feed_record_crop on public.count_samples;
create trigger a_bind_feed_record_crop before insert or update on public.count_samples for each row execute function public.bind_feed_record_crop();

create or replace function public.crop_feed_breakdown(p_crop uuid,p_through date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; opening numeric:=0; daily numeric:=0; incoming numeric:=0; outgoing numeric:=0; complete boolean;
begin
 select * into strict c from public.pond_crop_cycles where id=p_crop;
 if p_through is null or p_through<c.stocking_date then return jsonb_build_object('total_kg',null,'complete',false); end if;
 opening:=case when c.previous_feed_kg is not null and (c.previous_feed_through is null or p_through>=c.previous_feed_through) then c.previous_feed_kg else 0 end;
 select coalesce(sum(e.quantity_kg),0) into daily from public.pond_feed_entries e
 where e.crop_id=c.id and e.feed_date<=p_through and
 (c.previous_feed_kg is null or c.previous_feed_through is null or p_through<c.previous_feed_through or e.feed_date>c.previous_feed_through);
 select coalesce(sum(t.inherited_feed_kg) filter(where t.destination_crop_id=c.id),0),
 coalesce(sum(t.inherited_feed_kg) filter(where t.source_crop_id=c.id),0) into incoming,outgoing
 from public.pond_nursery_transfers t where (t.source_crop_id=c.id or t.destination_crop_id=c.id) and t.shift_date<=p_through;
 complete:=case when c.previous_feed_kg is not null then c.previous_feed_through is null or p_through>=c.previous_feed_through
 else exists(select 1 from public.pond_nursery_transfers where destination_crop_id=c.id and shift_date<=p_through)
 or coalesce(c.registered_on-c.stocking_date between 0 and 1,false) end;
 return jsonb_build_object('crop_id',c.id,'opening_feed_kg',opening,'actual_feed_kg',opening+daily,
 'carried_in_kg',incoming,'transferred_out_kg',outgoing,'total_kg',opening+daily+incoming-outgoing,'complete',complete);
end $$;
revoke all on function public.crop_feed_breakdown(uuid,date) from public,anon,authenticated;

create or replace function public.get_pond_crop_feed_breakdown(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare crop uuid; today date;
begin
 if not public.can_access_pond(p_pond) and not public.is_platform_admin() then raise exception 'Pond access not granted' using errcode='42501'; end if;
 crop:=public.current_pond_crop(p_pond); if crop is null then return null; end if;
 select (now() at time zone f.timezone)::date into today from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond;
 return public.crop_feed_breakdown(crop,today);
end $$;
revoke all on function public.get_pond_crop_feed_breakdown(uuid) from public,anon;
grant execute on function public.get_pond_crop_feed_breakdown(uuid) to authenticated;

create or replace function public.pond_insights_total_feed(p_pond uuid,p_through date)
returns table(total_kg numeric,complete boolean) language plpgsql stable security definer set search_path='' as $$
declare crop uuid; b jsonb;
begin
 if not public.can_access_pond(p_pond) and not public.is_platform_admin() then raise exception 'Pond access not granted' using errcode='42501'; end if;
 crop:=public.current_pond_crop(p_pond);
 if crop is null then return query select null::numeric,false; return; end if;
 b:=public.crop_feed_breakdown(crop,p_through);
 return query select (b->>'total_kg')::numeric,(b->>'complete')::boolean;
end $$;

-- Sum exact shares, then round consecutive cumulative boundaries. Each rounded
-- bucket is conserved, including when the entire pool is only a few cents/grams.
create or replace function public.nursery_allocation_quote(p_crop uuid,p_day date,p_pl bigint) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare t public.pond_nursery_transfers; totals jsonb; keys text[]:=array['feed_kg','feed_cost','application_cost','pl_cost','transport_cost','other_cost'];
 exact numeric[]:=array[0,0,0,0,0,0]::numeric[]; result jsonb:='{}'; original bigint; i integer; places integer;
begin
 select source_original_stocked_pl into original from public.pond_nursery_transfers where source_crop_id=p_crop order by created_at,id limit 1;
 if original is null then select p.total_stocked_pl into original from public.ponds p join public.pond_crop_cycles c on c.pond_id=p.id where c.id=p_crop; end if;
 for t in select * from public.pond_nursery_transfers where source_crop_id=p_crop and shift_date<=p_day order by shift_date,created_at,id loop
  totals:=public.nursery_crop_totals(p_crop,t.shift_date);
  for i in 1..6 loop exact[i]:=exact[i]+(totals->>keys[i])::numeric*t.pl_shifted/original; end loop;
 end loop;
 totals:=public.nursery_crop_totals(p_crop,p_day);
 for i in 1..6 loop
  places:=case when i=1 then 3 else 2 end;
  result:=result||jsonb_build_object(keys[i],round(exact[i]+(totals->>keys[i])::numeric*p_pl/original,places)-round(exact[i],places));
 end loop;
 return result;
end $$;
revoke all on function public.nursery_allocation_quote(uuid,date,bigint) from public,anon,authenticated;

create or replace function public.reconcile_nursery_crop(p_crop uuid,p_seen uuid[] default '{}'::uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare t public.pond_nursery_transfers; totals jsonb; ratio numeric; i integer; places integer;
 keys text[]:=array['feed_kg','feed_cost','application_cost','pl_cost','transport_cost','other_cost'];
 exact numeric[]:=array[0,0,0,0,0,0]::numeric[]; allocated numeric[]:=array[0,0,0,0,0,0]::numeric[]; delta numeric[]:=array[0,0,0,0,0,0]::numeric[];
begin
 if p_crop is null then return; end if;
 if p_crop=any(p_seen) then raise exception 'The saved nursery transfers contain a cycle. Contact support.' using errcode='22023'; end if;
 perform 1 from public.farms f join public.ponds p on p.farm_id=f.id join public.pond_crop_cycles c on c.pond_id=p.id where c.id=p_crop for update of f;
 with ordered as (select id,source_original_stocked_pl-coalesce(sum(pl_shifted) over(order by shift_date,created_at,id rows between unbounded preceding and 1 preceding),0) remaining
 from public.pond_nursery_transfers where source_crop_id=p_crop)
 update public.pond_nursery_transfers saved set source_remaining_pl_before=o.remaining from ordered o where saved.id=o.id and saved.source_remaining_pl_before is distinct from o.remaining;
 for t in select * from public.pond_nursery_transfers where source_crop_id=p_crop order by shift_date,created_at,id for update loop
  totals:=public.nursery_crop_totals(p_crop,t.shift_date); ratio:=t.pl_shifted::numeric/t.source_original_stocked_pl;
  for i in 1..6 loop
   if (totals->>keys[i])::numeric<0 then raise exception 'This correction would create a negative carried nursery cost' using errcode='22023'; end if;
   places:=case when i=1 then 3 else 2 end;
   exact[i]:=exact[i]+(totals->>keys[i])::numeric*ratio;
   delta[i]:=round(exact[i],places)-allocated[i]; allocated[i]:=allocated[i]+delta[i];
  end loop;
  update public.pond_nursery_transfers set inherited_feed_kg=delta[1] where id=t.id and inherited_feed_kg is distinct from delta[1];
  update public.pond_nursery_transfer_allocations set feed_cost_rupees=delta[2],application_cost_rupees=delta[3],pl_cost_rupees=delta[4],transport_cost_rupees=delta[5],other_cost_rupees=delta[6] where transfer_id=t.id;
  perform public.reconcile_nursery_crop(t.destination_crop_id,p_seen||p_crop);
 end loop;
end $$;
-- Effective function replacements.
CREATE OR REPLACE FUNCTION public.save_pond_record_entries(p_pond uuid, p_feed boolean, p_entries jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds; item public.inventory_products; old_feed public.pond_feed_entries;
  old_treatment public.pond_application_entries;
  entry jsonb; entry_id uuid; item_id uuid; v_product uuid; entry_date date;
  qty numeric; num integer; name text; unit text; price numeric; amount numeric;
  today date; crop uuid; old_setting text; same boolean; saved_ids uuid[]:='{}';
  dates date[]:='{}'; u public.inventory_usage; target record; r record;
  target_qty numeric; cost numeric; cumulative numeric; allocated numeric;
  row_cost numeric; result jsonb;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
  select * into pond from public.ponds where id=p_pond for update;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=pond.farm_id;
  select id into crop from public.pond_crop_cycles where pond_id=pond.id and closed_at is null;
  if p_feed is null or pond.id is null or (p_feed and (pond.status is distinct from 'ACTIVE' or pond.stocking_date is null or coalesce(pond.total_stocked_pl,0)<=0 or crop is null)) then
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
      (p_feed and iu.source='Feed' and iu.crop_id=crop and iu.activity_date in (select (e->>'date')::date from jsonb_array_elements(p_entries) e)) or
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
    item.id:=null;
    if entry_id is null or entry_date is null or entry_date<(case when p_feed then pond.stocking_date else public.pond_preparation_first_date(pond.id,crop) end) or entry_date>today
      or qty is null or qty<=0 or qty>999999999 or qty<>round(qty,3)
      or length(coalesce(name,'')) not between 1 and 120 or (p_feed and (num is null or num<1)) then
      raise exception 'Choose a cycle date, product and positive quantity with up to 3 decimal places' using errcode='22023';
    end if;
    if item_id is null then
      raise exception 'Select a product from this farm Store' using errcode='22023';
    end if;
    if item_id is not null then
      select * into item from public.inventory_products where id=item_id and farm_id=pond.farm_id and (case when p_feed then category='Feed' else category<>'Feed' end);
      if item.id is null then raise exception 'Select a product from this farm Store' using errcode='22023'; end if;
      name:=item.name; unit:=item.unit;
    end if;
    if p_feed then
      select * into old_feed from public.pond_feed_entries where id=entry_id;
      if old_feed.id is not null and (old_feed.pond_id<>pond.id or old_feed.crop_id is distinct from crop or old_feed.feed_date<>entry_date or old_feed.session_number<>num) then
        raise exception 'This feeding belongs to another pond or date' using errcode='22023';
      end if;
      if exists(select 1 from public.pond_feed_entries where pond_id=pond.id and crop_id=crop and feed_date=entry_date and session_number=num and id<>entry_id) then
        raise exception 'Another feeding was added. Reload this date before saving.' using errcode='40001';
      end if;
      v_product:=item.feed_product_id;
      same:=old_feed.id is not null and old_feed.quantity_kg=qty and old_feed.inventory_product_id is not distinct from item_id and old_feed.feed_product_id=v_product;
      if old_feed.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from old_feed.updated_at and not same then
        raise exception 'This entry changed elsewhere. Reload before editing it.' using errcode='40001';
      end if;
      insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,inventory_product_id,entered_by)
      values(entry_id,pond.id,entry_date,num,coalesce(nullif(entry->>'session_label',''),'Feed '||num),v_product,qty,price,round(qty*price,2),item_id,auth.uid())
      on conflict(id) do update set feed_product_id=excluded.feed_product_id,quantity_kg=excluded.quantity_kg,unit_price_snapshot=excluded.unit_price_snapshot,
        cost_snapshot=excluded.cost_snapshot,inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=clock_timestamp();
      update public.pond_feed_day_details set fasting=false,entered_by=auth.uid() where pond_id=pond.id and crop_id=crop and feed_date=entry_date and fasting;
      dates:=array_append(dates,entry_date);
    else
      select * into old_treatment from public.pond_application_entries where id=entry_id;
      if old_treatment.id is not null and (old_treatment.pond_id<>pond.id or exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=old_treatment.id::text and l.crop_id is distinct from crop) or (old_treatment.preparation_id is not null and not public.pond_preparation_record_allowed(pond.id,old_treatment.preparation_id,crop,entry_date))) then
        raise exception 'This treatment belongs to another pond cycle' using errcode='22023';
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
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and crop_id=crop and activity_date=any(dates) and source_key='feed:'||pond.id||':'||activity_date;
  end if;
  -- Return reductions first. A product change can then use the returned stock
  -- in another entry in this same batch.
  for u in select * from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and crop_id=crop and activity_date=any(dates)) or (not p_feed and source_key=any(select 'treatment:'||id from unnest(saved_ids) id))) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into target_qty from public.pond_feed_entries where pond_id=pond.id and crop_id=crop and feed_date=u.activity_date and inventory_product_id=u.product_id;
    else
      select coalesce(sum(quantity),0) into target_qty from public.pond_application_entries where 'treatment:'||id=u.source_key and inventory_product_id=u.product_id;
    end if;
    if target_qty<u.quantity then perform public.resize_inventory_usage(u.id,target_qty); end if;
    if target_qty=0 then delete from public.inventory_usage where id=u.id; end if;
  end loop;
  for target in
    select 'feed:'||pond.id||':'||crop||':'||feed_date||':'||inventory_product_id as key,inventory_product_id as product_id,feed_date as date,sum(quantity_kg) as quantity
      from public.pond_feed_entries where p_feed and pond_id=pond.id and crop_id=crop and feed_date=any(dates) and inventory_product_id is not null group by feed_date,inventory_product_id
    union all
    select 'treatment:'||id,inventory_product_id,treatment_date,quantity from public.pond_application_entries where not p_feed and id=any(saved_ids) and inventory_product_id is not null
    order by product_id,key
  loop
    select * into u from public.inventory_usage where source_key=target.key;
    if u.id is null then
      insert into public.inventory_usage(product_id,pond_id,crop_id,preparation_id,activity_date,source,source_key,entered_by) values(target.product_id,pond.id,crop,(select a.preparation_id from public.pond_application_entries a where 'treatment:'||a.id=target.key),target.date,case when p_feed then 'Feed' else 'Treatment' end,target.key,auth.uid()) returning * into u;
    end if;
    update public.inventory_usage set activity_date=target.date where id=u.id;
    cost:=public.resize_inventory_usage(u.id,target.quantity);
    if p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and crop_id=crop and feed_date=target.date and inventory_product_id=target.product_id order by session_number loop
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
end $function$;

CREATE OR REPLACE FUNCTION public.delete_pond_record_entry(p_pond uuid, p_feed boolean, p_entry uuid, p_expected_revision timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds; old_feed public.pond_feed_entries; old_treatment public.pond_application_entries;
  crop uuid; day date; revision timestamptz; u public.inventory_usage; qty numeric;
  r record; cumulative numeric; allocated numeric; row_cost numeric; cost numeric;
  inventory_setting text; inline_setting text;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
  select * into pond from public.ponds where id=p_pond for update;
  crop:=public.current_pond_crop(p_pond);
  if p_feed is null or p_entry is null or pond.id is null or (p_feed and (pond.status is distinct from 'ACTIVE'
    or pond.stocking_date is null or not exists(select 1 from public.pond_crop_cycles where pond_id=pond.id and closed_at is null))) then
    raise exception 'Start an active pond cycle first' using errcode='22023'; end if;
  if p_feed then
    select * into old_feed from public.pond_feed_entries where id=p_entry;
    if not found then return; end if;
    if old_feed.pond_id<>pond.id or old_feed.crop_id is distinct from crop then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=old_feed.feed_date; revision:=old_feed.updated_at;
  else
    select * into old_treatment from public.pond_application_entries where id=p_entry;
    if not found then return; end if;
    if old_treatment.pond_id<>pond.id then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=coalesce(old_treatment.treatment_date,(old_treatment.application_date at time zone 'Asia/Kolkata')::date); revision:=old_treatment.updated_at;
  end if;
  if (p_feed and day<pond.stocking_date) or (not p_feed and (exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=p_entry::text and l.crop_id is distinct from (select id from public.pond_crop_cycles where pond_id=pond.id and closed_at is null)) or (old_treatment.preparation_id is not null and not public.pond_preparation_record_allowed(pond.id,old_treatment.preparation_id,(select id from public.pond_crop_cycles where pond_id=pond.id and closed_at is null),day)))) then raise exception 'Entry belongs to a previous pond cycle' using errcode='22023'; end if;
  if p_expected_revision is null or revision is distinct from p_expected_revision then
    raise exception 'This entry changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  -- Same lock order as Save and other Store writers: pond, products, usage/lots.
  perform 1 from public.inventory_products ip where ip.id in (
    select product_id from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and crop_id=crop and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry))) order by ip.id for update;
  inventory_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);
  if p_feed then
    delete from public.pond_feed_entries where id=p_entry;
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and crop_id=crop and activity_date=day and source_key='feed:'||pond.id||':'||day;
  else delete from public.pond_application_entries where id=p_entry;
  end if;
  for u in select * from public.inventory_usage where pond_id=pond.id and (
    (p_feed and source='Feed' and crop_id=crop and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry)) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into qty from public.pond_feed_entries where pond_id=pond.id and crop_id=crop and feed_date=day and inventory_product_id=u.product_id;
    else qty:=0; end if;
    cost:=public.resize_inventory_usage(u.id,qty);
    if qty=0 then delete from public.inventory_usage where id=u.id;
    elsif p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and crop_id=crop and feed_date=day and inventory_product_id=u.product_id order by session_number loop
        cumulative:=cumulative+r.quantity_kg; row_cost:=round(cost*cumulative/qty,2)-allocated; allocated:=allocated+row_cost;
        update public.pond_feed_entries set cost_snapshot=row_cost,unit_price_snapshot=round(cost/qty,2) where id=r.id;
      end loop;
    end if;
  end loop;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'RECORD_DELETED',case when p_feed then 'pond_feed_entry' else 'pond_application_entry' end,p_entry);
  perform set_config('aqualedger.inventory_write',inventory_setting,true);
  perform set_config('aqualedger.inline_record_write',inline_setting,true);
end $function$;

CREATE OR REPLACE FUNCTION public.save_inventory_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text, p_inventory_product uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; item public.inventory_products; u public.inventory_usage; crop uuid;
 v_inline_setting text; amounts numeric[]; i integer; cost numeric; allocated numeric:=0; cumulative numeric:=0; row_cost numeric; v_today date;
begin
 if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
 perform 1 from public.farms f join public.ponds q on q.farm_id=f.id where q.id=p_pond_id for update of f;
 select * into p from public.ponds where id=p_pond_id for update;
 crop:=public.current_pond_crop(p_pond_id);
 select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
 if p.status<>'ACTIVE' or p.stocking_date is null or p.total_stocked_pl<=0 or p_feed_date is null or p_feed_date<p.stocking_date or p_feed_date>v_today then raise exception 'Choose a feeding date during the active cycle'; end if;
 if p_total is null or p_total<=0 or p_total>999999999 or p_total<>round(p_total,3)
   or array_length(p_sessions,1) is distinct from 4 or array_ndims(p_sessions) is distinct from 1 or array_lower(p_sessions,1) is distinct from 1
   or exists(select 1 from unnest(p_sessions) q where q is null or q<0 or q>999999999 or q<>round(q,3))
   or p_feeding_time is null or p_notes is null or length(p_notes)>200 then raise exception 'Check feed quantities, time and notes'; end if;
 amounts:=p_sessions||(p_total-(select sum(q) from unnest(p_sessions) q));
 if amounts[5]<0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
 if (select count(distinct coalesce(inventory_product_id,feed_product_id)) from public.pond_feed_entries where pond_id=p.id and crop_id=crop and feed_date=p_feed_date)>1
   or exists(select 1 from public.pond_feed_entries where pond_id=p.id and crop_id=crop and feed_date=p_feed_date and session_number>4 and not(session_number=5 and session_label='Daily balance')) then raise exception 'Use Daily records for this multi-product day'; end if;
 select * into u from public.inventory_usage where pond_id=p.id and crop_id=crop and source='Feed' and activity_date=p_feed_date for update;
 -- Lock products in a stable order when switching products.
 perform 1 from public.inventory_products where id in (u.product_id,p_inventory_product) order by id for update;
 v_inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
 perform set_config('aqualedger.inline_record_write','yes',true);
 perform set_config('aqualedger.inventory_write','yes',true);
 if u.id is not null and u.product_id is distinct from p_inventory_product then
   perform public.resize_inventory_usage(u.id,0); delete from public.inventory_usage where id=u.id; u.id:=null;
 end if;
 if p_inventory_product is null then
   -- Switching to an external product restores farm stock, then records external feed.
   if u.id is null and exists(select 1 from public.pond_feed_entries where pond_id=p.id and crop_id=crop and feed_date=p_feed_date and inventory_product_id is not null) then
     delete from public.pond_feed_entries where pond_id=p.id and crop_id=crop and feed_date=p_feed_date;
   end if;
   perform public.save_daily_feed_record(p.id,p_feed_date,p_feed_product_id,p_sessions,p_total,p_feeding_time,false,p_notes);
 else
   select * into item from public.inventory_products where id=p_inventory_product and farm_id=p.farm_id and category='Feed';
   if item.id is null then raise exception 'Choose feed from this farm inventory'; end if;
   select id into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
   if crop is null then raise exception 'Start a cycle before using inventory'; end if;
   if u.id is null then
     insert into public.inventory_usage(product_id,pond_id,crop_id,activity_date,source,source_key,entered_by)
     values(item.id,p.id,crop,p_feed_date,'Feed','feed:'||p.id||':'||crop||':'||p_feed_date||':'||item.id,auth.uid()) returning * into u;
   end if;
   cost:=public.resize_inventory_usage(u.id,p_total);
   -- Allocate cents across sessions with the final session carrying the remainder.
   for i in 1..5 loop
     if amounts[i]>0 then
       cumulative:=cumulative+amounts[i];
       row_cost:=round(cost*cumulative/p_total,2)-allocated;
       allocated:=allocated+row_cost;
       insert into public.pond_feed_entries(pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,
         unit_price_snapshot,cost_snapshot,inventory_product_id,entered_by)
       values(p.id,p_feed_date,i,case when i=5 then 'Daily balance' else 'Feed '||i end,item.feed_product_id,amounts[i],round(cost/p_total,2),row_cost,item.id,auth.uid())
       on conflict(pond_id,crop_id,feed_date,session_number) do update set session_label=excluded.session_label,feed_product_id=excluded.feed_product_id,
         quantity_kg=excluded.quantity_kg,unit_price_snapshot=excluded.unit_price_snapshot,cost_snapshot=excluded.cost_snapshot,
         inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=now();
     else delete from public.pond_feed_entries where pond_id=p.id and crop_id=crop and feed_date=p_feed_date and session_number=i; end if;
   end loop;
   insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by)
     values(p.id,p_feed_date,p_feeding_time,false,btrim(p_notes),auth.uid())
     on conflict(pond_id,crop_id,feed_date) do update set feeding_time=excluded.feeding_time,fasting=false,notes=excluded.notes,entered_by=auth.uid();
 end if;
 perform set_config('aqualedger.inline_record_write',v_inline_setting,true);
 perform set_config('aqualedger.inventory_write','',true);
end $function$;

CREATE OR REPLACE FUNCTION public.save_daily_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_fasting boolean, p_notes text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_stocking_date date;
  v_today date;
  v_status text;
  v_total_stocked_pl bigint;
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select p.stocking_date, p.status::text, p.total_stocked_pl,
         (now() at time zone f.timezone)::date
    into v_stocking_date, v_status, v_total_stocked_pl, v_today
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = p_pond_id
    for update of p;
  if v_status is distinct from 'ACTIVE' or v_stocking_date is null
      or coalesce(v_total_stocked_pl, 0) <= 0 or p_feed_date is null
      or p_feed_date < v_stocking_date or p_feed_date > v_today then
    raise exception 'Choose a feeding date during the active cycle'
      using errcode = '22023';
  end if;
  if p_feeding_time is null or p_fasting is null or p_notes is null
      or length(p_notes) > 200 then
    raise exception 'Check feeding time and notes' using errcode = '22023';
  end if;
  if not p_fasting then
    perform public.record_daily_feed(
      p_pond_id, p_feed_date, p_feed_product_id, p_sessions, p_total
    );
  elsif coalesce(p_total, 0) <> 0 or exists (
    select 1 from unnest(p_sessions) q where coalesce(q, 0) <> 0
  ) then
    raise exception 'A fasting day cannot contain feed' using errcode = '22023';
  end if;
  if p_fasting and exists (
    select 1 from public.pond_feed_entries
    where pond_id = p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date = p_feed_date
  ) then
    raise exception 'Remove feed before marking a fasting day'
      using errcode = '22023';
  end if;
  insert into public.pond_feed_day_details(
    pond_id, feed_date, feeding_time, fasting, notes, entered_by
  ) values (
    p_pond_id, p_feed_date, p_feeding_time, p_fasting, btrim(p_notes), auth.uid()
  ) on conflict (pond_id, crop_id, feed_date) do update set
    feeding_time = excluded.feeding_time,
    fasting = excluded.fasting,
    notes = excluded.notes,
    entered_by = auth.uid();
end $function$;

create or replace function public.delete_feed(p_pond_id uuid,p_feed_date date,p_session_number integer) returns void
language plpgsql security definer set search_path='' as $$
declare e public.pond_feed_entries;
begin
 if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
 select * into e from public.pond_feed_entries where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date and session_number=p_session_number;
 if found then perform public.delete_pond_record_entry(p_pond_id,true,e.id,e.updated_at); end if;
end $$;

CREATE OR REPLACE FUNCTION public.protect_inline_feed_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p uuid; d date;
begin
  if coalesce(current_setting('aqualedger.inline_record_write',true),'')='yes' then
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
  if tg_op='DELETE' then p:=old.pond_id;d:=old.feed_date;else p:=new.pond_id;d:=new.feed_date;end if;
  if exists(select 1 from public.inventory_usage u where u.pond_id=p and u.source='Feed' and u.activity_date=d and u.crop_id=coalesce((case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end->>'crop_id')::uuid,public.current_pond_crop(p))) then
    raise exception 'Use the updated Add feed page to change this day and keep Store quantities correct.' using errcode='22023';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.reprice_inventory_receipt(p_receipt uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.inventory_receipts; u public.inventory_usage; e record; crop uuid;
  v_rate numeric; v_cost numeric; v_cumulative numeric; v_allocated numeric; v_row_cost numeric;
begin
  select * into strict r from public.inventory_receipts where id=p_receipt;
  v_rate:=coalesce(r.frozen_unit_cost,r.total_cost/r.quantity);
  update public.inventory_allocations set unit_cost=v_rate where receipt_id=r.id;
  update public.inventory_removal_allocations set unit_cost=v_rate where receipt_id=r.id;
  update public.inventory_removals m set cost=(select round(sum(a.quantity*a.unit_cost),2)
    from public.inventory_removal_allocations a where a.removal_id=m.id)
    where m.id in (select removal_id from public.inventory_removal_allocations where receipt_id=r.id);
  perform set_config('aqualedger.inventory_write','yes',true);
  for u in select x.* from public.inventory_usage x where x.id in
    (select usage_id from public.inventory_allocations where receipt_id=r.id) order by x.id for update
  loop
    select round(coalesce(sum(quantity*unit_cost),0),2) into v_cost from public.inventory_allocations where usage_id=u.id;
    update public.inventory_usage set cost=v_cost where id=u.id;
    if u.source='Feed' then
      v_cumulative:=0;v_allocated:=0;
      for e in select * from public.pond_feed_entries where pond_id=u.pond_id and crop_id=u.crop_id and feed_date=u.activity_date
        and inventory_product_id=u.product_id order by session_number,id for update
      loop
        v_cumulative:=v_cumulative+e.quantity_kg;
        v_row_cost:=round(v_cost*v_cumulative/nullif(u.quantity,0),2)-v_allocated;
        v_allocated:=v_allocated+v_row_cost;
        update public.pond_feed_entries set cost_snapshot=v_row_cost,unit_price_snapshot=round(v_cost/nullif(u.quantity,0),2),
          updated_at=clock_timestamp() where id=e.id;
      end loop;
      if v_cumulative<>u.quantity then raise exception 'Feed ledger quantity mismatch. Reopen the affected feed day before correcting this price' using errcode='22023'; end if;
    else
      update public.pond_application_entries set amount=v_cost,updated_at=clock_timestamp() where 'treatment:'||id=u.source_key;
      if not found then raise exception 'Treatment ledger record is missing. Contact support before correcting this price' using errcode='22023'; end if;
    end if;
  end loop;
  perform set_config('aqualedger.inventory_write','',true);
  for crop in select distinct x.crop_id from public.inventory_usage x join public.inventory_allocations a on a.usage_id=x.id
    where a.receipt_id=r.id loop
    perform public.reconcile_store_costs_after_reprice(crop);
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.get_pond_cycle_financials(p_pond uuid)
 RETURNS TABLE(feed_cost numeric, application_cost numeric, other_expenses numeric, total_expenditure numeric, estimated_stock_value numeric, transportation_cost numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode = '42501';
  end if;
  return query
  with crop as (
    select c.*, f.timezone from public.pond_crop_cycles c
      join public.ponds p on p.id = c.pond_id
      join public.farms f on f.id = p.farm_id
      where c.pond_id = p_pond order by (c.closed_at is null) desc,c.stocking_date desc,c.created_at desc,c.id desc limit 1
  ), physical as (
    select
      (select coalesce(sum(f.cost_snapshot), 0) from public.pond_feed_entries f
        where f.pond_id = p_pond and f.inventory_product_id is not null and f.crop_id=(select id from crop)
        and f.feed_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and a.inventory_product_id is not null and exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=a.id::text and l.crop_id=(select id from crop))
        and coalesce(a.treatment_date, (a.application_date at time zone (select timezone from crop))::date)
          <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) application_amount
  ), expenses as (
    select coalesce(sum(e.amount), 0) other_amount,
      coalesce(sum(e.amount) filter (where lower(e.category) like '%transport%'), 0) transport_amount
    from public.manual_expenses e where e.pond_id = p_pond
      and (e.preparation_id is null or e.crop_id=(select id from crop)) and (e.crop_id is null or e.crop_id=(select id from crop)) and (
      not exists (select 1 from crop) or
      (e.expense_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)
        and (e.crop_id=(select id from crop) or e.expense_date >= (select stocking_date from crop) or
          not exists (select 1 from public.pond_crop_cycles old
            where old.pond_id = p_pond and old.stocking_date < (select stocking_date from crop))))
    )
  ), inbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.destination_crop_id = (select id from crop)
  ), outbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.source_crop_id = (select id from crop)
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount - outbound.application_amount)::numeric,
    (expenses.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + expenses.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount - outbound.other_amount)::numeric,
    public.get_live_pond_stock_value(p_pond),
    (expenses.transport_amount + inbound.transport_amount - outbound.transport_amount)::numeric
  from physical cross join expenses cross join inbound cross join outbound
    ;
end $function$;

CREATE OR REPLACE FUNCTION public.get_inventory_pond_usage(p_farm uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.stocking_date desc,s.pond_name) from (
 select c.id,c.pond_id,p.name pond_name,c.stocking_date,c.closed_at,
   coalesce((select sum(e.cost_snapshot) from public.pond_feed_entries e where e.pond_id=p.id and e.inventory_product_id is not null and e.crop_id=c.id
     and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone f.timezone)::date)),0)
   +coalesce((select sum(e.amount) from public.pond_application_entries e where e.pond_id=p.id and e.inventory_product_id is not null
     and exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=e.id::text and l.crop_id=c.id)
     and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)<=(c.closed_at at time zone f.timezone)::date)),0) total_cost
 from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
 where p.farm_id=p_farm and public.can_view_pond_financials(p.id)) s),'[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.capture_pond_cycle_record_link()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_row jsonb; v_key text; v_crop uuid; v_pond uuid; v_day date; v_timezone text;
begin
  v_row:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
  if tg_op<>'DELETE' and nullif(v_row->>'preparation_id','') is not null and exists(select 1 from public.pond_preparations where id=(v_row->>'preparation_id')::uuid and crop_id is null) then return new; end if;
  v_key:=coalesce(v_row->>'id',(v_row->>'pond_id')||':'||(v_row->>'crop_id')||':'||(v_row->>'feed_date'));
  if tg_op='DELETE' then
    delete from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key;
    return old;
  end if;
  if exists(select 1 from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key) then
    if tg_table_name='pond_feed_entries' and tg_op='UPDATE' and
      ((to_jsonb(old)->>'feed_product_id') is distinct from (v_row->>'feed_product_id') or
       (to_jsonb(old)->>'inventory_product_id') is distinct from (v_row->>'inventory_product_id')) then
      update public.pond_cycle_record_links
      set display_name_snapshot=public.pond_cycle_feed_display_name(
        nullif(v_row->>'feed_product_id','')::uuid,nullif(v_row->>'inventory_product_id','')::uuid)
      where source_table=tg_table_name and record_id=v_key;
    end if;
    if tg_table_name='pond_application_entries' and tg_op='UPDATE' and
      (to_jsonb(old)->>'inventory_product_id') is distinct from (v_row->>'inventory_product_id') then
      update public.pond_cycle_record_links
      set category_snapshot=public.pond_cycle_application_category(
        nullif(v_row->>'inventory_product_id','')::uuid,(v_row->>'pond_id')::uuid),
        category_snapshot_captured=true
      where source_table=tg_table_name and record_id=v_key;
    end if;
    return new;
  end if;
  v_pond:=(v_row->>'pond_id')::uuid;
  v_crop:=coalesce(nullif(v_row->>'crop_id','')::uuid,(select crop_id from public.pond_preparations where id=nullif(v_row->>'preparation_id','')::uuid));
  if v_crop is null and tg_op='INSERT' then
    select id into v_crop from public.pond_crop_cycles where pond_id=v_pond and closed_at is null;
  end if;
  if v_crop is null then
    select f.timezone into v_timezone from public.ponds p join public.farms f on f.id=p.farm_id where p.id=v_pond;
    v_day:=coalesce(nullif(v_row->>'feed_date','')::date,nullif(v_row->>'treatment_date','')::date,
      nullif(v_row->>'sample_date','')::date,nullif(v_row->>'expense_date','')::date,
      nullif(v_row->>'harvest_date','')::date,(nullif(v_row->>'application_date','')::timestamptz at time zone v_timezone)::date);
    v_crop:=public.resolve_legacy_pond_record_crop(v_pond,v_day,nullif(v_row->>'created_at','')::timestamptz,tg_table_name='manual_expenses');
  end if;
  if v_crop is not null then
    insert into public.pond_cycle_record_links(source_table,record_id,crop_id,display_name_snapshot,category_snapshot,category_snapshot_captured)
    values(tg_table_name,v_key,v_crop,case when tg_table_name='pond_feed_entries' then
      public.pond_cycle_feed_display_name(nullif(v_row->>'feed_product_id','')::uuid,
        nullif(v_row->>'inventory_product_id','')::uuid) end,
      case when tg_table_name='pond_application_entries' then
        coalesce(v_row->>'preparation_category_snapshot', public.pond_cycle_application_category(nullif(v_row->>'inventory_product_id','')::uuid,v_pond)) end,
      tg_table_name='pond_application_entries')
      on conflict(source_table,record_id) do nothing;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.protect_pond_cycle_history_record()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_old jsonb;v_new jsonb;v_key text;v_crop uuid;
begin
 if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
 v_old:=to_jsonb(old); v_new:=case when tg_op='UPDATE' then to_jsonb(new) else v_old end;
 v_key:=coalesce(v_old->>'id',(v_old->>'pond_id')||':'||(v_old->>'crop_id')||':'||(v_old->>'feed_date'));
 v_crop:=nullif(v_old->>'crop_id','')::uuid;
 if v_crop is null then select crop_id into v_crop from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key; end if;
 if tg_op='UPDATE' and ((v_new->>'pond_id') is distinct from (v_old->>'pond_id')
    or coalesce(v_new->>'id',(v_new->>'pond_id')||':'||(v_new->>'crop_id')||':'||(v_new->>'feed_date')) is distinct from v_key
    or (nullif(v_new->>'crop_id','') is not null and nullif(v_new->>'crop_id','')::uuid is distinct from v_crop)) then
   raise exception 'History records cannot move to another pond or cycle' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.record_feed(p_pond_id uuid, p_feed_date date, p_session_number integer, p_feed_product_id uuid, p_quantity_kg numeric, p_session_label text DEFAULT NULL::text, p_idempotency_key uuid DEFAULT gen_random_uuid())
 RETURNS pond_feed_entries
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_entry public.pond_feed_entries; v_price numeric; v_existing public.pond_feed_entries; v_today date; v_stocking_date date; v_timezone text; v_status public.pond_status;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select p.stocking_date,p.status,f.timezone,(now() at time zone f.timezone)::date
    into v_stocking_date,v_status,v_timezone,v_today
    from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond_id for update of p;
  if v_status<>'ACTIVE' or v_stocking_date is null or p_feed_date is null
      or p_feed_date<v_stocking_date or p_feed_date>v_today then
    raise exception 'Choose a feeding date during the active cycle' using errcode='22023';
  end if;
  if p_session_number is null or p_session_number<=0 or p_quantity_kg is null
      or p_quantity_kg<=0 or p_quantity_kg>999999999 or p_quantity_kg<>round(p_quantity_kg,3)
      or p_idempotency_key is null then
    raise exception 'Enter a valid session and positive feed quantity' using errcode='22023';
  end if;
  select * into v_existing from public.pond_feed_entries
    where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date and session_number=p_session_number for update;
  if not exists(select 1 from public.feed_products where id=p_feed_product_id and active)
      and not exists(select 1 from public.pond_feed_entries
        where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date
          and feed_product_id=p_feed_product_id) then
    raise exception 'Choose an active feed product' using errcode='22023';
  end if;

  if found and v_existing.feed_product_id=p_feed_product_id then
    v_price := v_existing.unit_price_snapshot;
  else
    select fp.price_per_kg into v_price
    from public.feed_prices fp
    where fp.feed_product_id=p_feed_product_id
      and fp.effective_from < ((p_feed_date+1)::timestamp at time zone v_timezone)
      and (fp.effective_to is null or fp.effective_to > (p_feed_date::timestamp at time zone v_timezone))
    order by fp.effective_from desc limit 1;
    if v_price is null then raise exception 'No effective feed price exists for this product/date'; end if;
  end if;

  insert into public.pond_feed_entries(
    pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,entered_by,client_idempotency_key
  ) values(
    p_pond_id,p_feed_date,p_session_number,p_session_label,p_feed_product_id,p_quantity_kg,v_price,auth.uid(),p_idempotency_key
  ) on conflict(pond_id,crop_id,feed_date,session_number) do update set
    session_label=coalesce(excluded.session_label,pond_feed_entries.session_label),
    feed_product_id=excluded.feed_product_id,
    quantity_kg=excluded.quantity_kg,
    unit_price_snapshot=v_price,
    entered_by=auth.uid(),
    updated_at=now()
  returning * into v_entry;

  -- Adding feed clears a previous fasting marker in the same transaction.
  update public.pond_feed_day_details set fasting=false,entered_by=auth.uid()
    where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date and fasting;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when v_existing.id is null then 'FEED_RECORDED' else 'FEED_CORRECTED' end,'pond_feed_entry',v_entry.id,to_jsonb(v_entry));
  return v_entry;
end $function$;

CREATE OR REPLACE FUNCTION public.record_daily_feed(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.ponds; amounts numeric[]; i integer; old public.pond_feed_entries; v_today date;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if p.status <> 'ACTIVE' or p.stocking_date is null or p.total_stocked_pl <= 0 then raise exception 'Start a cycle before recording feed'; end if;
  if p_feed_date is null or p_feed_date < p.stocking_date or p_feed_date > v_today then raise exception 'Choose a feeding date during the active cycle'; end if;
  if p_total is null or p_total <= 0 or p_total > 999999999 or p_total <> round(p_total,3)
      or array_length(p_sessions,1) is distinct from 4 or array_ndims(p_sessions) is distinct from 1
      or array_lower(p_sessions,1) is distinct from 1 then raise exception 'Enter four optional sessions and a positive daily total'; end if;
  if exists(select 1 from unnest(p_sessions) q where q is null or q < 0 or q > 999999999 or q <> round(q,3)) then
    raise exception 'Invalid feed quantity'; end if;
  if not exists(select 1 from public.feed_products where id=p_feed_product_id and active)
      and not exists(select 1 from public.pond_feed_entries
        where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date
          and feed_product_id=p_feed_product_id) then
    raise exception 'Choose an active feed product' using errcode='22023';
  end if;
  amounts := p_sessions || (p_total-(select sum(q) from unnest(p_sessions) q));
  if amounts[5] < 0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
  perform 1 from public.pond_feed_entries where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date for update;
  if (select count(distinct feed_product_id) from public.pond_feed_entries where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date)>1
      or exists(select 1 from public.pond_feed_entries where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date
        and session_number>4 and not (session_number=5 and session_label is not distinct from 'Daily balance')) then
    raise exception 'Use Daily records to edit this day with multiple products or extra sessions'; end if;
  -- Update positive sessions before removing zero sessions. A correction can
  -- retain a product that was deactivated after it was fed on this date.
  for i in 1..5 loop
    if amounts[i]>0 then
      perform public.record_feed(p_pond_id,p_feed_date,i,p_feed_product_id,amounts[i],
        case when i=5 then 'Daily balance' else 'Feed '||i end);
    end if;
  end loop;
  for old in select * from public.pond_feed_entries where pond_id=p_pond_id and crop_id=public.current_pond_crop(p_pond_id) and feed_date=p_feed_date loop
    if amounts[old.session_number]=0 then perform public.delete_feed(p_pond_id,p_feed_date,old.session_number); end if;
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.refresh_feed_derived_biomass(p_pond uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.ponds; crop public.pond_crop_cycles;
  c public.count_samples; previous public.count_samples;
  latest public.pond_metric_snapshots;
  stock record;
  farm_timezone text; today date; basis_day date; feed_day date;
  doc integer; age integer; method text; waiting_for text;
  w numeric; rate numeric; feed numeric; biomass numeric;
  population bigint; survival numeric; daily_growth numeric;
  total_feed numeric; feed_complete boolean;
begin
  select * into p from public.ponds where id=p_pond and status='ACTIVE';
  if not found or p.stocking_date is null or p.total_stocked_pl<=0 then return; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_pond::text,1831));
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  doc:=today-coalesce(p.culture_origin_date,p.stocking_date);
  if doc<0 then return; end if;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond
    order by (closed_at is null) desc,stocking_date desc,created_at desc,id desc limit 1;
  select * into stock from public.pond_insights_stock(p_pond,today);
  select * into c from public.count_samples
    where pond_id=p_pond and exists(select 1 from public.pond_cycle_record_links l where l.source_table='count_samples' and l.record_id=public.count_samples.id::text and l.crop_id=crop.id) and sample_date between p.stocking_date and today
    order by sample_date desc,created_at desc,id desc limit 1;

  basis_day:=today;
  if doc<=25 then method:='DENSITY_DOC';
  elsif doc<=30 or (doc<=45 and c.id is null) then method:='DENSITY_FEED';
  else method:='YESTERDAY_FEED'; end if;

  if method in ('DENSITY_DOC','DENSITY_FEED') then
    if p.species='VANNAMEI' and p.area_square_meters>0 and stock.available_pl>0 then
      w:=public.pond_insights_weight((stock.available_pl*0.95/p.area_square_meters)::numeric,doc);
    end if;
    if w is null then waiting_for:='GROWTH_MODEL'; end if;
  elsif c.id is not null then
    w:=1000.0/c.count_value;
    age:=today-c.sample_date;
    -- Search for the last valid estimate of THIS exact count and stock state.
    -- A newer waiting placeholder must not hide a usable dated estimate.
    select m.* into latest from public.pond_metric_snapshots m
    where m.pond_id=p_pond and m.estimated_biomass_kg is not null
      and not coalesce((m.calculation_payload_json->>'sampling_invalidated')::boolean,false)
      and (stock.last_shift_date is null or (m.calculation_payload_json->>'feed_date')::date>stock.last_shift_date)
      and m.latest_count_sample_id=c.id
      and m.calculated_at>=coalesce(crop.created_at,p.stocking_date::timestamp at time zone farm_timezone)
      and (m.calculation_payload_json->>'count_value')::numeric=c.count_value
      and case when m.calculation_payload_json->>'count_updated_at' is null
        then m.calculated_at>=c.updated_at
        else (m.calculation_payload_json->>'count_updated_at')::timestamptz=c.updated_at end
      and coalesce((m.calculation_payload_json->>'count_sample_date')::date,
            (m.calculated_at at time zone farm_timezone)::date-
              (m.calculation_payload_json->>'count_age_days')::integer)=c.sample_date
      and (m.calculation_payload_json->>'crop_id' is null or
           m.calculation_payload_json->>'crop_id'=crop.id::text)
      and case when m.calculation_payload_json->>'stock_signature' is not null then
            m.calculation_payload_json->>'stock_signature'=stock.stock_signature and
            (m.calculation_payload_json->>'available_pl')::bigint=stock.available_pl
          else stock.shifted_pl=0 and
            (m.calculation_payload_json->>'total_stocked_pl')::bigint=stock.original_pl and not exists(
            select 1 from public.pond_nursery_transfers t where t.destination_crop_id=crop.id)
          end
    order by m.calculated_at desc,m.id desc limit 1;
    if age>5 and latest.id is not null then return; end if;
    if age>5 then
      basis_day:=greatest(c.sample_date,p.stocking_date+1,stock.last_shift_date+2);
    end if;
  else waiting_for:='COUNT'; end if;

  if method='DENSITY_DOC' then
    biomass:=stock.available_pl*0.95*w/1000;
    population:=case when w is not null then round(stock.available_pl*0.95) end;
    survival:=case when w is not null then 95 end;
  else
    if p.species='VANNAMEI' then rate:=public.pond_insights_feed_percent(w);
    else
      select r.feed_percent into rate from public.feed_rules r
      where r.species=p.species and r.active and r.effective_from<=now()
        and (r.effective_to is null or r.effective_to>now())
        and w>=r.min_abw_g and w<r.max_abw_g
      order by r.version desc,r.effective_from desc limit 1;
    end if;
    -- Current estimates prefer today's recorded total. A recorded fasting day
    -- is explicitly zero, so it must not borrow a positive total from yesterday.
    -- Keep the established method identifier for exact-count snapshot matching;
    -- feed_date identifies the actual chosen day in both current and old clients.
    if coalesce(age,0)<=5 then
      foreach feed_day in array array[today,today-1] loop
        -- Arrival/shift-day feed is eligible, but feed before the most recent
        -- outward shift describes a different population in this physical pond.
        if feed_day>=p.stocking_date and
           (stock.last_shift_date is null or feed_day>stock.last_shift_date) then
          select sum(e.quantity_kg) into feed from public.pond_feed_entries e
            join public.pond_cycle_record_links l on l.source_table='pond_feed_entries'
              and l.record_id=e.id::text and l.crop_id=crop.id
            where e.pond_id=p_pond and e.feed_date=feed_day;
          if feed is null and exists(
            select 1 from public.pond_feed_day_details d
              join public.pond_cycle_record_links l on l.source_table='pond_feed_day_details'
                and l.record_id=d.pond_id::text||':'||d.crop_id::text||':'||d.feed_date::text and l.crop_id=crop.id
            where d.pond_id=p_pond and d.feed_date=feed_day and d.fasting
          ) then feed:=0; end if;
        end if;
        exit when feed is not null;
      end loop;
    else
      -- A stale count without a retained estimate reconstructs its historical
      -- basis from the previous day, preserving the existing dated/FCR policy.
      feed_day:=basis_day-1;
      if basis_day<=today and feed_day>=p.stocking_date and
         (stock.last_shift_date is null or feed_day>stock.last_shift_date) then
        select sum(e.quantity_kg) into feed from public.pond_feed_entries e
          join public.pond_cycle_record_links l on l.source_table='pond_feed_entries'
            and l.record_id=e.id::text and l.crop_id=crop.id
          where e.pond_id=p_pond and e.feed_date=feed_day;
      end if;
    end if;
    if feed is not null and rate>0 and stock.available_pl>0 then
      biomass:=feed/(rate/100);
      population:=round(biomass*1000/w);
      survival:=population*100.0/stock.available_pl;
    elsif latest.id is not null then return;
    elsif waiting_for is null then
      waiting_for:=case when w is null then 'COUNT'
                        when rate is null then 'FEED_RULE'
                        else 'YESTERDAY_FEED' end;
    end if;
  end if;

  if c.id is not null then
    select * into previous from public.count_samples
      where pond_id=p_pond and exists(select 1 from public.pond_cycle_record_links l where l.source_table='count_samples' and l.record_id=public.count_samples.id::text and l.crop_id=crop.id) and sample_date>=p.stocking_date and sample_date<c.sample_date
      order by sample_date desc,created_at desc,id desc limit 1;
    if previous.id is not null then
      daily_growth:=(1000.0/c.count_value-1000.0/previous.count_value)/(c.sample_date-previous.sample_date);
    end if;
  end if;
  select t.total_kg,t.complete into total_feed,feed_complete
    from public.pond_insights_total_feed(p_pond,basis_day) t;
  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,average_daily_feed_kg,
    estimated_biomass_kg,estimated_population,estimated_survival_percent,
    daily_growth_g,weekly_growth_g,fcr,rule_version,calculation_payload_json
  ) values (
    p_pond,clock_timestamp(),case when method='YESTERDAY_FEED' then c.id end,
    case when feed is not null then 1 else 0 end,feed,biomass,population,survival,
    daily_growth,daily_growth*7,
    case when feed_complete and biomass>0 then total_feed/biomass end,20261018,
    jsonb_build_object(
      'protocol_revision',3,'crop_id',crop.id,'method',method,'doc',doc,
      'assumed_survival_percent',case when method='DENSITY_DOC' then 95 end,
      'average_body_weight_g',w,'feed_percent',rate,
      'count_value',case when method='YESTERDAY_FEED' then c.count_value end,
      'count_sample_date',case when method='YESTERDAY_FEED' then c.sample_date end,
      'count_updated_at',case when method='YESTERDAY_FEED' then c.updated_at end,
      'count_age_days',age,'feed_date',feed_day,'basis_date',basis_day,
      'feed_valid_from',greatest(p.stocking_date,stock.last_shift_date+1),
      'fcr_basis_date',basis_day,'fcr_feed_kg',total_feed,
      'fcr_feed_complete',feed_complete,'fcr_frozen',coalesce(age>5,false),
      'total_stocked_pl',stock.original_pl,'available_pl',stock.available_pl,
      'shifted_pl',stock.shifted_pl,'stock_signature',stock.stock_signature,
      'last_shift_date',stock.last_shift_date,'total_feed_kg',total_feed,
      'total_feed_complete',feed_complete,'species',p.species,'waiting_for',waiting_for
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION public.save_manual_feed_record(p_pond_id uuid, p_feed_date date, p_brand text, p_feed_size integer, p_price_per_kg numeric, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds;
  usage public.inventory_usage;
  product public.feed_products;
  today date;
  amounts numeric[];
  i integer;
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select * into pond from public.ponds where id = p_pond_id for update;
  select (now() at time zone timezone)::date into today
    from public.farms where id = pond.farm_id;
  if pond.status is distinct from 'ACTIVE' or pond.stocking_date is null
      or coalesce(pond.total_stocked_pl, 0) <= 0 or p_feed_date is null
      or p_feed_date < pond.stocking_date or p_feed_date > today then
    raise exception 'Choose a feeding date during the active cycle';
  end if;
  if p_brand is null or length(btrim(p_brand)) not between 1 and 120
      or p_feed_size is null or p_feed_size not between 1 and 5
      or p_price_per_kg is null or p_price_per_kg < 0
      or p_price_per_kg > 9999999999.99
      or p_price_per_kg <> round(p_price_per_kg, 2)
      or p_total is null or p_total <= 0 or p_total > 999999999
      or p_total <> round(p_total, 3)
      or array_length(p_sessions, 1) is distinct from 4
      or array_ndims(p_sessions) is distinct from 1
      or array_lower(p_sessions, 1) is distinct from 1
      or exists (select 1 from unnest(p_sessions) q
        where q is null or q < 0 or q > 999999999 or q <> round(q, 3))
      or p_feeding_time is null or p_notes is null or length(p_notes) > 200 then
    raise exception 'Check manual feed brand, size, price, quantities, time and notes';
  end if;
  amounts := p_sessions || (p_total - (select sum(q) from unnest(p_sessions) q));
  if amounts[5] < 0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
  if (select count(distinct feed_product_id) from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date) > 1
      or exists (select 1 from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number > 4
          and not (session_number = 5 and session_label = 'Daily balance')) then
    raise exception 'Use Daily records for this multi-product day';
  end if;

  insert into public.feed_products(brand, product_name, stage, active)
    values (btrim(p_brand), 'Feed ' || p_feed_size || ' (manual)', 'FARMER_MANUAL', false)
    on conflict (brand, product_name) do nothing;
  select * into product from public.feed_products
    where brand = btrim(p_brand) and product_name = 'Feed ' || p_feed_size || ' (manual)';
  if product.stage is distinct from 'FARMER_MANUAL' then
    raise exception 'This product belongs to the admin catalog. Choose it from Feed Product.';
  end if;

  -- Switching Stock Yes to a manual product restores the old allocation in
  -- this same transaction before replacing that day's feed.
  select * into usage from public.inventory_usage
    where source_key = 'feed:' || pond.id || ':' || p_feed_date for update;
  if usage.id is not null then
    perform 1 from public.inventory_products where id = usage.product_id for update;
    perform public.resize_inventory_usage(usage.id, 0);
    delete from public.inventory_usage where id = usage.id;
  end if;
  perform set_config('aqualedger.inventory_write', 'yes', true);
  for i in 1..5 loop
    if amounts[i] > 0 then
      insert into public.pond_feed_entries(
        pond_id, feed_date, session_number, session_label, feed_product_id,
        quantity_kg, unit_price_snapshot, cost_snapshot, inventory_product_id, entered_by
      ) values (
        pond.id, p_feed_date, i, case when i = 5 then 'Daily balance' else 'Feed ' || i end,
        product.id, amounts[i], p_price_per_kg, round(amounts[i] * p_price_per_kg, 2), null, auth.uid()
      ) on conflict(pond_id,crop_id,feed_date,session_number) do update set
        session_label = excluded.session_label, feed_product_id = excluded.feed_product_id,
        quantity_kg = excluded.quantity_kg, unit_price_snapshot = excluded.unit_price_snapshot,
        cost_snapshot = excluded.cost_snapshot, inventory_product_id = null,
        entered_by = auth.uid(), updated_at = now();
    else
      delete from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number = i;
    end if;
  end loop;
  insert into public.pond_feed_day_details(pond_id, feed_date, feeding_time, fasting, notes, entered_by)
    values (pond.id, p_feed_date, p_feeding_time, false, btrim(p_notes), auth.uid())
    on conflict(pond_id,crop_id,feed_date) do update set
      feeding_time = excluded.feeding_time, fasting = false,
      notes = excluded.notes, entered_by = auth.uid();
  perform set_config('aqualedger.inventory_write', '', true);
  return product.id;
end $function$;

CREATE OR REPLACE FUNCTION public.save_named_feed_record(p_pond_id uuid, p_feed_date date, p_feed_name text, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds;
  usage public.inventory_usage;
  product public.feed_products;
  today date;
  amounts numeric[];
  i integer;
  previous_price numeric;
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select * into pond from public.ponds where id = p_pond_id for update;
  select (now() at time zone timezone)::date into today
    from public.farms where id = pond.farm_id;
  if pond.status is distinct from 'ACTIVE' or pond.stocking_date is null
      or coalesce(pond.total_stocked_pl, 0) <= 0 or p_feed_date is null
      or p_feed_date < pond.stocking_date or p_feed_date > today then
    raise exception 'Choose a feeding date during the active cycle';
  end if;
  if p_feed_name is null or length(btrim(p_feed_name)) not between 1 and 120
      or p_total is null or p_total <= 0 or p_total > 999999999
      or p_total <> round(p_total, 3)
      or array_length(p_sessions, 1) is distinct from 4
      or array_ndims(p_sessions) is distinct from 1
      or array_lower(p_sessions, 1) is distinct from 1
      or exists (select 1 from unnest(p_sessions) q
        where q is null or q < 0 or q > 999999999 or q <> round(q, 3))
      or p_feeding_time is null or p_notes is null or length(p_notes) > 200 then
    raise exception 'Check Feed Name, quantities, time and notes';
  end if;
  amounts := p_sessions || (p_total - (select sum(q) from unnest(p_sessions) q));
  if amounts[5] < 0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
  if (select count(distinct feed_product_id) from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date) > 1
      or exists (select 1 from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number > 4
          and not (session_number = 5 and session_label = 'Daily balance')) then
    raise exception 'Use Daily records for this multi-product day';
  end if;

  -- Preserve a recorded price when correcting the same manual feed.
  -- New names, dates, and inventory switches have no invented cost.
  select min(e.unit_price_snapshot) into previous_price
    from public.pond_feed_entries e join public.feed_products f on f.id = e.feed_product_id
    where e.pond_id = pond.id and e.feed_date = p_feed_date
      and e.inventory_product_id is null
      and f.stage in ('FARMER_MANUAL', 'FARMER_MANUAL_NAME')
      and btrim(f.brand || ' ' || case when f.stage='FARMER_MANUAL'
        then regexp_replace(f.product_name, '\s*\(manual\)$', '', 'i') else f.product_name end) = btrim(p_feed_name)
    having count(distinct e.unit_price_snapshot) = 1 and bool_and(e.unit_price_snapshot is not null);

  insert into public.feed_products(brand, product_name, stage, active)
    values ('', btrim(p_feed_name), 'FARMER_MANUAL_NAME', false)
    on conflict (brand, product_name) do nothing;
  select * into product from public.feed_products
    where brand = '' and product_name = btrim(p_feed_name);
  if product.stage is distinct from 'FARMER_MANUAL_NAME' then
    raise exception 'This product belongs to the admin catalog. Choose it from Feed Product.';
  end if;

  -- Switching Stock Yes to a manual product restores the old allocation in
  -- this same transaction before replacing that day's feed.
  select * into usage from public.inventory_usage
    where source_key = 'feed:' || pond.id || ':' || p_feed_date for update;
  if usage.id is not null then
    perform 1 from public.inventory_products where id = usage.product_id for update;
    perform public.resize_inventory_usage(usage.id, 0);
    delete from public.inventory_usage where id = usage.id;
  end if;
  perform set_config('aqualedger.inventory_write', 'yes', true);
  for i in 1..5 loop
    if amounts[i] > 0 then
      insert into public.pond_feed_entries(
        pond_id, feed_date, session_number, session_label, feed_product_id,
        quantity_kg, unit_price_snapshot, cost_snapshot, inventory_product_id, entered_by
      ) values (
        pond.id, p_feed_date, i, case when i = 5 then 'Daily balance' else 'Feed ' || i end,
        product.id, amounts[i], previous_price, round(amounts[i] * previous_price, 2), null, auth.uid()
      ) on conflict(pond_id,crop_id,feed_date,session_number) do update set
        session_label = excluded.session_label, feed_product_id = excluded.feed_product_id,
        quantity_kg = excluded.quantity_kg, unit_price_snapshot = excluded.unit_price_snapshot,
        cost_snapshot = excluded.cost_snapshot, inventory_product_id = null,
        entered_by = auth.uid(), updated_at = now();
    else
      delete from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number = i;
    end if;
  end loop;
  insert into public.pond_feed_day_details(pond_id, feed_date, feeding_time, fasting, notes, entered_by)
    values (pond.id, p_feed_date, p_feeding_time, false, btrim(p_notes), auth.uid())
    on conflict(pond_id,crop_id,feed_date) do update set
      feeding_time = excluded.feeding_time, fasting = false,
      notes = excluded.notes, entered_by = auth.uid();
  perform set_config('aqualedger.inventory_write', '', true);
  return product.id;
end $function$;

CREATE OR REPLACE FUNCTION public.get_shared_pond_cycle(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_result jsonb; v_code text:=lower(btrim(p_code)); v_crop uuid; v_pond uuid;
  v_archive jsonb; v_feeds jsonb; v_apps jsonb; v_counts jsonb; v_feed_days jsonb; v_trays jsonb;
  v_water jsonb; v_micro jsonb; v_stock jsonb; v_harvest jsonb; v_transfers jsonb; v_insights jsonb;
begin
  if not public.consume_pond_share_lookup('DETAIL') then return jsonb_build_object('error','RATE_LIMITED'); end if;
  if not exists(select 1 from public.pond_share_successful_lookups v
    join public.pond_cycle_shares s on s.crop_id=v.crop_id
    where v.user_id=auth.uid() and s.share_code=v_code) then
    if not public.consume_pond_share_lookup('SEARCH') then return jsonb_build_object('error','RATE_LIMITED'); end if;
  end if;
  v_result:=public.shared_pond_cycle_summary(v_code);
  if v_result is null then return null; end if;
  v_crop:=(v_result->'cycle'->>'id')::uuid;
  v_pond:=(v_result->'pond'->>'id')::uuid;
  insert into public.pond_share_successful_lookups(user_id,crop_id)
    values(auth.uid(),v_crop) on conflict do nothing;

  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','feed_date','session_number','session_label','quantity_kg'
  ])||jsonb_build_object('crop_id',v_crop,'display_name_snapshot',l.display_name_snapshot)
    order by e.feed_date desc,e.session_number,e.id),'[]'::jsonb) into v_feeds
  from public.pond_feed_entries e join public.pond_cycle_record_links l
    on l.source_table='pond_feed_entries' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','application_date','treatment_date','display_name_snapshot','quantity','unit','product_type'
  ])||jsonb_build_object('crop_id',v_crop,'category_snapshot',l.category_snapshot)
    order by coalesce(e.treatment_date,e.application_date::date) desc,e.id),'[]'::jsonb) into v_apps
  from public.pond_application_entries e join public.pond_cycle_record_links l
    on l.source_table='pond_application_entries' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','sample_date','count_value','average_body_weight_g','sample_weight','sample_quantity'
  ])||jsonb_build_object('crop_id',v_crop) order by e.sample_date desc,e.id),'[]'::jsonb) into v_counts
  from public.count_samples e join public.pond_cycle_record_links l
    on l.source_table='count_samples' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'pond_id','feed_date','feeding_time','fasting'
  ])||jsonb_build_object('crop_id',v_crop) order by e.feed_date desc),'[]'::jsonb) into v_feed_days
  from public.pond_feed_day_details e join public.pond_cycle_record_links l
    on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.crop_id::text||':'||e.feed_date::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','feeding_at','checking_at','feeding_date','feed_number','check_after_minutes','readings'
  ]) order by e.feeding_date desc,e.feed_number,e.id),'[]'::jsonb) into v_trays
  from public.pond_tray_checks e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','report_date','ph','ph_morning','ph_evening','dissolved_oxygen','salinity','temperature',
    'total_alkalinity','carbonates','bicarbonates','calcium','magnesium','total_hardness','potassium','sodium',
    'chloride','total_ammonia','ionised_ammonia','un_ionised_ammonia','nitrites','nitrates',
    'total_green_colonies','total_yellow_colonies','pond_area_acres','water_depth_feet','days_of_culture',
    'shrimp_distress','ammonia_basis','nitrite_basis'
  ]) order by e.report_date desc,e.id),'[]'::jsonb) into v_water
  from public.pond_water_reports e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','report_date','yellow_colonies','green_colonies','total_vibrio_count','total_bacteria_count'
  ]) order by e.report_date desc,e.id),'[]'::jsonb) into v_micro
  from public.pond_vibrio_reports e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','stocking_date','purchased_pl','bonus_pl','total_pl','source_kind'
  ]) order by e.stocking_date,e.created_at,e.id),'[]'::jsonb) into v_stock
  from public.pond_seed_stockings e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(row_data order by harvest_day desc,sort_id),'[]'::jsonb) into v_harvest from (
    select e.harvest_date harvest_day,e.id sort_id,public.pond_share_fields(to_jsonb(e),array[
      'id','pond_id','crop_id','harvest_date','is_partial','weight_kg','count_per_kg'
    ])||jsonb_build_object('source','QUICK_INPUT','status','RECORDED','revenue_excluded_from_estimate',false) row_data
    from public.pond_harvest_records e where e.crop_id=v_crop and e.pond_id=v_pond
    union all
    select h.harvest_date,h.id,jsonb_build_object('id',h.id,'pond_id',v_pond,'crop_id',v_crop,
      'harvest_date',h.harvest_date,'is_partial',false,'weight_kg',z.final_weight_kg,'count_per_kg',z.final_count,
      'source','DEAL_FINALIZATION','status',h.status,'revenue_excluded_from_estimate',exists(
        select 1 from public.pond_harvest_records q where q.crop_id=v_crop and q.pond_id=v_pond and q.harvest_date=h.harvest_date))
    from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
    join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text
    where h.pond_id=v_pond and l.crop_id=v_crop and h.status='COMPLETED'
  ) records;
  select coalesce(jsonb_agg(jsonb_build_object('shift_date',t.shift_date,'pl_shifted',t.pl_shifted,
    'inherited_feed_kg',t.inherited_feed_kg,'other_pond_name','Another pond',
    'source_pond_id',case when t.source_crop_id=v_crop then v_pond end,
    'destination_pond_id',case when t.destination_crop_id=v_crop then v_pond end)
    order by t.shift_date desc,t.id),'[]'::jsonb) into v_transfers
  from public.pond_nursery_transfers t where t.source_crop_id=v_crop or t.destination_crop_id=v_crop;

  v_result:=jsonb_set(v_result,'{cycle}',v_result->'cycle'||jsonb_build_object(
    'total_harvest_kg',coalesce((select sum((e->>'weight_kg')::numeric) from jsonb_array_elements(v_harvest) e
      where not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false)),0),
    'has_overlapping_harvests',exists(select 1 from jsonb_array_elements(v_harvest) e
      where (e->>'revenue_excluded_from_estimate')::boolean),
    'harvest_date',(select max(e->>'harvest_date') from jsonb_array_elements(v_harvest) e)));
  v_archive:=jsonb_build_object('cycle',v_result->'cycle','can_view_financials',false,
    'feeds',v_feeds,'applications',v_apps,'counts',v_counts,'feed_days',v_feed_days,'trays',v_trays,
    'water_reports',v_water,'microbiology_reports',v_micro,'stockings',v_stock,'harvests',v_harvest,
    'transfers',v_transfers);
  -- Never refresh/write biological snapshots while a visitor reads a pond.
  -- The selector checks observation revisions and current DOC/stock state;
  -- requiring the explicit crop identity also excludes legacy/stale snapshots.
  select public.pond_share_fields(to_jsonb(m),array[
    'calculated_at','average_daily_feed_kg','estimated_biomass_kg','estimated_population',
    'estimated_survival_percent','daily_growth_g','weekly_growth_g','fcr'
  ])||public.pond_share_fields(m.calculation_payload_json,array[
    'average_body_weight_g','feed_percent','count_sample_date'
  ])||jsonb_build_object('estimate_method',m.calculation_payload_json->'method',
    'estimate_basis_date',m.calculation_payload_json->'basis_date',
    'fcr',(select case when (b->>'complete')::boolean and m.estimated_biomass_kg>0 then (b->>'total_kg')::numeric/m.estimated_biomass_kg end
      from (select public.crop_feed_breakdown(v_crop,coalesce((m.calculation_payload_json->>'fcr_basis_date')::date,(m.calculation_payload_json->>'basis_date')::date)) b) balance))
  into v_insights from public.pond_insights_selected_snapshot(v_pond) m
  where m.calculation_payload_json->>'crop_id'=v_crop::text;
  -- Recheck after the record queries so a revocation/closure that committed
  -- during this request cannot leave a successfully assembled response.
  if not public.pond_share_active_user() or not exists(
    select 1 from public.pond_cycle_shares s join public.pond_crop_cycles c on c.id=s.crop_id
    join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
    join public.profiles owner_profile on owner_profile.id=f.owner_user_id and owner_profile.status='ACTIVE'
    where s.crop_id=v_crop and s.share_code=v_code and s.enabled and c.closed_at is null
      and p.status='ACTIVE' and f.archived_at is null and f.owner_user_id=s.published_by
  ) then return null; end if;
  return v_result||jsonb_build_object('archive',v_archive,'insights',v_insights);
end $function$;

CREATE OR REPLACE FUNCTION public.get_pond_cycle_history(p_pond uuid, p_crop uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_cycle public.pond_crop_cycles; v_financial boolean; v_cycle_json jsonb;
 v_feeds jsonb;v_apps jsonb;v_counts jsonb;v_feed_days jsonb;v_trays jsonb;v_water jsonb;
 v_micro jsonb;v_stock jsonb;v_harvest jsonb;v_transfers jsonb;v_expenses jsonb:='[]'::jsonb;v_fin jsonb:=null;
 v_feed_cost numeric;v_app_cost numeric;v_other numeric;v_transport numeric;v_seed numeric;
 v_revenue numeric;v_feed_kg numeric;v_feed_transfer numeric;
 v_unpriced_feed boolean;v_unpriced_apps boolean;v_unpriced_harvest boolean;v_app_transfer numeric;
 v_seed_transfer numeric;v_transport_transfer numeric;v_other_transfer numeric;
begin
 if not public.can_access_pond(p_pond) then raise exception 'Pond access not granted' using errcode='42501'; end if;
 select * into v_cycle from public.pond_crop_cycles where id=p_crop and pond_id=p_pond;
 if not found then raise exception 'Cycle does not belong to this pond' using errcode='22023'; end if;
 v_financial:=public.can_view_pond_financials(p_pond);
 select value into v_cycle_json from jsonb_array_elements(public.get_pond_cycles(p_pond)) where value->>'id'=p_crop::text;
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e)||case when e.inventory_product_id is null
     then jsonb_build_object('unit_price_snapshot',null,'cost_snapshot',null) else '{}'::jsonb end
     else to_jsonb(e)-'unit_price_snapshot'-'cost_snapshot' end)
   ||jsonb_build_object('crop_id',p_crop,'display_name_snapshot',l.display_name_snapshot,
     'feed_products',jsonb_build_object('brand',case when l.display_name_snapshot is null then fp.brand else '' end,
       'product_name',coalesce(l.display_name_snapshot,fp.product_name)))
   order by e.feed_date desc,e.session_number,e.id),'[]'::jsonb) into v_feeds
 from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
 left join public.feed_products fp on fp.id=e.feed_product_id where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e)||case when e.inventory_product_id is null
     then jsonb_build_object('amount',null) else '{}'::jsonb end
     else to_jsonb(e)-'amount' end)
   ||jsonb_build_object('crop_id',p_crop,'category_snapshot',l.category_snapshot) order by coalesce(e.treatment_date,e.application_date::date) desc,e.id),'[]'::jsonb) into v_apps
 from public.pond_application_entries e join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('crop_id',p_crop) order by e.sample_date desc,e.id),'[]'::jsonb) into v_counts
 from public.count_samples e join public.pond_cycle_record_links l on l.source_table='count_samples' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('crop_id',p_crop) order by e.feed_date desc),'[]'::jsonb) into v_feed_days
 from public.pond_feed_day_details e join public.pond_cycle_record_links l on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.crop_id::text||':'||e.feed_date::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.feeding_date desc,e.feed_number,e.id),'[]'::jsonb) into v_trays from public.pond_tray_checks e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc,e.id),'[]'::jsonb) into v_water from public.pond_water_reports e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc,e.id),'[]'::jsonb) into v_micro from public.pond_vibrio_reports e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.stocking_date,e.created_at,e.id),'[]'::jsonb) into v_stock from public.pond_seed_stockings e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(row_data order by harvest_day desc,sort_id),'[]'::jsonb) into v_harvest from (
   select e.harvest_date as harvest_day,e.id sort_id,
     (case when v_financial then to_jsonb(e) else to_jsonb(e)-'price_per_kg'-'total_price'-'buyer_name' end)
     ||jsonb_build_object('source','QUICK_INPUT','status','RECORDED','revenue_excluded_from_estimate',false) row_data
     from public.pond_harvest_records e where e.crop_id=p_crop and e.pond_id=p_pond
   union all select h.harvest_date,h.id,jsonb_build_object('id',h.id,'pond_id',p_pond,'crop_id',p_crop,
     'harvest_date',h.harvest_date,'created_at',h.created_at,'is_partial',false,'weight_kg',z.final_weight_kg,'count_per_kg',z.final_count,
     'notes','','source','DEAL_FINALIZATION','status',h.status,
     'revenue_excluded_from_estimate',exists(select 1 from public.pond_harvest_records q where q.crop_id=p_crop and q.harvest_date=h.harvest_date))
     ||case when v_financial then jsonb_build_object('price_per_kg',z.final_price_per_kg,'total_price',z.revenue,
       'buyer_name',(select b.company_name from public.buyer_deals d join public.buyer_profiles b on b.id=d.buyer_id where d.id=h.deal_id)) else '{}'::jsonb end
     from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
     join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text
     where h.pond_id=p_pond and l.crop_id=p_crop and h.status='COMPLETED'
 ) recorded;
 select coalesce(jsonb_agg((to_jsonb(t)-'request_new_pond')||jsonb_build_object('other_pond_name',case when t.source_crop_id=p_crop then t.destination_name_snapshot else t.source_name_snapshot end,
     'crop_started_on',(select coalesce(c.culture_origin_date,c.stocking_date) from public.pond_crop_cycles c where c.id=t.source_crop_id))
     ||case when v_financial then jsonb_build_object('cost_carried_rupees',
       (select a.feed_cost_rupees+a.pl_cost_rupees+a.transport_cost_rupees+a.application_cost_rupees+a.other_cost_rupees
        from public.pond_nursery_transfer_allocations a where a.transfer_id=t.id)) else '{}'::jsonb end
   order by t.shift_date desc,t.id),'[]'::jsonb) into v_transfers from public.pond_nursery_transfers t
 where t.source_crop_id=p_crop or t.destination_crop_id=p_crop;
 if v_financial then
   select coalesce(jsonb_agg(to_jsonb(e) order by e.expense_date desc,e.id),'[]'::jsonb),coalesce(sum(e.amount),0),
     coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0),
     coalesce(sum(e.amount) filter(where lower(e.category) not like '%transport%' and (lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%')),0)
     into v_expenses,v_other,v_transport,v_seed
   from public.manual_expenses e join public.pond_cycle_record_links l on l.source_table='manual_expenses' and l.record_id=e.id::text
   where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(e.cost_snapshot) filter(where e.inventory_product_id is not null),0),
     coalesce(sum(e.quantity_kg),0) into v_feed_cost,v_feed_kg
   from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(e.amount) filter(where e.inventory_product_id is not null),0) into v_app_cost from public.pond_application_entries e join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(case when a.destination_crop_id=p_crop then a.feed_cost_rupees else -a.feed_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.application_cost_rupees else -a.application_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.pl_cost_rupees else -a.pl_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.transport_cost_rupees else -a.transport_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.other_cost_rupees else -a.other_cost_rupees end),0)
     into v_feed_transfer,v_app_transfer,v_seed_transfer,v_transport_transfer,v_other_transfer
     from public.pond_nursery_transfer_allocations a where a.source_crop_id=p_crop or a.destination_crop_id=p_crop;
   select coalesce(sum((e->>'total_price')::numeric),0) into v_revenue from jsonb_array_elements(v_harvest) e
     where not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false);
   v_feed_kg:=public.pond_cycle_history_feed_total(p_crop);
   select exists(select 1 from jsonb_array_elements(v_feeds) e where nullif(e->>'cost_snapshot','') is null)
       or coalesce(v_cycle.previous_feed_kg,0)>coalesce((select sum((e->>'quantity_kg')::numeric)
         from jsonb_array_elements(v_feeds) e where nullif(e->>'cost_snapshot','') is not null
         and (v_cycle.previous_feed_through is null or (e->>'feed_date')::date<=v_cycle.previous_feed_through)),0),
     exists(select 1 from jsonb_array_elements(v_apps) e where nullif(e->>'amount','') is null),
     exists(select 1 from jsonb_array_elements(v_harvest) e where nullif(e->>'total_price','') is null
       and not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false))
     into v_unpriced_feed,v_unpriced_apps,v_unpriced_harvest;
   select v_unpriced_feed or inherited.has_unpriced_feed,
     v_unpriced_apps or inherited.has_unpriced_applications
     into v_unpriced_feed,v_unpriced_apps
     from public.pond_cycle_inherited_unpriced_costs(p_crop) inherited;
   v_fin:=jsonb_build_object('seed_and_transport_rupees',v_seed+v_transport+v_seed_transfer+v_transport_transfer,
     'other_manual_expenses_rupees',v_other-v_seed-v_transport+v_other_transfer,
     'total_feed_kg',v_feed_kg,'total_feed_cost_rupees',v_feed_cost+v_feed_transfer,
     'application_expenses_rupees',v_app_cost+v_app_transfer,'realized_harvest_revenue_rupees',v_revenue,
     'transportation_cost',v_transport+v_transport_transfer,
     'feed_cost_transfer_rupees',v_feed_transfer,'application_cost_transfer_rupees',v_app_transfer,
     'seed_and_transport_transfer_rupees',v_seed_transfer+v_transport_transfer,'other_expense_transfer_rupees',v_other_transfer,
     'total_expenditure',v_feed_cost+v_feed_transfer+v_app_cost+v_app_transfer+v_other+v_seed_transfer+v_transport_transfer+v_other_transfer,
     'expenses',v_expenses,'has_unpriced_feed',v_unpriced_feed,
     'has_unpriced_applications',v_unpriced_apps,'has_unpriced_harvests',v_unpriced_harvest,
     'costs_complete',not(v_unpriced_feed or v_unpriced_apps));
 end if;
 return jsonb_build_object('cycle',v_cycle_json,'can_view_financials',v_financial,
   'feeds',v_feeds,'applications',v_apps,'counts',v_counts,'feed_days',v_feed_days,'trays',v_trays,
   'water_reports',v_water,'microbiology_reports',v_micro,'stockings',v_stock,'harvests',v_harvest,
   'transfers',v_transfers,'expenses',v_expenses,'financials',v_fin);
end $function$;

CREATE OR REPLACE FUNCTION public.edit_running_pond_cycle(p_pond_id uuid, p_crop_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.ponds; c public.pond_crop_cycles; s public.pond_seed_stockings;
  prior public.pond_cycle_edit_requests; f uuid; payload jsonb; today date; tz text;
  delta bigint; purchased_delta bigint:=0; bonus_delta bigint:=0; new_purchased bigint; new_bonus bigint;
  available_p numeric; available_b numeric; allocation_cost numeric; cost_change numeric:=0;
  pool_quantity numeric; pool_cost numeric; return_cost numeric:=0; last_closed date; earliest date;
  before_state jsonb; after_state jsonb; immutable_stock boolean;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select farm_id into f from public.ponds where id=p_pond_id;
  -- All Store writers take this lock first. Recheck ownership while locking.
  perform 1 from public.farms where id=f and owner_user_id=auth.uid() and archived_at is null for update;
  if not found then raise exception 'Only the farm owner can edit this cycle' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if p.farm_id is distinct from f then raise exception 'Pond details changed. Reopen Edit Cycle.' using errcode='40001'; end if;
  select * into c from public.pond_crop_cycles where id=p_crop_id and pond_id=p.id for update;
  if c.id is null then raise exception 'Cycle not found for this pond' using errcode='22023'; end if;
  payload:=jsonb_build_array(p_pond_id,p_crop_id,p_total_seed,p_stocking_date,p_batch_month,
    p_check_trays,btrim(p_hatchery),p_species,p_previous_feed_kg);
  if p_request_id is null then raise exception 'Reopen Edit Cycle and try again' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
  select * into prior from public.pond_cycle_edit_requests where id=p_request_id;
  if found then
    if prior.entered_by is distinct from auth.uid() or prior.request_payload is distinct from payload then
      raise exception 'This edit request was already used with different details' using errcode='22023';
    end if;
    return prior.crop_id;
  end if;
  if c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only a running cycle can be edited' using errcode='22023'; end if;
  select timezone,(now() at time zone timezone)::date into tz,today from public.farms where id=f;
  if p_total_seed is null or p_total_seed not between 1 and 1000000000
    or p_stocking_date is null or p_stocking_date<date '2015-01-01' or p_stocking_date>today
    or p_batch_month is null or extract(day from p_batch_month)<>1 or p_batch_month<date '2015-01-01'
    or extract(year from p_batch_month)>extract(year from today)+1
    or p_check_trays is null or p_check_trays not between 1 and 100
    or nullif(btrim(p_hatchery),'') is null or length(btrim(p_hatchery))>120 or p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode='22023'; end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999
      or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023'; end if;
  -- Moving a date must never hide saved observations or cross another crop.
  if p_stocking_date is distinct from c.stocking_date then
    select max((closed_at at time zone tz)::date) into last_closed
      from public.pond_crop_cycles where pond_id=p.id and id<>c.id;
    if p_stocking_date<=last_closed then raise exception 'Stocking date must be after the previous cycle closed' using errcode='22023'; end if;
    select min(record_day) into earliest from (
      select e.feed_date as record_day from public.pond_feed_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=c.id
      union all select e.sample_date from public.count_samples e join public.pond_cycle_record_links l
        on l.source_table='count_samples' and l.record_id=e.id::text where l.crop_id=c.id
      union all select coalesce(e.treatment_date,(e.application_date at time zone tz)::date)
        from public.pond_application_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=c.id and e.preparation_id is null
      union all select e.feed_date from public.pond_feed_day_details e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.crop_id::text||':'||e.feed_date::text where l.crop_id=c.id
      union all select feeding_date from public.pond_tray_checks where crop_id=c.id
      union all select report_date from public.pond_water_reports where crop_id=c.id and preparation_id is null
      union all select report_date from public.pond_vibrio_reports where crop_id=c.id and preparation_id is null
      union all select harvest_date from public.pond_harvest_records where crop_id=c.id
    ) records;
    if p_stocking_date>earliest then raise exception 'Stocking date cannot be after existing cycle observations' using errcode='22023'; end if;
    if c.previous_feed_kg is not null and p_stocking_date>c.previous_feed_through+1 then
      raise exception 'Stocking date cannot be after the previous-feed period' using errcode='22023'; end if;
  end if;
  if (select count(*) from public.pond_seed_stockings where crop_id=c.id)<>1 then
    raise exception 'This cycle has missing or multiple stocking records. Contact support for reconciliation.' using errcode='22023'; end if;
  select * into s from public.pond_seed_stockings where crop_id=c.id for update;
  immutable_stock:=s.seed_agreement_id is not null or exists(
    select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id);
  if immutable_stock and (p_total_seed<>p.total_stocked_pl or p_stocking_date<>c.stocking_date or p_species<>c.species) then
    raise exception 'PL, stocking date and species are fixed for hatchery allocations and nursery transfers' using errcode='22023'; end if;
  if p_previous_feed_kg is distinct from c.previous_feed_kg and exists(
      select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id) then
    raise exception 'Previous feed is fixed after a nursery transfer to preserve inherited feed history' using errcode='22023'; end if;
  if p_species<>c.species and (exists(select 1 from public.pond_cycle_record_links where crop_id=c.id
      and source_table in ('pond_feed_entries','pond_application_entries','count_samples','harvests'))
      or exists(select 1 from public.pond_harvest_records where crop_id=c.id)) then
    raise exception 'Species cannot change after feed, treatment, sampling or harvest records exist' using errcode='22023'; end if;
  delta:=p_total_seed-p.total_stocked_pl;
  new_purchased:=p.purchased_pl; new_bonus:=p.bonus_pl;
  before_state:=jsonb_build_object('cycle',to_jsonb(c),'purchased_pl',p.purchased_pl,'bonus_pl',p.bonus_pl);
  if delta<>0 then
    if c.from_store then
      -- The original removal and prior adjustments form this crop's carrying
      -- value. Returns restore that value, not today's unrelated Store price.
      select coalesce(-m.cost_delta,0)+coalesce((select sum(e.cost_delta)
        from public.pond_cycle_edit_requests e where e.crop_id=c.id),0) into allocation_cost
        from public.store_pl_cost_movements m where m.store_pl_record_id=c.id;
      if allocation_cost is null or allocation_cost<0 then
        raise exception 'The saved Store allocation needs reconciliation before changing PL' using errcode='22023'; end if;
      if delta>0 then
        select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
          coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
          into available_p,available_b from public.store_pl_records where farm_id=f;
        if available_p<0 or available_b<0 or delta>available_p+available_b then
          raise exception 'Not enough PL in Store for this increase' using errcode='22023'; end if;
        bonus_delta:=floor(delta*available_b/(available_p+available_b))::bigint;
        purchased_delta:=delta-bonus_delta;
        select coalesce(sum(quantity_delta),0),coalesce(sum(cost_delta),0)
          into pool_quantity,pool_cost from public.store_pl_cost_movements where farm_id=f;
        if pool_quantity<delta or pool_cost<0 then raise exception 'Not enough valued PL in Store' using errcode='22023'; end if;
        cost_change:=case when delta=pool_quantity then pool_cost else round(pool_cost*delta/pool_quantity,2) end;
      else
        bonus_delta:=-floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint;
        purchased_delta:=delta-bonus_delta;
        return_cost:=round(allocation_cost*(-delta)/p.total_stocked_pl,2);
        cost_change:=-return_cost;
      end if;
    else
      bonus_delta:=case when delta<0 then -floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint else 0 end;
      purchased_delta:=delta-bonus_delta;
    end if;
    new_purchased:=p.purchased_pl+purchased_delta;new_bonus:=p.bonus_pl+bonus_delta;
  end if;
  after_state:=jsonb_build_object('purchased_pl',new_purchased,'bonus_pl',new_bonus,
    'stocking_date',p_stocking_date,'batch_month',p_batch_month,'check_tray_count',p_check_trays,
    'hatchery_name',btrim(p_hatchery),'species',p_species,'previous_feed_kg',p_previous_feed_kg);
  insert into public.pond_cycle_edit_requests(id,pond_id,crop_id,entered_by,request_payload,
    purchased_delta,bonus_delta,cost_delta,before_json,after_json)
    values(p_request_id,p.id,c.id,auth.uid(),payload,purchased_delta,bonus_delta,cost_change,before_state,after_state);
  if c.from_store and delta<>0 then
    if exists(select 1 from public.store_pl_records where id=p_request_id) then
      raise exception 'Request already used for another Store record' using errcode='22023'; end if;
    insert into public.store_pl_records(id,farm_id,record_date,removing,purchased_pl,bonus_pl,
      each_pl_price_rupees,total_pl_price,transportation_charges,entered_by,request_payload,cycle_edit_request_id)
      values(p_request_id,f,today,delta>0,abs(purchased_delta),abs(bonus_delta),0,
        return_cost,0,auth.uid(),payload,p_request_id);
    if (select -cost_delta from public.store_pl_cost_movements where store_pl_record_id=p_request_id) is distinct from cost_change then
      raise exception 'Store PL value changed. Reopen Edit Cycle.' using errcode='40001'; end if;
    insert into public.manual_expenses(id,pond_id,crop_id,store_pl_record_id,cycle_edit_request_id,
      expense_date,category,description,amount,entered_by)
      values(p_request_id,p.id,c.id,p_request_id,p_request_id,today,'PL purchase',
        case when delta>0 then 'Additional PL from Store' else 'PL returned to Store' end,cost_change,auth.uid());
  end if;
  update public.pond_crop_cycles set species=p_species,stocking_date=p_stocking_date,batch_month=p_batch_month,
    check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery),previous_feed_kg=p_previous_feed_kg,
    previous_feed_through=case when p_previous_feed_kg is null then null
      else coalesce(c.previous_feed_through,c.registered_on-1) end where id=c.id;
  -- Observation rows are deliberately untouched, including their tray arrays.
  update public.ponds set purchased_pl=new_purchased,bonus_pl=new_bonus,species=p_species,
    stocking_date=p_stocking_date,planned_stocking_date=p_stocking_date,planned_total_seed=p_total_seed,
    batch_month=p_batch_month,check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery) where id=p.id;
  if not immutable_stock then
    update public.pond_seed_stockings set purchased_pl=new_purchased,bonus_pl=new_bonus,
      stocking_date=p_stocking_date,supplier_name=btrim(p_hatchery) where id=s.id;
  end if;
  perform public.refresh_feed_derived_biomass(p.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'CYCLE_EDITED','pond_crop_cycle',c.id,before_state,after_state);
  return c.id;
end $function$;

CREATE OR REPLACE FUNCTION public.pond_insights_stock(p_pond uuid, p_asof date)
 RETURNS TABLE(crop_id uuid, original_pl bigint, available_pl bigint, shifted_pl bigint, last_shift_date date, stock_signature text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select c.id, p.total_stocked_pl,
         greatest(0,p.total_stocked_pl-coalesce(t.shifted,0))::bigint,
         coalesce(t.shifted,0)::bigint, t.last_shift,
         pg_catalog.md5(coalesce(t.signature,''))
  from public.ponds p
  left join lateral (
    select x.id from public.pond_crop_cycles x where x.pond_id=p.id
    order by (x.closed_at is null) desc,x.stocking_date desc,x.created_at desc,x.id desc limit 1
  ) c on true
  left join lateral (
    select sum(x.pl_shifted) shifted,max(x.shift_date) last_shift,
           string_agg(x.id::text||':'||x.shift_date::text||':'||x.pl_shifted::text,
                      ',' order by x.shift_date,x.id) signature
    from public.pond_nursery_transfers x
    where x.source_crop_id=c.id and x.shift_date<=p_asof
  ) t on true
  where p.id=p_pond
$function$;

CREATE OR REPLACE FUNCTION public.pond_insights_selected_snapshot(p_pond uuid)
 RETURNS SETOF pond_metric_snapshots
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  today date; stock record;
  p public.ponds; crop public.pond_crop_cycles; current_count public.count_samples;
  farm_timezone text; doc integer; expected_method text;
begin
  select * into p from public.ponds where id=p_pond;
  if not found or p.stocking_date is null then return; end if;
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  doc:=today-coalesce(p.culture_origin_date,p.stocking_date);
  select * into crop from public.pond_crop_cycles where pond_id=p_pond
    order by (closed_at is null) desc,stocking_date desc,created_at desc,id desc limit 1;
  select * into current_count from public.count_samples
    where pond_id=p_pond and exists(select 1 from public.pond_cycle_record_links l where l.source_table='count_samples' and l.record_id=public.count_samples.id::text and l.crop_id=crop.id) and sample_date between p.stocking_date and today
    order by sample_date desc,created_at desc,id desc limit 1;
  expected_method:=case when doc<=25 then 'DENSITY_DOC'
    when doc<=30 or (doc<=45 and current_count.id is null) then 'DENSITY_FEED'
    else 'YESTERDAY_FEED' end;
  select * into stock from public.pond_insights_stock(p_pond,today);
  return query select m.* from public.pond_metric_snapshots m
  where m.pond_id=p_pond
    and not coalesce((m.calculation_payload_json->>'sampling_invalidated')::boolean,false)
    and (m.estimated_biomass_kg is null or expected_method='DENSITY_DOC' or stock.last_shift_date is null or (m.calculation_payload_json->>'feed_date')::date>stock.last_shift_date)
    and m.calculated_at>=coalesce(crop.created_at,p.stocking_date::timestamp at time zone farm_timezone)
    and (m.calculation_payload_json->>'crop_id' is null or
         m.calculation_payload_json->>'crop_id'=crop.id::text)
    and case when expected_method='YESTERDAY_FEED' and current_count.id is not null then
      m.latest_count_sample_id=current_count.id and
      (m.calculation_payload_json->>'count_value')::numeric=current_count.count_value and
      (case when m.calculation_payload_json->>'count_updated_at' is null
        then m.calculated_at>=current_count.updated_at
        else (m.calculation_payload_json->>'count_updated_at')::timestamptz=current_count.updated_at end) and
      coalesce((m.calculation_payload_json->>'count_sample_date')::date,
               (m.calculated_at at time zone farm_timezone)::date-
                 (m.calculation_payload_json->>'count_age_days')::integer)=current_count.sample_date
      and case when m.calculation_payload_json->>'stock_signature' is not null then
        m.calculation_payload_json->>'stock_signature'=stock.stock_signature and
        (m.calculation_payload_json->>'available_pl')::bigint=stock.available_pl
      else stock.shifted_pl=0 and
        (m.calculation_payload_json->>'total_stocked_pl')::bigint=stock.original_pl and not exists(
        select 1 from public.pond_nursery_transfers t where t.destination_crop_id=crop.id)
      end
    else m.calculation_payload_json->>'method'=expected_method and
         (m.calculation_payload_json->>'doc')::integer=doc and
         m.calculation_payload_json->>'stock_signature'=stock.stock_signature
    end
  order by case when expected_method='YESTERDAY_FEED' then
                  m.estimated_biomass_kg is not null else false end desc,
           m.calculated_at desc,m.id desc limit 1;
end $function$;

CREATE OR REPLACE FUNCTION public.get_pond_operational_metrics(p_pond uuid)
 RETURNS TABLE(calculated_at timestamp with time zone, latest_count_sample_id uuid, feed_window_days integer, average_daily_feed_kg numeric, estimated_biomass_kg numeric, estimated_population bigint, estimated_survival_percent numeric, daily_growth_g numeric, weekly_growth_g numeric, fcr numeric, rule_version integer, calculation_payload_json jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  today date; total_feed numeric; feed_complete boolean; stock record;
  p public.ponds; farm_timezone text;
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then
    raise exception 'Pond access not granted' using errcode='42501';
  end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  select * into p from public.ponds where id=p_pond;
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  select * into stock from public.pond_insights_stock(p_pond,today);
  select t.total_kg,t.complete into total_feed,feed_complete
    from public.pond_insights_total_feed(p_pond,today) t;
  return query
  select m.calculated_at,m.latest_count_sample_id,m.feed_window_days,
    m.average_daily_feed_kg,m.estimated_biomass_kg,m.estimated_population,
    m.estimated_survival_percent,m.daily_growth_g,m.weekly_growth_g,
    case when c.id is not null and today-c.sample_date>5 then (select case when x.complete and m.estimated_biomass_kg>0 then x.total_kg/m.estimated_biomass_kg end from public.pond_insights_total_feed(p_pond,coalesce((m.calculation_payload_json->>'fcr_basis_date')::date,(m.calculation_payload_json->>'basis_date')::date,today)) x)
         when feed_complete and m.estimated_biomass_kg>0 then total_feed/m.estimated_biomass_kg
         else null end,
    m.rule_version,m.calculation_payload_json||jsonb_build_object(
      'total_feed_kg',total_feed,'total_feed_complete',feed_complete,
      'total_stocked_pl',stock.original_pl,'available_pl',stock.available_pl,
      'shifted_pl',stock.shifted_pl,'last_shift_date',stock.last_shift_date,
      'feed_valid_from',greatest(p.stocking_date,stock.last_shift_date+1),
      'fcr_basis_date',case when c.id is not null and today-c.sample_date>5
        then coalesce(m.calculation_payload_json->>'fcr_basis_date',
                      m.calculation_payload_json->>'basis_date',
                      ((m.calculated_at at time zone farm_timezone)::date)::text)
        else today::text end,
      'fcr_frozen',c.id is not null and today-c.sample_date>5)
  from public.pond_insights_selected_snapshot(p_pond) m
  left join public.count_samples c on c.id=m.latest_count_sample_id;
end $function$;

CREATE OR REPLACE FUNCTION public.save_sampling_observation(p_pond uuid, p_entry uuid, p_date date, p_count numeric, p_notes text, p_expected_revision timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pond public.ponds; crop public.pond_crop_cycles; previous public.count_samples; saved public.count_samples; today date;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=pond.farm_id;
  if p_entry is null or pond.status is distinct from 'ACTIVE' or crop.id is null
    or p_date is null or p_date<greatest(crop.stocking_date,pond.nursery_effective_date) or p_date>today then
    raise exception 'Choose a sampling date during the active pond cycle.' using errcode='22023'; end if;
  if p_count is null or p_count<=0 or p_count>99999999.99 or p_count<>round(p_count,2) then
    raise exception 'Enter a count greater than zero with up to 2 decimal places.' using errcode='22023'; end if;
  if exists(select 1 from public.audit_logs where action='RECORD_DELETED' and entity_type='count_sample' and entity_id=p_entry) then
    raise exception 'This sample was deleted elsewhere. Reload before adding a new observation.' using errcode='40001'; end if;
  select * into previous from public.count_samples where id=p_entry for update;
  if found then
    if previous.pond_id<>p_pond then raise exception 'Sample belongs to another pond' using errcode='42501'; end if;
    if not exists(select 1 from public.pond_cycle_record_links where source_table='count_samples' and record_id=p_entry::text and crop_id=crop.id) then
      raise exception 'This sample belongs to a previous pond cycle.' using errcode='22023'; end if;
    -- Retry a committed Save after its response was lost, without a new row.
    if previous.sample_date=p_date and previous.count_value=p_count and coalesce(previous.notes,'')=coalesce(trim(p_notes),'') then
      return to_jsonb(previous);
    end if;
    if p_expected_revision is null or previous.updated_at is distinct from p_expected_revision then
      raise exception 'This sample changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  elsif p_expected_revision is not null then
    raise exception 'This sample was removed elsewhere. Reload before adding a new observation.' using errcode='40001';
  end if;
  if exists(select 1 from public.count_samples where pond_id=p_pond and crop_id=crop.id and sample_date=p_date and id<>p_entry) then
    raise exception 'A sample already exists for this date. Reload before editing it.' using errcode='40001'; end if;
  if previous.id is null then
    insert into public.count_samples(id,pond_id,sample_date,count_value,notes,entered_by)
      values(p_entry,p_pond,p_date,p_count,trim(p_notes),auth.uid()) returning * into saved;
  else
    update public.count_samples set sample_date=p_date,count_value=p_count,notes=trim(p_notes),entered_by=auth.uid()
      where id=p_entry returning * into saved;
  end if;
  return to_jsonb(saved);
end $function$;

CREATE OR REPLACE FUNCTION public.get_live_pond_stock_value(p_pond uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_metric public.pond_metric_snapshots;
  v_count public.count_samples;
  v_timezone text;
  v_today date;
  v_price_day date;
  v_start date;
  v_species public.species;
  v_anchor numeric;
  v_price numeric;
  v_lower numeric;
  v_upper numeric;
  v_lower_price numeric;
  v_upper_price numeric;
  v_extra numeric;
  v_deduction numeric:=0;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_pond from public.ponds where id=p_pond;
  if not found then return null; end if;
  if v_pond.status<>'ACTIVE' then return 0; end if;
  if v_pond.stocking_date is null then return null; end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond order by (closed_at is null) desc,stocking_date desc,cycle_number desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  if v_crop.closed_at is not null then return 0; end if;
  v_start:=v_crop.stocking_date;
  v_species:=v_crop.species;
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return null; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Use the same retained, matching biological estimate as Pond insights.
  select * into v_metric from public.pond_insights_selected_snapshot(p_pond);
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return null;
  end if;
  -- A date alone cannot distinguish a same-day close and restart. The
  -- permanent ledger link prevents a previous cycle's count being reused.
  select sample.* into v_count from public.count_samples sample
    join public.pond_cycle_record_links link on link.source_table='count_samples'
      and link.record_id=sample.id::text and link.crop_id=v_crop.id
    where sample.id=v_metric.latest_count_sample_id and sample.pond_id=p_pond
      and sample.sample_date>=v_start and sample.sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return null; end if;
  if v_count.count_value>200 then return null; end if;

  -- Exact Admin rates always win for an eligible count. Every lookup uses
  -- the current complete India publication for this pond's own species.
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and price_date<=v_price_day
      and count_value=v_count.count_value
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if found then return round(v_metric.estimated_biomass_kg*v_price,2); end if;

  -- Unlisted counts retain the established fallback rules, capped at 200.
  if v_count.count_value<=100 then
    select max(count_value) into v_lower from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and price_date<=v_price_day
        and count_value>0 and count_value<v_count.count_value
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
    select min(count_value) into v_upper from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and price_date<=v_price_day
        and count_value>v_count.count_value and count_value<=100
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
    if v_lower is null or v_upper is null then return null; end if;
    select price_per_kg into v_lower_price from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and count_value=v_lower and price_date<=v_price_day
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      order by price_date desc,created_at desc,id desc limit 1;
    select price_per_kg into v_upper_price from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and count_value=v_upper and price_date<=v_price_day
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      order by price_date desc,created_at desc,id desc limit 1;
    v_extra:=v_count.count_value-v_lower;
    if v_extra<=3 and round(v_lower_price-5*v_extra,2)>v_upper_price then
      v_anchor:=v_lower;
      v_deduction:=5*v_extra;
    else v_anchor:=v_upper;
    end if;
  elsif v_count.count_value<160 then
    v_anchor:=100;
    v_deduction:=v_count.count_value-100;
  else v_anchor:=200;
  end if;
  if v_anchor is null then return null; end if;
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return null; end if;
  return round(v_metric.estimated_biomass_kg*v_price,2);
end $function$;

create or replace function public.preview_nursery_shift(p_source_pond_id uuid,p_destination_pond_id uuid,p_shifted_pl bigint,p_shift_date date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.ponds; d public.ponds; c public.pond_crop_cycles; original bigint; remaining bigint;
 today date; tz text; origin date; ratio numeric; totals jsonb; carry jsonb;
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
 select * into s from public.ponds where id=p_source_pond_id;
 if not found or not exists(select 1 from public.farms f where f.id=s.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
   raise exception 'Only the farm owner can shift this crop' using errcode='42501'; end if;
 select * into c from public.pond_crop_cycles where pond_id=s.id and closed_at is null;
 if s.status<>'ACTIVE' or s.stocking_date is null or c.id is null then
   raise exception 'Choose a stocked, active source pond' using errcode='22023'; end if;
 select f.timezone,(now() at time zone f.timezone)::date into tz,today from public.farms f where f.id=s.farm_id;
 if p_shift_date is null or p_shift_date<coalesce(s.nursery_effective_date,s.stocking_date) or p_shift_date>today then
   raise exception 'Choose a shifting date during the active source crop' using errcode='22023'; end if;
 if coalesce(c.previous_feed_kg,0)>0 and p_shift_date<c.previous_feed_through then
   raise exception 'Choose a shifting date on or after the recorded previous feed cutoff' using errcode='22023'; end if;
 if p_destination_pond_id is not null then
   select * into d from public.ponds where id=p_destination_pond_id;
   if not found or d.id=s.id or d.farm_id<>s.farm_id then raise exception 'Choose another pond in the same farm' using errcode='22023'; end if;
   if d.status='CLOSED' and d.closed_at is not null and p_shift_date<(d.closed_at at time zone tz)::date then
     raise exception 'Shifting date must be on or after the destination was closed' using errcode='22023'; end if;
 end if;
 select source_original_stocked_pl into original from public.pond_nursery_transfers where source_crop_id=c.id order by created_at,id limit 1;
 original:=coalesce(original,s.total_stocked_pl);
 select original-coalesce(sum(pl_shifted),0) into remaining from public.pond_nursery_transfers where source_crop_id=c.id;
 if p_shifted_pl is null or p_shifted_pl<1 or p_shifted_pl>=remaining then
   raise exception 'Shift fewer than the % shrimp remaining in the source pond',greatest(remaining,0) using errcode='22023'; end if;
 ratio:=p_shifted_pl::numeric/original;
 if round(ratio*100,6)=0 then raise exception 'Transfer Quantity is Too small' using errcode='22023'; end if;
 totals:=public.nursery_crop_totals(c.id,p_shift_date);
 carry:=public.nursery_allocation_quote(c.id,p_shift_date,p_shifted_pl);
 origin:=coalesce(s.culture_origin_date,s.stocking_date);
 return jsonb_build_object('share_percent',round(ratio*100,8),'source_original_stocked_pl',original,
 'source_remaining_pl_before',remaining,'source_remaining_pl_after',remaining-p_shifted_pl,
 'inherited_feed_kg',(carry->>'feed_kg')::numeric,
 'inherited_feed_cost_rupees',(carry->>'feed_cost')::numeric,
 'inherited_pl_cost_rupees',(carry->>'pl_cost')::numeric,
 'inherited_transport_cost_rupees',(carry->>'transport_cost')::numeric,
 'inherited_application_cost_rupees',(carry->>'application_cost')::numeric,
 'inherited_other_cost_rupees',(carry->>'other_cost')::numeric,
 'doc_on_shift_date',p_shift_date-origin,'doc_next_day',p_shift_date-origin+1,
 'destination_needs_close',p_destination_pond_id is not null and not(d.status='CLOSED' or
   (d.status='ACTIVE' and d.total_stocked_pl=0 and not exists(select 1 from public.pond_crop_cycles where pond_id=d.id and closed_at is null))));
end $$;

-- Reuse the selected physical destination.;
-- Invalidate only post-transfer current estimates based on that day's old feed.
update public.pond_metric_snapshots m set estimated_biomass_kg=null,estimated_population=null,estimated_survival_percent=null,fcr=null,
 calculation_payload_json=m.calculation_payload_json||jsonb_build_object('sampling_invalidated',true,'waiting_for','FEED')
where (m.calculation_payload_json->>'doc')::integer>25 and exists(
 select 1 from public.pond_nursery_transfers t where t.source_crop_id::text=m.calculation_payload_json->>'crop_id'
 and m.calculated_at>=t.created_at and (m.calculation_payload_json->>'feed_date')::date<=t.shift_date);
-- Replay stored shares using exact cumulative arithmetic; retain every pond/crop.
do $$ declare c uuid; begin
 for c in select distinct source_crop_id from public.pond_nursery_transfers order by source_crop_id loop perform public.reconcile_nursery_crop(c); end loop;
end $$;
notify pgrst,'reload schema';
commit;
