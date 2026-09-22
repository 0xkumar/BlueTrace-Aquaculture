-- Feed sessions are entered on their feeding day. An entered session can be
-- corrected or removed for 48 hours, after which the audit value is locked.
create or replace function public.record_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer,
  p_feed_product_id uuid,
  p_quantity_kg numeric,
  p_session_label text default null,
  p_idempotency_key uuid default gen_random_uuid()
) returns public.pond_feed_entries language plpgsql security definer set search_path=public as $$
declare v_entry public.pond_feed_entries; v_price numeric; v_existing public.pond_feed_entries;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  if p_feed_date > current_date then raise exception 'Feed date cannot be in the future'; end if;
  if p_session_number <= 0 or p_quantity_kg <= 0 then raise exception 'Session and quantity must be positive'; end if;

  select * into v_existing from public.pond_feed_entries
    where pond_id=p_pond_id and feed_date=p_feed_date and session_number=p_session_number for update;
  if found and v_existing.created_at <= now() - interval '48 hours' then
    raise exception 'Feed entry is locked after 48 hours';
  end if;
  if not found and p_feed_date < current_date then
    raise exception 'New feed sessions can only be added on their feeding day';
  end if;

  if found and v_existing.feed_product_id=p_feed_product_id then
    v_price := v_existing.unit_price_snapshot;
  else
    select fp.price_per_kg into v_price
    from public.feed_prices fp
    where fp.feed_product_id=p_feed_product_id
      and fp.effective_from <= (p_feed_date::timestamp + interval '23 hours 59 minutes 59 seconds')
      and (fp.effective_to is null or fp.effective_to > p_feed_date::timestamp)
    order by fp.effective_from desc limit 1;
    if v_price is null then raise exception 'No effective feed price exists for this product/date'; end if;
  end if;

  insert into public.pond_feed_entries(
    pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,entered_by,client_idempotency_key
  ) values(
    p_pond_id,p_feed_date,p_session_number,p_session_label,p_feed_product_id,p_quantity_kg,v_price,auth.uid(),p_idempotency_key
  ) on conflict(pond_id,feed_date,session_number) do update set
    session_label=excluded.session_label,
    feed_product_id=excluded.feed_product_id,
    quantity_kg=excluded.quantity_kg,
    unit_price_snapshot=v_price,
    entered_by=auth.uid(),
    updated_at=now()
  returning * into v_entry;

  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when v_existing.id is null then 'FEED_RECORDED' else 'FEED_CORRECTED' end,'pond_feed_entry',v_entry.id,to_jsonb(v_entry));
  return v_entry;
end $$;

create function public.delete_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer
) returns void language plpgsql security definer set search_path=public as $$
declare v_entry public.pond_feed_entries;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into v_entry from public.pond_feed_entries
    where pond_id=p_pond_id and feed_date=p_feed_date and session_number=p_session_number for update;
  if not found then return; end if;
  if v_entry.created_at <= now() - interval '48 hours' then
    raise exception 'Feed entry is locked after 48 hours';
  end if;
  delete from public.pond_feed_entries where id=v_entry.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
    values(auth.uid(),'FEED_REMOVED','pond_feed_entry',v_entry.id,to_jsonb(v_entry));
end $$;

drop trigger if exists pond_feed_refresh_biomass on public.pond_feed_entries;
create trigger pond_feed_refresh_biomass
after insert or update or delete on public.pond_feed_entries
for each row execute function public.refresh_biomass_after_feed_change();

revoke all on function public.delete_feed(uuid,date,integer) from public,anon;
grant execute on function public.delete_feed(uuid,date,integer) to authenticated;
