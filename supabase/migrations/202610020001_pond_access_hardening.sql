-- Enforce pond tenancy at the database boundary, including direct REST writes.
-- Existing owner data stays in place; privileged workflows retain their grants.
create or replace function public.has_app_data_access() returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles where id=auth.uid()
    and status='ACTIVE' and user_type<>'TECHNICIAN')
$$;

alter table public.farm_members add column default_permission_level text not null
  default 'WRITE' check (default_permission_level in ('READ','WRITE'));

-- Preserve READ scope for invitations claimed before this column existed.
with latest as (
  select distinct on (farm_id,claimed_by) farm_id,claimed_by,permission_level
  from public.farm_invitations where status='CLAIMED' and claimed_by is not null
  order by farm_id,claimed_by,claimed_at desc nulls last,created_at desc
)
update public.farm_members m set default_permission_level=i.permission_level
from latest i where i.farm_id=m.farm_id and i.claimed_by=m.user_id;



create or replace function public.is_farm_member(p_farm uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(select 1 from public.farms f where f.id=p_farm and f.owner_user_id=auth.uid() and f.archived_at is null)
  or exists(select 1 from public.farm_members fm where fm.farm_id=p_farm and fm.user_id=auth.uid() and fm.status='ACTIVE' and exists(select 1 from public.farms f where f.id=fm.farm_id and f.archived_at is null)));
$$;

create or replace function public.can_access_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE'
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or a.pond_id=p.id)
    ))
  ));
$$;

create or replace function public.can_write_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.role in ('MANAGER','WORKER')
        and ((fm.default_permission_level='WRITE' and not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id)) or (a.pond_id=p.id and a.permission_level='WRITE'))
    ))
  ));
$$;

create or replace function public.can_view_pond_financials(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.can_access_pond(p_pond) and (select exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond and f.owner_user_id=auth.uid())
  or exists(select 1 from public.ponds p join public.farm_members fm on fm.farm_id=p.farm_id where p.id=p_pond and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_financials=true));
$$;

-- Identity and lifecycle fields can only change inside trusted workflows.
revoke update on public.farms,public.ponds,public.farm_members,
  public.farm_member_pond_access,public.count_samples,
  public.pond_application_entries,public.pond_feed_day_details from authenticated;
grant update(name,location_text,latitude,longitude,timezone,currency,archived_at)
  on public.farms to authenticated;
grant update(name,notes,boundary_geojson,check_tray_count,planned_total_seed,
  planned_stocking_date,hatchery_name) on public.ponds to authenticated;
grant update(role,can_view_financials,can_view_market,status,default_permission_level)
  on public.farm_members to authenticated;
grant update(permission_level) on public.farm_member_pond_access to authenticated;
grant update(pond_id,sample_date,count_value,notes,entered_by) on public.count_samples to authenticated;
grant update(application_date,catalog_item_id,display_name_snapshot,quantity,unit,
  amount,treatment_date,product_type,entered_by) on public.pond_application_entries to authenticated;
grant update(pond_id,feed_date,feeding_time,fasting,notes,entered_by) on public.pond_feed_day_details to authenticated;

-- PostgREST upserts SET the conflict columns too. Permit unchanged values,
-- but prevent a row from being moved to a different pond.
create function public.keep_record_pond() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.pond_id is distinct from old.pond_id then
    raise exception 'A record cannot be moved to another pond' using errcode='42501';
  end if;
  return new;
end $$;
create trigger keep_record_pond before update on public.count_samples
  for each row execute function public.keep_record_pond();
create trigger keep_record_pond before update on public.pond_feed_day_details
  for each row execute function public.keep_record_pond();

drop policy feed_day_update on public.pond_feed_day_details;
create policy feed_day_update on public.pond_feed_day_details for update to authenticated
  using(public.can_write_pond(pond_id))
  with check(public.can_write_pond(pond_id) and entered_by=auth.uid());

create function public.validate_farm_pond_assignment() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from public.farm_members m join public.ponds p
      on p.farm_id=m.farm_id where m.id=new.farm_member_id and p.id=new.pond_id) then
    raise exception 'Assigned ponds must belong to the member farm' using errcode='23514';
  end if;
  return new;
end $$;
create trigger validate_farm_pond_assignment before insert or update on public.farm_member_pond_access
  for each row execute function public.validate_farm_pond_assignment();

