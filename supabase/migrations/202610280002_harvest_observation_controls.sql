-- Correct individual Quick Input harvests atomically. Buyer-deal finalizations
-- retain their separate reconciliation workflow and are never mutated here.
begin;
alter table public.pond_harvest_records add column if not exists updated_at timestamptz not null default clock_timestamp();
-- Legacy rows may predate price collection. Corrections may keep that unknown
-- price; new records still require a price in the guard and Save RPC.
alter table public.pond_harvest_records drop constraint if exists harvest_price_required;
alter table public.pond_harvest_records add constraint harvest_price_required check (
 (price_per_kg is null and total_price is null) or
 (price_per_kg is not null and total_price is not null and total_price=round(weight_kg*price_per_kg,2))
) not valid;

create or replace function public.guard_harvest_observation() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; today date;
begin
  select * into p from public.ponds where id=new.pond_id for update;
  if not public.can_write_pond(new.pond_id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if p.status is distinct from 'ACTIVE' or crop.id is null or new.crop_id is distinct from crop.id then
    raise exception 'This harvest belongs to a previous or closed pond cycle.' using errcode='22023'; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if new.harvest_date is null or new.harvest_date<greatest(crop.stocking_date,p.nursery_effective_date) or new.harvest_date>today then
    raise exception 'Choose a harvest date during the active pond cycle.' using errcode='22023'; end if;
  if tg_op='INSERT' and exists(select 1 from public.audit_logs where action='RECORD_DELETED'
      and entity_type='pond_harvest_record' and entity_id=new.id) then
    raise exception 'This harvest was deleted elsewhere. Reload before adding a new record.' using errcode='40001'; end if;
  -- The pond lock serializes concurrent additions and date corrections. Keep
  -- legacy duplicates accessible for correction/deletion without deleting data.
  if (tg_op='INSERT' or new.harvest_date is distinct from old.harvest_date or new.pond_id is distinct from old.pond_id)
    and exists(select 1 from public.pond_harvest_records h
      where h.pond_id=new.pond_id and h.harvest_date=new.harvest_date and h.id<>new.id) then
    raise exception 'Only one harvest per pond per day. Edit the saved harvest for this date.' using errcode='22023'; end if;
  if new.price_per_kg is null and (tg_op='INSERT' or old.price_per_kg is not null) then
    raise exception 'Enter a positive price per kg for a new harvest; saved prices cannot be cleared.' using errcode='22023'; end if;
  new.total_price:=case when new.price_per_kg is not null then round(new.weight_kg*new.price_per_kg,2) end;
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $$;
revoke all on function public.guard_harvest_observation() from public,anon,authenticated;
drop trigger if exists zz_guard_harvest_observation on public.pond_harvest_records;
create trigger zz_guard_harvest_observation before insert or update on public.pond_harvest_records
  for each row execute function public.guard_harvest_observation();

create or replace function public.save_harvest_observation(p_pond uuid,p_entry jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p public.ponds; crop public.pond_crop_cycles; previous public.pond_harvest_records; saved public.pond_harvest_records;
  entry_id uuid; day date; weight numeric; shrimp_count numeric; price numeric; partial boolean;
  buyer text; note text; revision timestamptz; financial boolean; today date;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p.status is distinct from 'ACTIVE' or crop.id is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  if p_entry is null or jsonb_typeof(p_entry) is distinct from 'object' then
    raise exception 'Choose a saved harvest or add a new record.' using errcode='22023'; end if;
  entry_id:=nullif(p_entry->>'id','')::uuid;
  day:=nullif(p_entry->>'harvest_date','')::date;
  weight:=nullif(p_entry->>'weight_kg','')::numeric;
  shrimp_count:=nullif(p_entry->>'count_per_kg','')::numeric;
  price:=nullif(p_entry->>'price_per_kg','')::numeric;
  partial:=nullif(p_entry->>'is_partial','')::boolean;
  buyer:=trim(p_entry->>'buyer_name'); note:=coalesce(trim(p_entry->>'notes'),'');
  revision:=nullif(p_entry->>'expected_revision','')::timestamptz;
  financial:=public.can_view_pond_financials(p_pond);
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if entry_id is null or day is null or partial is null or day<greatest(crop.stocking_date,p.nursery_effective_date) or day>today
    or weight is null or weight<=0 or weight>999999999.999 or weight<>round(weight,3)
    or shrimp_count is null or shrimp_count<=0 or shrimp_count>99999999.99 or shrimp_count<>round(shrimp_count,2)
    or price is not null and (price<=0 or price>9999999999.99 or price<>round(price,2)) or length(buyer)>120 then
    raise exception 'Enter a valid harvest date, positive weight, count and price.' using errcode='22023'; end if;
  if exists(select 1 from public.audit_logs where action='RECORD_DELETED' and entity_type='pond_harvest_record' and entity_id=entry_id) then
    raise exception 'This harvest was deleted elsewhere. Reload before adding a new record.' using errcode='40001'; end if;
  select * into previous from public.pond_harvest_records where id=entry_id and pond_id=p_pond for update;
  if found then
    if previous.crop_id is distinct from crop.id then
      raise exception 'This harvest belongs to a previous pond cycle.' using errcode='22023'; end if;
    -- A caller who cannot read saved prices may correct physical observations
    -- while retaining the private unit price and buyer on the server.
    if not financial and (price is not null or buyer is not null) then
      raise exception 'Financial access is required to change saved harvest prices or buyer details.' using errcode='42501'; end if;
    price:=coalesce(price,previous.price_per_kg); buyer:=coalesce(buyer,previous.buyer_name);
    if previous.harvest_date=day and previous.is_partial=partial and previous.weight_kg=weight
      and previous.count_per_kg=shrimp_count and previous.price_per_kg is not distinct from price
      and previous.buyer_name is not distinct from buyer and previous.notes=note then
      saved:=previous; -- Idempotent retry after a committed response was lost.
    elsif revision is null or previous.updated_at is distinct from revision then
      raise exception 'This harvest changed elsewhere. Reload before editing it.' using errcode='40001';
    else
      update public.pond_harvest_records set harvest_date=day,is_partial=partial,weight_kg=weight,
        count_per_kg=shrimp_count,price_per_kg=price,buyer_name=coalesce(buyer,''),notes=note,entered_by=auth.uid()
        where id=entry_id returning * into saved;
      insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
        values(auth.uid(),'RECORD_UPDATED','pond_harvest_record',entry_id,to_jsonb(previous),to_jsonb(saved));
    end if;
  else
    if exists(select 1 from public.pond_harvest_records where id=entry_id) then
      raise exception 'This harvest belongs to another pond.' using errcode='42501'; end if;
    if revision is not null then
      raise exception 'This harvest was removed elsewhere. Reload before adding a new record.' using errcode='40001'; end if;
    if price is null then raise exception 'Enter a positive price per kg.' using errcode='22023'; end if;
    insert into public.pond_harvest_records(id,pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,buyer_name,notes,entered_by)
      values(entry_id,p_pond,crop.id,day,partial,weight,shrimp_count,price,round(weight*price,2),coalesce(buyer,''),note,auth.uid()) returning * into saved;
    insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
      values(auth.uid(),'RECORD_ADDED','pond_harvest_record',entry_id,to_jsonb(saved));
  end if;
  return (case when financial then to_jsonb(saved) else to_jsonb(saved)-'price_per_kg'-'total_price'-'buyer_name' end)
    ||jsonb_build_object('_can_view_financials',financial,'source','QUICK_INPUT');
end $$;
revoke all on function public.save_harvest_observation(uuid,jsonb) from public,anon;
grant execute on function public.save_harvest_observation(uuid,jsonb) to authenticated;

create or replace function public.delete_harvest_observation(p_pond uuid,p_entry uuid,p_expected_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; previous public.pond_harvest_records;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p_entry is null or p.status is distinct from 'ACTIVE' or crop.id is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  select * into previous from public.pond_harvest_records where id=p_entry and pond_id=p_pond for update;
  if not found then
    if exists(select 1 from public.pond_harvest_records where id=p_entry) then
      raise exception 'This harvest belongs to another pond.' using errcode='42501'; end if;
    return;
  end if;
  if previous.crop_id is distinct from crop.id then
    raise exception 'This harvest belongs to a previous pond cycle.' using errcode='22023'; end if;
  if p_expected_revision is null or previous.updated_at is distinct from p_expected_revision then
    raise exception 'This harvest changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  delete from public.pond_harvest_records where id=p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
    values(auth.uid(),'RECORD_DELETED','pond_harvest_record',p_entry,to_jsonb(previous));
end $$;
revoke all on function public.delete_harvest_observation(uuid,uuid,timestamptz) from public,anon;
grant execute on function public.delete_harvest_observation(uuid,uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
