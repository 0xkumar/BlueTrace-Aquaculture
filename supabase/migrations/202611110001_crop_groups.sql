-- Crop suggestions are device-only. A selected label is a permanent cycle fact.
begin;
alter table public.pond_crop_cycles add column if not exists crop_name text;
alter table public.pond_crop_cycles drop constraint if exists pond_crop_cycles_crop_name_check;
alter table public.pond_crop_cycles add constraint pond_crop_cycles_crop_name_check
  check(crop_name is null or (length(crop_name) between 1 and 120
    and crop_name=btrim(crop_name) and lower(crop_name) not in ('enter manually','__manual_crop__')));

-- Keep the established stock allocation and retry checks in the same transaction.
-- A separate RPC preserves compatibility with older app versions.
create or replace function public.start_pond_crop(
  p_pond_id uuid, p_request_id uuid, p_total_seed bigint,
  p_stocking_date date, p_batch_month date, p_check_trays integer,
  p_hatchery text, p_species public.species, p_previous_feed_kg numeric,
  p_from_store boolean, p_crop_name text
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_farm uuid; v_name text; v_existing public.pond_crop_cycles; v_id uuid;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode='42501';
  end if;
  select p.farm_id into v_farm from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond_id and f.owner_user_id=auth.uid() and f.archived_at is null;
  if v_farm is null then
    raise exception 'Only the farm owner can start this cycle' using errcode='42501';
  end if;
  -- Use the same farm-before-pond order as start_pond_cycle and Store writers.
  perform 1 from public.farms where id=v_farm for update;
  perform 1 from public.ponds where id=p_pond_id for update;
  v_name:=btrim(regexp_replace(p_crop_name,'\s+',' ','g'));
  if v_name is null or length(v_name) not between 1 and 120
    or lower(v_name) in ('enter manually','__manual_crop__') or v_name ~ '[[:cntrl:]]' then
    raise exception 'Enter a crop name, up to 120 characters' using errcode='22023';
  end if;
  select * into v_existing from public.pond_crop_cycles where id=p_request_id;
  if found and v_existing.crop_name is distinct from v_name then
    raise exception 'Request already used with different crop details' using errcode='22023';
  end if;
  v_id:=public.start_pond_cycle(p_pond_id,p_request_id,p_total_seed,p_stocking_date,
    p_batch_month,p_check_trays,p_hatchery,p_species,p_previous_feed_kg,p_from_store);
  if v_existing.id is null then
    update public.pond_crop_cycles set crop_name=v_name where id=v_id;
  end if;
  return v_id;
end $$;
revoke all on function public.start_pond_crop(uuid,uuid,bigint,date,date,integer,text,public.species,numeric,boolean,text) from public,anon,authenticated;
grant execute on function public.start_pond_crop(uuid,uuid,bigint,date,date,integer,text,public.species,numeric,boolean,text) to authenticated;

-- A shifted culture keeps the crop label of its recorded source cycle. The
-- transfer and its label snapshot commit together, including chained shifts.
create or replace function public.inherit_nursery_crop_name() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  update public.pond_crop_cycles destination set crop_name=source.crop_name
    from public.pond_crop_cycles source
    where source.id=new.source_crop_id and source.pond_id=new.source_pond_id
      and destination.id=new.destination_crop_id and destination.pond_id=new.destination_pond_id
      and destination.crop_name is null and source.crop_name is not null;
  return new;
end $$;
revoke all on function public.inherit_nursery_crop_name() from public,anon,authenticated;
drop trigger if exists inherit_nursery_crop_name on public.pond_nursery_transfers;
create trigger inherit_nursery_crop_name after insert on public.pond_nursery_transfers
  for each row execute function public.inherit_nursery_crop_name();
notify pgrst,'reload schema';
commit;