create function public.validate_farm_timezone() returns trigger
language plpgsql set search_path='' as $$
begin
  if not exists(select 1 from pg_catalog.pg_timezone_names where name=new.timezone) then
    raise exception 'Choose a valid farm timezone' using errcode='22023';
  end if;
  return new;
end $$;
create trigger validate_farm_timezone before insert or update of timezone on public.farms
  for each row execute function public.validate_farm_timezone();


create or replace function public.claim_farm_invitation(p_invite_code text) returns public.farm_members language plpgsql security definer set search_path=public as $$
declare v_i public.farm_invitations; v_p public.profiles; v_m public.farm_members; v_pond uuid; v_verified_phone text;
begin
  if not public.has_app_data_access() then raise exception 'Technicians cannot join farms' using errcode='42501'; end if;
  select * into v_p from public.profiles where id=auth.uid();
  select * into v_i from public.farm_invitations where invite_code=lower(trim(p_invite_code)) for update;
  if not found or v_i.status<>'PENDING' then raise exception 'Invitation is invalid or no longer active'; end if;
  if v_i.expires_at<now() then update public.farm_invitations set status='EXPIRED' where id=v_i.id; raise exception 'Invitation has expired'; end if;
  select phone into v_verified_phone from auth.users
    where id=auth.uid() and phone_confirmed_at is not null;
  if v_verified_phone is null or
      regexp_replace(v_verified_phone,'[^0-9]','','g') is distinct from
      regexp_replace(v_i.mobile,'[^0-9]','','g') then raise exception 'Sign in with the mobile number that received this invitation' using errcode='42501'; end if;
  if not exists(select 1 from public.farms where id=v_i.farm_id and archived_at is null)
      or exists(select 1 from unnest(v_i.pond_ids) id where not exists(
        select 1 from public.ponds p where p.id=id and p.farm_id=v_i.farm_id)) then
    raise exception 'Invitation no longer matches an active farm' using errcode='42501';
  end if;
  insert into public.farm_members(farm_id,user_id,role,can_view_financials,can_view_market,default_permission_level,status,invited_by,joined_at)
  values(v_i.farm_id,auth.uid(),v_i.role,v_i.can_view_financials,v_i.can_view_market,v_i.permission_level,'ACTIVE',v_i.invited_by,now())
  on conflict(farm_id,user_id) do update set role=excluded.role,can_view_financials=excluded.can_view_financials,can_view_market=excluded.can_view_market,default_permission_level=excluded.default_permission_level,status='ACTIVE',joined_at=now()
  returning * into v_m;
  delete from public.farm_member_pond_access where farm_member_id=v_m.id;
  if cardinality(v_i.pond_ids)>0 then
    foreach v_pond in array v_i.pond_ids loop
      insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values(v_m.id,v_pond,v_i.permission_level)
      on conflict(farm_member_id,pond_id) do update set permission_level=excluded.permission_level;
    end loop;
  end if;
  update public.farm_invitations set status='CLAIMED',claimed_by=auth.uid(),claimed_at=now() where id=v_i.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CLAIMED','farm_member',v_m.id,to_jsonb(v_m));
  return v_m;
end $$;

create or replace function public.record_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer,
  p_feed_product_id uuid,
  p_quantity_kg numeric,
  p_session_label text default null,
  p_idempotency_key uuid default gen_random_uuid()
) returns public.pond_feed_entries language plpgsql security definer set search_path=public as $$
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
  if not exists(select 1 from public.feed_products where id=p_feed_product_id and active) then
    raise exception 'Choose an active feed product' using errcode='22023';
  end if;

  select * into v_existing from public.pond_feed_entries
    where pond_id=p_pond_id and feed_date=p_feed_date and session_number=p_session_number for update;
  if found and v_existing.created_at <= now() - interval '48 hours' then
    raise exception 'Feed entry is locked after 48 hours';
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
  ) on conflict(pond_id,feed_date,session_number) do update set
    session_label=coalesce(excluded.session_label,pond_feed_entries.session_label),
    feed_product_id=excluded.feed_product_id,
    quantity_kg=excluded.quantity_kg,
    unit_price_snapshot=v_price,
    entered_by=auth.uid(),
    updated_at=now()
  returning * into v_entry;

  -- Adding feed clears a previous fasting marker in the same transaction.
  update public.pond_feed_day_details set fasting=false,entered_by=auth.uid()
    where pond_id=p_pond_id and feed_date=p_feed_date and fasting;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when v_existing.id is null then 'FEED_RECORDED' else 'FEED_CORRECTED' end,'pond_feed_entry',v_entry.id,to_jsonb(v_entry));
  return v_entry;
