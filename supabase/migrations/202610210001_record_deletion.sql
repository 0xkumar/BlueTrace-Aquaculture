begin;

-- Keep stale editors from recreating a record after another device deletes it.
create or replace function public.prevent_deleted_pond_record_restore() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.audit_logs where action='RECORD_DELETED' and entity_id=new.id
    and entity_type=case when tg_table_name='pond_feed_entries' then 'pond_feed_entry' else 'pond_application_entry' end) then
    raise exception 'This entry was deleted elsewhere. Reload before adding a new entry.' using errcode='40001';
  end if;
  return new;
end $$;
drop trigger if exists prevent_deleted_record_restore on public.pond_feed_entries;
create trigger prevent_deleted_record_restore before insert on public.pond_feed_entries for each row execute function public.prevent_deleted_pond_record_restore();
drop trigger if exists prevent_deleted_record_restore on public.pond_application_entries;
create trigger prevent_deleted_record_restore before insert on public.pond_application_entries for each row execute function public.prevent_deleted_pond_record_restore();
revoke all on function public.prevent_deleted_pond_record_restore() from public,anon,authenticated;

create or replace function public.delete_pond_record_entry(p_pond uuid,p_feed boolean,p_entry uuid,p_expected_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare
  pond public.ponds; old_feed public.pond_feed_entries; old_treatment public.pond_application_entries;
  day date; revision timestamptz; u public.inventory_usage; qty numeric;
  r record; cumulative numeric; allocated numeric; row_cost numeric; cost numeric;
  inventory_setting text; inline_setting text;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  if p_feed is null or p_entry is null or pond.status is distinct from 'ACTIVE'
    or pond.stocking_date is null or not exists(select 1 from public.pond_crop_cycles where pond_id=pond.id and closed_at is null) then
    raise exception 'Start an active pond cycle first' using errcode='22023'; end if;
  if p_feed then
    select * into old_feed from public.pond_feed_entries where id=p_entry;
    if not found then return; end if;
    if old_feed.pond_id<>pond.id then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=old_feed.feed_date; revision:=old_feed.updated_at;
  else
    select * into old_treatment from public.pond_application_entries where id=p_entry;
    if not found then return; end if;
    if old_treatment.pond_id<>pond.id then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=coalesce(old_treatment.treatment_date,(old_treatment.application_date at time zone 'Asia/Kolkata')::date); revision:=old_treatment.updated_at;
  end if;
  if day<pond.stocking_date then raise exception 'Entry belongs to a previous pond cycle' using errcode='22023'; end if;
  if p_expected_revision is null or revision is distinct from p_expected_revision then
    raise exception 'This entry changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  -- Same lock order as Save and other Store writers: pond, products, usage/lots.
  perform 1 from public.inventory_products ip where ip.id in (
    select product_id from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry))) order by ip.id for update;
  inventory_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);
  if p_feed then
    delete from public.pond_feed_entries where id=p_entry;
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and activity_date=day and source_key='feed:'||pond.id||':'||day;
  else delete from public.pond_application_entries where id=p_entry;
  end if;
  for u in select * from public.inventory_usage where pond_id=pond.id and (
    (p_feed and source='Feed' and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry)) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into qty from public.pond_feed_entries where pond_id=pond.id and feed_date=day and inventory_product_id=u.product_id;
    else qty:=0; end if;
    cost:=public.resize_inventory_usage(u.id,qty);
    if qty=0 then delete from public.inventory_usage where id=u.id;
    elsif p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and feed_date=day and inventory_product_id=u.product_id order by session_number loop
        cumulative:=cumulative+r.quantity_kg; row_cost:=round(cost*cumulative/qty,2)-allocated; allocated:=allocated+row_cost;
        update public.pond_feed_entries set cost_snapshot=row_cost,unit_price_snapshot=round(cost/qty,2) where id=r.id;
      end loop;
    end if;
  end loop;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'RECORD_DELETED',case when p_feed then 'pond_feed_entry' else 'pond_application_entry' end,p_entry);
  perform set_config('aqualedger.inventory_write',inventory_setting,true);
  perform set_config('aqualedger.inline_record_write',inline_setting,true);
end $$;
revoke all on function public.delete_pond_record_entry(uuid,boolean,uuid,timestamptz) from public,anon;
grant execute on function public.delete_pond_record_entry(uuid,boolean,uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
