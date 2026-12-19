-- Explicit farm scopes for creation, reports, teams, and personal pond blocks.
begin;
create or replace function public.create_farm_workspace(p_name text,p_location text,p_request uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_name text:=btrim(regexp_replace(p_name,'[[:space:]]+',' ','g')); v_location text:=btrim(p_location); f public.farms;
begin
 if not public.has_app_data_access() or not exists(select 1 from public.profiles where id=auth.uid() and user_type in ('FARMER','ADMIN')) then
  raise exception 'Sign in with an active farmer account.' using errcode='42501'; end if;
 if p_request is null or char_length(v_name) not between 1 and 120 or v_name is null
  or v_location is null or char_length(v_location) not between 1 and 240 then
  raise exception 'Enter a farm name and location.' using errcode='22023'; end if;
 perform 1 from public.profiles where id=auth.uid() for no key update;
 select * into f from public.farms where id=p_request;
 if found then
  if f.owner_user_id<>auth.uid() or f.name<>v_name or f.location_text is distinct from v_location or f.archived_at is not null then
   raise exception 'This creation request was already used.' using errcode='22023'; end if;
  return f.id;
 end if;
 if exists(select 1 from public.farm_reset_requests where previous_farm_id=p_request) then
  raise exception 'This farm was already reset. Start a new farm creation.' using errcode='22023'; end if;
 if exists(select 1 from public.farms where owner_user_id=auth.uid() and archived_at is null and lower(name)=lower(v_name)) then
  raise exception 'You already have a farm with this name.' using errcode='22023'; end if;
 insert into public.farms(id,owner_user_id,name,location_text) values(p_request,auth.uid(),v_name,v_location);
 return p_request;
end $$;
revoke all on function public.create_farm_workspace(text,text,uuid) from public,anon;
grant execute on function public.create_farm_workspace(text,text,uuid) to authenticated;

-- Explicit farm IDs already supplied by these RPCs must be checked against
-- membership, rather than the first farm belonging to the account.
drop policy if exists report_selection_read on public.farmer_report_selections;
create policy report_selection_read on public.farmer_report_selections for select to authenticated
 using(owner_user_id=auth.uid() and public.is_farm_member(farm_id));
create or replace function public.get_farm_report_cycles(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_farm uuid:=p_farm;v_pond record;v_ponds jsonb:='[]';v_cycles jsonb:='[]';
begin
  if v_farm is null or not public.is_farm_member(v_farm) then raise exception 'No current farm is available for Reports.' using errcode='42501'; end if;
  for v_pond in select p.* from public.ponds p where p.farm_id=v_farm and public.can_access_pond(p.id) order by p.name,p.id loop
    v_ponds:=v_ponds||jsonb_build_array(jsonb_build_object('id',v_pond.id,'name',v_pond.name,'area_square_meters',v_pond.area_square_meters));
    v_cycles:=v_cycles||coalesce(public.get_pond_cycles(v_pond.id),'[]'::jsonb);
  end loop;
  return jsonb_build_object('farm',(select jsonb_build_object('id',id,'name',name) from public.farms where id=v_farm),'ponds',v_ponds,'cycles',v_cycles);
end $$;

create or replace function public.save_farmer_report_selection(p_farm uuid,p_name text,p_cycle_ids uuid[],p_id uuid default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_name text:=regexp_replace(btrim(p_name),'\s+',' ','g');v_ids uuid[];v_row public.farmer_report_selections;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Reports are available only in the current farm.' using errcode='42501'; end if;
  if v_name is null or char_length(v_name) not between 1 and 60 then raise exception 'Enter a report name, up to 60 characters.' using errcode='22023'; end if;
  select array_agg(id order by id) into v_ids from (select distinct unnest(p_cycle_ids) id) ids;
  if coalesce(cardinality(v_ids),0) not between 1 and 10000 or array_position(v_ids,null) is not null then
    raise exception 'Choose at least one cycle (up to 10000).' using errcode='22023'; end if;
  if exists(select 1 from unnest(v_ids) selected(cycle_id) where not exists(select 1 from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id where c.id=selected.cycle_id and p.farm_id=p_farm and public.can_access_pond(p.id))) then
    raise exception 'Choose accessible cycles in the current farm.' using errcode='42501'; end if;
  if p_id is null then
    insert into public.farmer_report_selections(owner_user_id,farm_id,name,cycle_ids) values(auth.uid(),p_farm,v_name,v_ids) returning * into v_row;
  else
    update public.farmer_report_selections set name=v_name,cycle_ids=v_ids,updated_at=now()
    where id=p_id and owner_user_id=auth.uid() and farm_id=p_farm returning * into v_row;
    if not found then raise exception 'This saved report is no longer available.' using errcode='42501'; end if;
  end if;
  return to_jsonb(v_row);
end $$;

create or replace function public.delete_farmer_report_selection(p_farm uuid,p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
  delete from public.farmer_report_selections where id=p_id and farm_id=p_farm and owner_user_id=auth.uid();
end $$;

create or replace function public.generate_farmer_cycle_report(p_farm uuid,p_cycle_ids uuid[],p_saved_id uuid default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_ids uuid[];v_entry record;v_archive jsonb;v_archives jsonb:='[]';v_fin jsonb;v_alloc jsonb;v_count integer:=0;
begin
  if not public.is_farm_member(p_farm) then raise exception 'Reports are available only in the current farm.' using errcode='42501'; end if;
  select array_agg(id order by id) into v_ids from (select distinct unnest(p_cycle_ids) id) ids;
  if coalesce(cardinality(v_ids),0) not between 1 and 10000 or array_position(v_ids,null) is not null then raise exception 'Choose at least one cycle (up to 10000).' using errcode='22023'; end if;
  if p_saved_id is not null and not exists(select 1 from public.farmer_report_selections where id=p_saved_id and farm_id=p_farm and owner_user_id=auth.uid()) then raise exception 'Saved report access not granted.' using errcode='42501'; end if;
  for v_entry in
    select c.*,p.name as pond_name,p.area_square_meters from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id
    where c.id=any(v_ids) and p.farm_id=p_farm and public.can_access_pond(p.id)
    order by c.stocking_date desc,c.id
  loop
    v_archive:=public.get_pond_cycle_history(v_entry.pond_id,v_entry.id)
      -'trays'-'water_reports'-'microbiology_reports'-'counts'-'feed_days';
    v_fin:=v_archive->'financials';
    if public.can_view_pond_financials(v_entry.pond_id) and jsonb_typeof(v_fin)='object' then
      select jsonb_build_object(
        'feed_cost_transfer_rupees',coalesce(sum(case when a.destination_crop_id=v_entry.id then a.feed_cost_rupees else -a.feed_cost_rupees end),0),
        'application_cost_transfer_rupees',coalesce(sum(case when a.destination_crop_id=v_entry.id then a.application_cost_rupees else -a.application_cost_rupees end),0),
        'seed_and_transport_transfer_rupees',coalesce(sum(case when a.destination_crop_id=v_entry.id then a.pl_cost_rupees+a.transport_cost_rupees else -a.pl_cost_rupees-a.transport_cost_rupees end),0),
        'other_expense_transfer_rupees',coalesce(sum(case when a.destination_crop_id=v_entry.id then a.other_cost_rupees else -a.other_cost_rupees end),0)) into v_alloc
      from public.pond_nursery_transfer_allocations a where a.source_crop_id=v_entry.id or a.destination_crop_id=v_entry.id;
      v_archive:=jsonb_set(v_archive,'{financials}',v_fin||v_alloc);
    end if;
    v_archives:=v_archives||jsonb_build_array(jsonb_build_object('pond',jsonb_build_object('id',v_entry.pond_id,'name',v_entry.pond_name,'area_square_meters',v_entry.area_square_meters),
      'display_number',(select n from (select c.id,row_number() over(partition by extract(year from c.stocking_date) order by c.stocking_date,coalesce(c.cycle_number,0),c.id) n from public.pond_crop_cycles c where c.pond_id=v_entry.pond_id) numbered where id=v_entry.id),
      'archive',v_archive));
    v_count:=v_count+1;
  end loop;
  if v_count=0 then raise exception 'These cycles are no longer available. Refresh the cycle list.' using errcode='22023'; end if;
  if p_saved_id is not null then update public.farmer_report_selections set viewed_at=now() where id=p_saved_id and owner_user_id=auth.uid(); end if;
  return jsonb_build_object('farm_id',p_farm,'farm_name',(select name from public.farms where id=p_farm),'generated_at',now(),'archives',v_archives,'unavailable',cardinality(v_ids)-v_count);
end $$;

revoke all on function public.get_farm_report_cycles(uuid) from public,anon;
grant execute on function public.get_farm_report_cycles(uuid) to authenticated;

create or replace function public.get_farm_team(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_owner boolean;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
 select owner_user_id=auth.uid() into v_owner from public.farms where id=p_farm;
 return jsonb_build_object('owner',v_owner,
  'members',coalesce((select jsonb_agg(row order by row->>'role',row->>'name') from (
   select jsonb_build_object('id',null,'user_id',p.id,'name',p.full_name,'role','OWNER','permission','WRITE','status','ACTIVE') row
    from public.farms f join public.profiles p on p.id=f.owner_user_id where f.id=p_farm
   union all
   select jsonb_build_object('id',m.id,'user_id',m.user_id,'name',p.full_name,'role',m.role,'permission',m.default_permission_level,
    'status',m.status,'can_view_financials',m.can_view_financials,'pond_count',(select count(*) from public.farm_member_pond_access a where a.farm_member_id=m.id))
    from public.farm_members m join public.profiles p on p.id=m.user_id join public.farms f on f.id=m.farm_id
    where m.farm_id=p_farm and m.status='ACTIVE' and m.user_id<>f.owner_user_id and (v_owner or m.user_id=auth.uid())
  ) entries),'[]'::jsonb),
  'invitations',case when v_owner then coalesce((select jsonb_agg(jsonb_build_object('id',id,'mobile',mobile,'role',role,'expires_at',expires_at))
    from public.farm_invitations where farm_id=p_farm and status='PENDING' and expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function public.get_farm_team(uuid) from public,anon;
grant execute on function public.get_farm_team(uuid) to authenticated;

create or replace function public.remove_farm_team_member(p_farm uuid,p_member uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.farms where id=p_farm and owner_user_id=auth.uid() and archived_at is null and public.has_app_data_access() for update;
 if not found then raise exception 'Only this farm’s owner can manage its team.' using errcode='42501'; end if;
 update public.farm_members set status='REMOVED' where id=p_member and farm_id=p_farm and user_id<>auth.uid();
 if not found then raise exception 'Member not found in this farm.' using errcode='22023'; end if;
end $$;
revoke all on function public.remove_farm_team_member(uuid,uuid) from public,anon;
grant execute on function public.remove_farm_team_member(uuid,uuid) to authenticated;

-- Custom feed definitions are visible only through farms that actually use
-- them. Platform catalog choices remain shared. Operational records and stock
-- retain their existing pond and farm authorization checks.
create or replace function public.can_read_farm_feed_product(p_feed uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.has_app_data_access() and (
  exists(select 1 from public.feed_products where id=p_feed and platform_managed)
  or exists(select 1 from public.farm_feed_catalog_links link where link.feed_product_id=p_feed and public.is_farm_member(link.farm_id))
 );
$$;
revoke all on function public.can_read_farm_feed_product(uuid) from public,anon;
grant execute on function public.can_read_farm_feed_product(uuid) to authenticated;
drop policy if exists feed_products_read on public.feed_products;
create policy feed_products_read on public.feed_products for select to authenticated
 using(public.is_platform_admin() or public.can_read_farm_feed_product(id));

-- Existing per-account blocks are assigned to their ponds' farm. A historical
-- block spanning farms is split without moving or deleting any pond records.
alter table public.pond_blocks add column if not exists farm_id uuid references public.farms(id) on delete cascade;
drop index if exists public.pond_blocks_user_name;
do $$ declare b record; farm uuid; first_farm uuid; new_block uuid; begin
 for b in select * from public.pond_blocks where farm_id is null order by created_at,id loop
  first_farm:=null;
  for farm in select distinct p.farm_id from public.pond_block_members m join public.ponds p on p.id=m.pond_id where m.block_id=b.id order by p.farm_id loop
   if first_farm is null then
    first_farm:=farm; update public.pond_blocks set farm_id=farm where id=b.id;
   else
    insert into public.pond_blocks(user_id,name,farm_id,created_at) values(b.user_id,b.name,farm,b.created_at) returning id into new_block;
    update public.pond_block_members m set block_id=new_block from public.ponds p where m.block_id=b.id and p.id=m.pond_id and p.farm_id=farm;
   end if;
  end loop;
  if first_farm is null then
   select id into first_farm from public.farms where owner_user_id=b.user_id and archived_at is null order by created_at,id limit 1;
   if first_farm is null then select m.farm_id into first_farm from public.farm_members m join public.farms f on f.id=m.farm_id where m.user_id=b.user_id and m.status='ACTIVE' and f.archived_at is null order by m.created_at,m.id limit 1; end if;
   update public.pond_blocks set farm_id=first_farm where id=b.id;
  end if;
 end loop;
end $$;
create unique index if not exists pond_blocks_user_farm_name on public.pond_blocks(user_id,farm_id,lower(name));

create or replace function public.get_farm_pond_organization(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare data jsonb;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
 data:=public.get_pond_organization();
 return data||jsonb_build_object(
  'blocks',coalesce((select jsonb_agg(block) from jsonb_array_elements(data->'blocks') block where exists(select 1 from public.pond_blocks b where b.id=(block->>'id')::uuid and b.farm_id=p_farm)),'[]'::jsonb),
  'starred_pond_ids',coalesce((select jsonb_agg(pond) from jsonb_array_elements_text(data->'starred_pond_ids') pond where exists(select 1 from public.ponds p where p.id=pond::uuid and p.farm_id=p_farm)),'[]'::jsonb));
end $$;
revoke all on function public.get_farm_pond_organization(uuid) from public,anon;
grant execute on function public.get_farm_pond_organization(uuid) to authenticated;
create or replace function public.create_farm_pond_block(p_farm uuid,p_name text,p_pond_ids uuid[] default '{}') returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_name text:=btrim(regexp_replace(p_name,'[[:space:]]+',' ','g'));
  v_pond_ids uuid[]; v_block uuid;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  -- Serialize this account's creates; the unique keys also enforce these rules
  -- if future writers are introduced.
  perform 1 from public.profiles where id=auth.uid() for no key update;
  if v_name is null or char_length(v_name) not between 1 and 60 then
    raise exception 'Enter a block name, up to 60 characters.' using errcode='22023';
  end if;
  if exists(select 1 from public.pond_blocks where user_id=auth.uid() and farm_id=p_farm and lower(name)=lower(v_name)) then
    raise exception 'A block with this name already exists.' using errcode='22023';
  end if;
  if exists(select 1 from unnest(coalesce(p_pond_ids,'{}'::uuid[])) selected(pond_id)
    where selected.pond_id is null or not public.can_access_pond(selected.pond_id) or not exists(select 1 from public.ponds p where p.id=selected.pond_id and p.farm_id=p_farm)) then
    raise exception 'Choose ponds you can access.' using errcode='42501';
  end if;
  select coalesce(array_agg(distinct id order by id),'{}'::uuid[])
    into v_pond_ids from unnest(coalesce(p_pond_ids,'{}'::uuid[])) id;
  if exists(select 1 from public.pond_block_members
    where user_id=auth.uid() and pond_id=any(v_pond_ids)) then
    raise exception 'A selected pond already belongs to a block.' using errcode='22023';
  end if;
  insert into public.pond_blocks(user_id,name,farm_id) values(auth.uid(),v_name,p_farm) returning id into v_block;
  insert into public.pond_block_members(user_id,block_id,pond_id)
    select auth.uid(),v_block,id from unnest(v_pond_ids) id;
  return jsonb_build_object('id',v_block,'name',v_name,'pond_ids',to_jsonb(v_pond_ids));
end $$;
revoke all on function public.create_farm_pond_block(uuid,text,uuid[]) from public,anon;
grant execute on function public.create_farm_pond_block(uuid,text,uuid[]) to authenticated;

create or replace function public.create_pond_block(p_name text,p_pond_ids uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare farm uuid;
begin
 select p.farm_id into farm from public.ponds p where p.id=any(p_pond_ids) limit 1;
 return public.create_farm_pond_block(coalesce(farm,public.current_report_farm()),p_name,p_pond_ids);
end $$;
create or replace function public.update_pond_block(
  p_block uuid, p_name text, p_pond_ids uuid[] default '{}'
) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_name text:=btrim(regexp_replace(p_name,'[[:space:]]+',' ','g'));
  v_pond_ids uuid[]; v_farm uuid;
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  -- Shares the create lock so edits and creates cannot assign the same pond.
  perform 1 from public.profiles where id=auth.uid() for no key update;
  if not exists(select 1 from public.pond_blocks where id=p_block and user_id=auth.uid()) then
    raise exception 'This block is no longer available.' using errcode='42501';
  end if;
  select farm_id into v_farm from public.pond_blocks where id=p_block and user_id=auth.uid();
  if not public.is_farm_member(v_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
  if v_name is null or char_length(v_name) not between 1 and 60 then
    raise exception 'Enter a block name, up to 60 characters.' using errcode='22023';
  end if;
  if exists(select 1 from public.pond_blocks
    where user_id=auth.uid() and farm_id=v_farm and id<>p_block and lower(name)=lower(v_name)) then
    raise exception 'A block with this name already exists.' using errcode='22023';
  end if;
  if exists(select 1 from unnest(coalesce(p_pond_ids,'{}'::uuid[])) selected(pond_id)
    where selected.pond_id is null or not public.can_access_pond(selected.pond_id) or not exists(select 1 from public.ponds p where p.id=selected.pond_id and p.farm_id=v_farm)) then
    raise exception 'Choose ponds you can access.' using errcode='42501';
  end if;
  select coalesce(array_agg(distinct id order by id),'{}'::uuid[])
    into v_pond_ids from unnest(coalesce(p_pond_ids,'{}'::uuid[])) id;
  if exists(select 1 from public.pond_block_members
    where user_id=auth.uid() and block_id<>p_block and pond_id=any(v_pond_ids)) then
    raise exception 'A selected pond already belongs to another block.' using errcode='22023';
  end if;

  update public.pond_blocks set name=v_name where id=p_block and user_id=auth.uid();
  delete from public.pond_block_members
    where user_id=auth.uid() and block_id=p_block and not (pond_id=any(v_pond_ids));
  insert into public.pond_block_members(user_id,block_id,pond_id)
    select auth.uid(),p_block,id from unnest(v_pond_ids) id on conflict do nothing;
  return jsonb_build_object('id',p_block,'name',v_name,'pond_ids',to_jsonb(v_pond_ids));
end $$;
create or replace function public.get_farm_overview_inputs(p_farm uuid)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
  v record; stock record; sample record;
  metrics jsonb; payload jsonb; result jsonb:='[]'::jsonb;
  today date; available bigint; shifted bigint;
  biomass numeric; population bigint; survival numeric;
  feed numeric; feed_complete boolean; metric_matches boolean;
  retained boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Active farm access required' using errcode='42501';
  end if;

  for v in
    select p.id pond_id,p.species,p.stocking_date,p.total_stocked_pl,
           c.id crop_id,c.cycle_number,f.timezone
    from public.ponds p
    join public.farms f on f.id=p.farm_id and f.archived_at is null
    join public.pond_crop_cycles c on c.pond_id=p.id
      and c.closed_at is null and c.stocking_date=p.stocking_date
    where p.farm_id=p_farm and p.status='ACTIVE' and p.stocking_date is not null
      and p.total_stocked_pl>0 and public.can_access_pond(p.id)
      and (select count(*) from public.pond_crop_cycles open_crop
           where open_crop.pond_id=p.id and open_crop.closed_at is null)=1
    order by p.id
  loop
    today:=(now() at time zone v.timezone)::date;
    if v.stocking_date>today then continue; end if;

    -- The immutable record ledger distinguishes successive crops even if
    -- they close and restart on the same calendar day. No modeled count is
    -- substituted for the latest measured count.
    select s.id,s.count_value,s.sample_date into sample
    from public.count_samples s
    join public.pond_cycle_record_links l on l.source_table='count_samples'
      and l.record_id=s.id::text and l.crop_id=v.crop_id
    where s.pond_id=v.pond_id
      and s.sample_date between v.stocking_date and today
    order by s.sample_date desc,s.created_at desc,s.id desc limit 1;

    select * into stock from public.pond_insights_stock(v.pond_id,today);
    if stock.crop_id=v.crop_id then
      available:=stock.available_pl;
    else
      -- Older helpers break ties on created_at/id. Use the explicitly open
      -- crop's transfers if a legacy same-day restart shares that timestamp.
      select coalesce(sum(t.pl_shifted),0) into shifted
      from public.pond_nursery_transfers t
      where t.source_crop_id=v.crop_id and t.shift_date<=today;
      available:=greatest(0,v.total_stocked_pl-shifted);
    end if;

    -- Both quantities are independent of whether a biological estimate can
    -- currently be produced. The crop total includes opening feed once and
    -- moves inherited nursery feed with the surviving crop allocation.
    feed:=public.pond_cycle_history_feed_total(v.crop_id);
    select t.complete into feed_complete
      from public.pond_insights_total_feed(v.pond_id,today) t;
    if stock.crop_id is distinct from v.crop_id then
      -- Completeness belongs to the explicitly running crop as well.
      select case when c.previous_feed_kg is not null then
               c.previous_feed_through is null or today>=c.previous_feed_through
             else exists(select 1 from public.pond_nursery_transfers t
                         where t.destination_crop_id=c.id)
               or coalesce(c.registered_on-c.stocking_date between 0 and 1,false)
             end into feed_complete
      from public.pond_crop_cycles c where c.id=v.crop_id;
    end if;

    select to_jsonb(m) into metrics
      from public.get_pond_operational_metrics(v.pond_id) m;
    payload:=coalesce(metrics->'calculation_payload_json','{}'::jsonb);
    metric_matches:=metrics is not null
      and payload->>'crop_id'=v.crop_id::text
      and (payload->>'method' is distinct from 'YESTERDAY_FEED'
        or (sample.id is not null
          and metrics->>'latest_count_sample_id'=sample.id::text))
      and (payload->>'available_pl')::bigint=available;
    biomass:=case when metric_matches then (metrics->>'estimated_biomass_kg')::numeric end;
    population:=case when metric_matches then (metrics->>'estimated_population')::bigint end;
    survival:=case when metric_matches then (metrics->>'estimated_survival_percent')::numeric end;
    retained:=coalesce(biomass is not null and
      (coalesce((payload->>'fcr_frozen')::boolean,false)
       or (payload->>'basis_date')::date<today),false);

    -- With no stock left after a nursery shift, biomass/population are known
    -- zeros even when the growth model has no estimate. Survival has no
    -- denominator; feed remains part of this running cycle's records.
    if available=0 then
      biomass:=0; population:=0; survival:=null; retained:=false;
    end if;
    result:=result||jsonb_build_array(jsonb_build_object(
      'pond_id',v.pond_id,'crop_id',v.crop_id,'species',v.species,
      'count_value',sample.count_value,'biomass_kg',biomass,
      'estimated_population',population,'available_pl',available,
      'survival_percent',survival,'total_feed_kg',feed,
      'total_feed_complete',coalesce(feed_complete,false),
      'has_retained_estimate',retained,
      'can_view_value',public.can_view_pond_financials(v.pond_id)
    ));
  end loop;
  return result;
end $$;
revoke all on function public.get_farm_overview_inputs(uuid) from public,anon;
grant execute on function public.get_farm_overview_inputs(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