end $$;

create or replace function public.correct_pond_stocking(
  p_stocking_id uuid,
  p_purchased bigint,
  p_bonus bigint,
  p_stocking_date date
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  s public.pond_seed_stockings;
  p public.ponds;
  a public.seed_agreements;
  c public.pond_crop_cycles;
  used_p bigint;
  used_b bigint;
  v_today date;
  v_pond_id uuid;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select pond_id into v_pond_id from public.pond_seed_stockings where id=p_stocking_id;
  if not found then raise exception 'Stocking record not found'; end if;
  select * into p from public.ponds where id=v_pond_id for update;
  if not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can correct this stocking' using errcode='42501';
  end if;
  select * into s from public.pond_seed_stockings where id=p_stocking_id for update;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if s.entered_by<>auth.uid() then raise exception 'Only the farmer who recorded this stocking can correct it' using errcode='42501'; end if;
  if s.created_at <= now() - interval '48 hours' then raise exception 'Stocking is locked after 48 hours'; end if;
  if p_purchased is null or p_bonus is null or p_purchased<0 or p_bonus<0
    or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then
    raise exception 'Check stocking quantities and date';
  end if;
  select * into c from public.pond_crop_cycles where id=s.crop_id for update;
  if not found or c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only an active crop can be corrected' using errcode='22023'; end if;
  if exists(select 1 from public.pond_feed_entries where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.count_samples where pond_id=p.id and sample_date<p_stocking_date)
    or exists(select 1 from public.pond_application_entries where pond_id=p.id and treatment_date<p_stocking_date)
    or exists(select 1 from public.pond_water_reports where crop_id=c.id and report_date<p_stocking_date)
    or exists(select 1 from public.pond_vibrio_reports where crop_id=c.id and report_date<p_stocking_date)
    or exists(select 1 from public.pond_harvest_records where crop_id=c.id and harvest_date<p_stocking_date)
    or exists(select 1 from public.pond_feed_day_details where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.pond_tray_checks t join public.farms f on f.id=p.farm_id
      where t.crop_id=c.id and (t.feeding_at at time zone f.timezone)::date<p_stocking_date) then
    raise exception 'Stocking cannot be moved after existing pond records' using errcode='22023';
  end if;
  if s.seed_agreement_id is not null then
    select * into a from public.seed_agreements where id=s.seed_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Purchase details no longer match this stocking';
    end if;
    if p_stocking_date<a.purchase_date then raise exception 'Stocking date does not match the purchase'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0)
      into used_p,used_b from public.pond_seed_stockings
      where seed_agreement_id=a.id and id<>s.id;
    if used_p+p_purchased>a.purchased_seed then
      raise exception 'Only % purchased PL are available. Reduce another pond allocation first.', a.purchased_seed-used_p;
    end if;
    if used_b+p_bonus>a.bonus_seed then
      raise exception 'Only % bonus PL are available. Reduce another pond allocation first.', a.bonus_seed-used_b;
    end if;
  end if;
  update public.pond_seed_stockings
    set purchased_pl=p_purchased, bonus_pl=p_bonus, stocking_date=p_stocking_date
    where id=s.id;
  update public.pond_crop_cycles set stocking_date=p_stocking_date where id=c.id;
  update public.ponds set stocking_date=p_stocking_date, purchased_pl=p_purchased, bonus_pl=p_bonus where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKING_CORRECTED','pond_seed_stocking',s.id,
      jsonb_build_object('pond_id',p.id,'agreement_id',s.seed_agreement_id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return s.id;
end $$;

create or replace function public.record_pond_stocking(p_pond_id uuid,p_agreement_id uuid,p_supplier text,p_species public.species,
  p_purchased bigint,p_bonus bigint,p_stocking_date date,p_request_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.ponds; a public.seed_agreements; c public.pond_crop_cycles; s public.pond_seed_stockings;
  used_p bigint; used_b bigint; v_id uuid; v_supplier text; v_today date;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  -- All stock mutations serialize on the pond; purchase lock also prevents cross-pond overspending.
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can stock this pond' using errcode='42501'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if p.status<>'ACTIVE' or p_request_key is null or p_species is null or p_purchased is null or p_bonus is null
    or p_purchased<0 or p_bonus<0 or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then raise exception 'Check stocking quantities and date'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,0));
  select * into s from public.pond_seed_stockings where request_key=p_request_key;
  if found then
    if s.pond_id<>p_pond_id or s.entered_by<>auth.uid() or s.seed_agreement_id is distinct from p_agreement_id or s.purchased_pl<>p_purchased
      or s.bonus_pl<>p_bonus or s.stocking_date<>p_stocking_date or (p_agreement_id is null and s.supplier_name<>coalesce(nullif(trim(p_supplier),''),'Other supplier'))
      or not exists(select 1 from public.pond_crop_cycles where id=s.crop_id and species=p_species) then raise exception 'Request already used with different details'; end if;
    return s.id;
  end if;
  if p_agreement_id is not null then
    select * into a from public.seed_agreements where id=p_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Choose a confirmed purchase for this farm'; end if;
    if a.species<>p_species or p_stocking_date<a.purchase_date then raise exception 'Species or stocking date does not match the purchase'; end if;
    if exists(select 1 from public.seed_pond_allocations where seed_agreement_id=a.id) then raise exception 'This older purchase needs allocation reconciliation before further stocking'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0) into used_p,used_b from public.pond_seed_stockings where seed_agreement_id=a.id;
    if used_p+p_purchased>a.purchased_seed or used_b+p_bonus>a.bonus_seed then raise exception 'Stocking exceeds the remaining purchased or bonus PL'; end if;
    select company_name into v_supplier from public.hatchery_profiles where id=a.hatchery_id;
  else
    v_supplier:=coalesce(nullif(trim(p_supplier),''),'Other supplier');
    if length(v_supplier)>120 then raise exception 'Supplier name is too long'; end if;
  end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if found then
    if c.species<>p_species then raise exception 'Species must match the current crop'; end if;
    if p_stocking_date<c.stocking_date then raise exception 'Stocking cannot predate the current crop'; end if;
  else
    insert into public.pond_crop_cycles(pond_id,species,stocking_date) values(p.id,p_species,p_stocking_date) returning * into c;
  end if;
  insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,seed_agreement_id,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key)
    values(c.id,p.id,p.name,a.id,case when a.id is null then 'EXTERNAL' else 'PARTNER' end,v_supplier,p_purchased,p_bonus,p_stocking_date,auth.uid(),p_request_key) returning id into v_id;
  update public.ponds set species=c.species,stocking_date=c.stocking_date,
    purchased_pl=(select sum(purchased_pl) from public.pond_seed_stockings where crop_id=c.id),
    bonus_pl=(select sum(bonus_pl) from public.pond_seed_stockings where crop_id=c.id) where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKED','pond_seed_stocking',v_id,jsonb_build_object('pond_id',p.id,'agreement_id',a.id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return v_id;
