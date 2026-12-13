-- Reports read existing cycle ledgers; saving a selection never changes records.
begin;

create or replace function public.current_report_farm() returns uuid
language sql stable security definer set search_path='' as $$
  select id from (
    select f.id,0 as priority,f.created_at from public.farms f
    where f.owner_user_id=auth.uid() and f.archived_at is null and public.has_app_data_access()
    union all
    select f.id,1,m.created_at from public.farm_members m join public.farms f on f.id=m.farm_id
    where m.user_id=auth.uid() and m.status='ACTIVE' and f.archived_at is null and public.has_app_data_access()
  ) farms order by priority,created_at,id limit 1
$$;
revoke all on function public.current_report_farm() from public,anon,authenticated;
grant execute on function public.current_report_farm() to authenticated;

create table if not exists public.farmer_report_selections (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id) on delete cascade,
  farm_id uuid not null references public.farms(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  cycle_ids uuid[] not null check (cardinality(cycle_ids) between 1 and 10000),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), viewed_at timestamptz
);
create unique index if not exists farmer_report_selection_name on public.farmer_report_selections(owner_user_id,farm_id,lower(name));
alter table public.farmer_report_selections enable row level security;
drop policy if exists report_selection_read on public.farmer_report_selections;
create policy report_selection_read on public.farmer_report_selections for select to authenticated
  using(owner_user_id=auth.uid() and farm_id=public.current_report_farm() and public.is_farm_member(farm_id));
revoke all on public.farmer_report_selections from anon,authenticated;
grant select on public.farmer_report_selections to authenticated;

create or replace function public.get_farmer_report_cycles() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_farm uuid:=public.current_report_farm();v_pond record;v_ponds jsonb:='[]';v_cycles jsonb:='[]';
begin
  if v_farm is null then raise exception 'No current farm is available for Reports.' using errcode='42501'; end if;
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
  if p_farm is distinct from public.current_report_farm() or not public.is_farm_member(p_farm) then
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
  if p_farm is distinct from public.current_report_farm() or not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
  delete from public.farmer_report_selections where id=p_id and farm_id=p_farm and owner_user_id=auth.uid();
end $$;

create or replace function public.generate_farmer_cycle_report(p_farm uuid,p_cycle_ids uuid[],p_saved_id uuid default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_ids uuid[];v_entry record;v_archive jsonb;v_archives jsonb:='[]';v_fin jsonb;v_alloc jsonb;v_count integer:=0;
begin
  if p_farm is distinct from public.current_report_farm() or not public.is_farm_member(p_farm) then raise exception 'Reports are available only in the current farm.' using errcode='42501'; end if;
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

revoke all on function public.get_farmer_report_cycles(),public.save_farmer_report_selection(uuid,text,uuid[],uuid),public.delete_farmer_report_selection(uuid,uuid),public.generate_farmer_cycle_report(uuid,uuid[],uuid) from public,anon,authenticated;
grant execute on function public.get_farmer_report_cycles(),public.save_farmer_report_selection(uuid,text,uuid[],uuid),public.delete_farmer_report_selection(uuid,uuid),public.generate_farmer_cycle_report(uuid,uuid[],uuid) to authenticated;
notify pgrst,'reload schema';
commit;