end $$;

create or replace function public.start_quick_cycle(p_pond_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.ponds;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms f where f.id=p.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
    raise exception 'Only the farm owner can start this cycle' using errcode='42501';
  end if;
  if p.status <> 'ACTIVE' then raise exception 'This pond is closed'; end if;
  -- Retrying after a successful start is harmless.
  if exists(select 1 from public.pond_seed_stockings where request_key=p.id and pond_id=p.id) then return; end if;
  if p.planned_total_seed is null or p.planned_stocking_date is null or
      nullif(trim(p.hatchery_name),'') is null or p.check_tray_count < 1 then
    raise exception 'Complete the pond setup before starting a cycle';
  end if;
  -- The user supplies a combined seed total. No purchase or bonus split is
  -- inferred, and entering a hatchery name does not imply verified provenance.
  perform public.record_pond_stocking(p.id,null,p.hatchery_name,p.species,
    p.planned_total_seed,0,p.planned_stocking_date,p.id);
end $$;

create or replace function public.close_pond_cycle(p_pond_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.ponds; c public.pond_crop_cycles;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can close this cycle' using errcode='42501'; end if;
  if p.status='CLOSED' then return; end if;
  if exists(select 1 from public.buyer_deals where pond_id=p.id and status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED')) then
    raise exception 'Complete or withdraw the active buyer deal before closing this cycle'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null for update;
  if not found then raise exception 'This pond has no active cycle'; end if;
  update public.pond_crop_cycles set closed_at=now() where id=c.id;
  update public.ponds set status='CLOSED',closed_at=now() where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'CYCLE_CLOSED','pond_crop_cycle',c.id,jsonb_build_object('pond_id',p.id));
end $$;

create or replace function public.delete_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer
) returns void language plpgsql security definer set search_path=public as $$
declare v_entry public.pond_feed_entries;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond_id and status='ACTIVE' for update;
  if not found then raise exception 'Only active crop feed can be changed' using errcode='22023'; end if;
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

-- One save action must commit feed quantities and daily details together.
create function public.save_daily_feed_record(
  p_pond_id uuid,p_feed_date date,p_feed_product_id uuid,p_sessions numeric[],
  p_total numeric,p_feeding_time time,p_fasting boolean,p_notes text
) returns void language plpgsql security definer set search_path='' as $$
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond_id for update;
  if p_feeding_time is null or p_fasting is null or p_notes is null or length(p_notes)>200 then
    raise exception 'Check feeding time and notes' using errcode='22023'; end if;
  if not p_fasting then
    perform public.record_daily_feed(p_pond_id,p_feed_date,p_feed_product_id,p_sessions,p_total);
  elsif coalesce(p_total,0)<>0 or exists(select 1 from unnest(p_sessions) q where coalesce(q,0)<>0) then
    raise exception 'A fasting day cannot contain feed' using errcode='22023';
  end if;
  insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by)
    values(p_pond_id,p_feed_date,p_feeding_time,p_fasting,btrim(p_notes),auth.uid())
    on conflict(pond_id,feed_date) do update set feeding_time=excluded.feeding_time,
      fasting=excluded.fasting,notes=excluded.notes,entered_by=auth.uid();
end $$;
revoke all on function public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text) from public,anon;
grant execute on function public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text) to authenticated;

create or replace function public.refresh_feed_derived_biomass(p_pond uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_pond public.ponds;
  v_count public.count_samples;
  v_rule public.feed_rules;
  v_doc integer;
  v_today date;
  v_count_age integer;
  v_max_count_age integer;
  v_feed_days integer;
  v_valid_days integer;
  v_average_feed numeric;
  v_biomass numeric;
  v_population bigint;
  v_survival numeric;
begin
  select * into v_pond from public.ponds where id=p_pond and status='ACTIVE';
  if not found or v_pond.stocking_date is null then return; end if;

  select (now() at time zone timezone)::date into v_today from public.farms where id=v_pond.farm_id;
  v_doc := v_today-v_pond.stocking_date+1;
  if v_doc < 15 then return; end if;

  select max_count_age_days,feed_average_days
  into v_max_count_age,v_feed_days
  from public.platform_settings where id=true;

  with daily as (
    select feed_date,sum(quantity_kg)::numeric total_kg
    from public.pond_feed_entries
    where pond_id=p_pond and feed_date<=v_today
    group by feed_date
    having sum(quantity_kg)>0
    order by feed_date desc
    limit coalesce(v_feed_days,3)
  )
  select count(*)::integer,avg(total_kg)::numeric
  into v_valid_days,v_average_feed
  from daily;
  if coalesce(v_valid_days,0)=0 or coalesce(v_average_feed,0)<=0 then
    insert into public.pond_metric_snapshots(pond_id,calculated_at,calculation_payload_json)
      values(p_pond,clock_timestamp(),jsonb_build_object('method','WAITING_FOR_FEED','doc',v_doc));
    return;
  end if;

  select * into v_count
  from public.count_samples
  where pond_id=p_pond
  order by sample_date desc,created_at desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,feed_window_days,average_daily_feed_kg,
      calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_valid_days,v_average_feed,
      jsonb_build_object('method','WAITING_FOR_SIZE','doc',v_doc,'species',v_pond.species)
    );
    return;
  end if;

  v_count_age := v_today-v_count.sample_date;
  if v_doc >= 45 and v_count_age > coalesce(v_max_count_age,8) then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_CURRENT_SIZE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  select * into v_rule
  from public.feed_rules
  where species=v_pond.species
    and active=true
    and effective_from<=now()
    and (effective_to is null or effective_to>now())
    and v_count.average_body_weight_g>=min_abw_g
    and v_count.average_body_weight_g<max_abw_g
  order by version desc,effective_from desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_RULE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  v_biomass := v_average_feed/(v_rule.feed_percent/100.0);
  v_population := round(v_biomass*1000.0/v_count.average_body_weight_g);
  v_survival := case
    when v_pond.total_stocked_pl>0
      then least(100.0,v_population*100.0/v_pond.total_stocked_pl)
    else null
  end;

  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,
    average_daily_feed_kg,estimated_biomass_kg,estimated_population,
    estimated_survival_percent,rule_version,calculation_payload_json
  ) values (
    p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,v_biomass,v_population,
    v_survival,v_rule.version,
    jsonb_build_object(
      'method','FEED_DERIVED',
      'doc',v_doc,
      'average_body_weight_g',v_count.average_body_weight_g,
      'count_value',v_count.count_value,
      'count_age_days',v_count_age,
      'feed_percent',v_rule.feed_percent,
      'species',v_pond.species,
      'rule_id',v_rule.id
    )
  );
end $$;

-- Reuse the authoritative database calculation without returning financial columns.
create function public.recalculate_pond_metrics(p_pond uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  if not public.can_write_pond(p_pond) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond and status='ACTIVE' for update;
  if not found then raise exception 'Choose an active pond' using errcode='22023'; end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  return (select to_jsonb(m) from public.get_pond_operational_metrics(p_pond) m);
end $$;
revoke all on function public.recalculate_pond_metrics(uuid) from public,anon;
grant execute on function public.recalculate_pond_metrics(uuid) to authenticated;


-- Remove implicit anonymous execution without reopening retired RPCs.
-- Preserve existing authenticated/service privileges, including RLS helpers.
do $$ declare f record; begin
  for f in select p.oid,p.oid::regprocedure signature,p.prorettype='trigger'::regtype is_trigger
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef
  loop
    if not f.is_trigger and has_function_privilege('authenticated',f.oid,'EXECUTE') then
      execute format('grant execute on function %s to authenticated',f.signature);
    end if;
    if not f.is_trigger and has_function_privilege('service_role',f.oid,'EXECUTE') then
      execute format('grant execute on function %s to service_role',f.signature);
    end if;
    execute format('revoke execute on function %s from public,anon',f.signature);
    if f.is_trigger then
      execute format('revoke execute on function %s from authenticated',f.signature);
    end if;
  end loop;
end $$;
notify pgrst, 'reload schema';

drop policy ponds_owner_insert on public.ponds;
create policy ponds_owner_insert on public.ponds for insert to authenticated
  with check(public.has_app_data_access() and created_by=auth.uid() and exists(
    select 1 from public.farms f where f.id=farm_id and f.owner_user_id=auth.uid()
      and f.archived_at is null));

drop policy counts_member_update on public.count_samples;
create policy counts_member_update on public.count_samples for update to authenticated
  using(public.can_write_pond(pond_id))
  with check(public.can_write_pond(pond_id) and entered_by=auth.uid());
drop policy apps_member_update on public.pond_application_entries;
create policy apps_member_update on public.pond_application_entries for update to authenticated
  using(public.can_write_pond(pond_id))
  with check(public.can_write_pond(pond_id) and entered_by=auth.uid());

-- NOT VALID preserves old rows while rejecting NaN/infinity on new writes.
do $$ declare t text; predicate text; begin
  foreach t in array array['count_samples','pond_application_entries','manual_expenses',
    'pond_water_reports','pond_vibrio_reports','pond_harvest_records'] loop
    select string_agg(format('(%1$I is null or (%1$I > ''-Infinity''::numeric and %1$I < ''Infinity''::numeric))',a.attname),' and ')
      into predicate from pg_attribute a
      where a.attrelid=('public.'||t)::regclass and a.attnum>0 and not a.attisdropped
        and a.atttypid='numeric'::regtype and a.attgenerated='';
    if predicate is not null then
      execute format('alter table public.%I add constraint %I check (%s) not valid',t,t||'_finite_values',predicate);
    end if;
  end loop;
end $$;
notify pgrst, 'reload schema';
