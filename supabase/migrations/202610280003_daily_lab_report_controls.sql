-- One Water and one Microbiology report per pond/day; correct or delete the
-- saved record without changing its cycle identity or unrelated observations.
begin;
alter table public.pond_water_reports add column if not exists updated_at timestamptz not null default clock_timestamp();
alter table public.pond_vibrio_reports add column if not exists updated_at timestamptz not null default clock_timestamp();
create index if not exists pond_water_reports_pond_day_idx on public.pond_water_reports(pond_id,report_date);
create index if not exists pond_vibrio_reports_pond_day_idx on public.pond_vibrio_reports(pond_id,report_date);

-- Existing water validation also recomputes DOC and mapped area on edits.
drop trigger if exists validate_water_report_parameters on public.pond_water_reports;
create trigger validate_water_report_parameters before insert or update on public.pond_water_reports
  for each row execute function public.validate_water_report_parameters();

create or replace function public.guard_daily_lab_report() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; today date; entity text; occupied boolean;
begin
  if tg_table_name not in ('pond_water_reports','pond_vibrio_reports') then
    raise exception 'Unknown report type' using errcode='22023'; end if;
  entity:=case tg_table_name when 'pond_water_reports' then 'pond_water_report' else 'pond_vibrio_report' end;
  select * into p from public.ponds where id=new.pond_id for update;
  if not public.can_write_pond(new.pond_id) or
     (tg_op='INSERT' and new.entered_by is distinct from auth.uid()) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if p.status is distinct from 'ACTIVE' or crop.id is null or new.crop_id is distinct from crop.id or
     (tg_op='UPDATE' and (new.pond_id is distinct from old.pond_id or new.crop_id is distinct from old.crop_id)) then
    raise exception 'This report belongs to a previous or closed pond cycle.' using errcode='22023'; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if new.report_date is null or new.report_date<greatest(crop.stocking_date,p.nursery_effective_date) or new.report_date>today then
    raise exception 'Choose a report date during the active pond cycle.' using errcode='22023'; end if;
  if tg_op='INSERT' and exists(select 1 from public.audit_logs where action='RECORD_DELETED'
      and entity_type=entity and entity_id=new.id) then
    raise exception 'This report was deleted elsewhere. Reload before adding it.' using errcode='40001'; end if;
  -- The pond lock makes simultaneous saves serial. Allow old same-day duplicates
  -- to be corrected or removed individually; the upgrade never discards data.
  if tg_op='INSERT' or new.report_date is distinct from old.report_date then
    execute format('select exists(select 1 from public.%I where pond_id=$1 and report_date=$2 and id<>$3)',tg_table_name)
      into occupied using new.pond_id,new.report_date,new.id;
    if occupied then
      raise exception 'Only one report of this type per pond per day. Edit the saved report for this date.' using errcode='22023'; end if;
  end if;
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $$;
revoke all on function public.guard_daily_lab_report() from public,anon,authenticated;
drop trigger if exists zz_guard_daily_lab_report on public.pond_water_reports;
create trigger zz_guard_daily_lab_report before insert or update on public.pond_water_reports
  for each row execute function public.guard_daily_lab_report();
drop trigger if exists zz_guard_daily_lab_report on public.pond_vibrio_reports;
create trigger zz_guard_daily_lab_report before insert or update on public.pond_vibrio_reports
  for each row execute function public.guard_daily_lab_report();

create or replace function public.update_daily_report_observation(p_kind text,p_pond uuid,p_entry jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; tab text; entity text; assignments text;
  entry_id uuid; revision timestamptz; previous jsonb; saved jsonb;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p.status is distinct from 'ACTIVE' or crop.id is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  if p_kind='water' then
    tab:='pond_water_reports'; entity:='pond_water_report';
    assignments:='report_date=(s.r).report_date,ph=(s.r).ph,salinity=(s.r).salinity,carbonates=(s.r).carbonates,'||
      'bicarbonates=(s.r).bicarbonates,total_alkalinity=(s.r).total_alkalinity,calcium=(s.r).calcium,'||
      'magnesium=(s.r).magnesium,total_hardness=(s.r).total_hardness,potassium=(s.r).potassium,'||
      'sodium=(s.r).sodium,total_ammonia=(s.r).total_ammonia,'||
      'un_ionised_ammonia=(s.r).un_ionised_ammonia,nitrites=(s.r).nitrites';
  elsif p_kind='microbiology' then
    tab:='pond_vibrio_reports'; entity:='pond_vibrio_report';
    assignments:='report_date=(s.r).report_date,yellow_colonies=(s.r).yellow_colonies,green_colonies=(s.r).green_colonies';
  else raise exception 'Unknown report type' using errcode='22023'; end if;
  entry_id:=nullif(p_entry->>'id','')::uuid;
  revision:=nullif(p_entry->>'expected_revision','')::timestamptz;
  if entry_id is null or revision is null or p_entry->>'report_date' is null then
    raise exception 'Reload the saved report before editing it.' using errcode='40001'; end if;
  execute format('select to_jsonb(r) from public.%I r where r.id=$1 and r.pond_id=$2 for update',tab)
    into previous using entry_id,p_pond;
  if previous is null then raise exception 'This report was removed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  if (previous->>'crop_id')::uuid is distinct from crop.id then
    raise exception 'This report belongs to a previous pond cycle.' using errcode='22023'; end if;
  if (previous->>'updated_at')::timestamptz is distinct from revision then
    raise exception 'This report changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  -- The editable fields are fixed above. Stored context, plate counts, notes,
  -- author and crop identity remain intact because these forms do not show them.
  execute format('update public.%I t set %s from (select jsonb_populate_record(null::public.%I,$1) r) s where t.id=$2 returning to_jsonb(t)',tab,assignments,tab)
    into saved using previous||p_entry,entry_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'RECORD_UPDATED',entity,entry_id,previous,saved);
  return saved;
end $$;
revoke all on function public.update_daily_report_observation(text,uuid,jsonb) from public,anon;
grant execute on function public.update_daily_report_observation(text,uuid,jsonb) to authenticated;

create or replace function public.delete_daily_report_observation(p_pond uuid,p_kind text,p_entry uuid,p_expected_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; tab text; entity text; previous jsonb; exists_other boolean;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p.status is distinct from 'ACTIVE' or crop.id is null or p_entry is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  if p_kind='water' then tab:='pond_water_reports'; entity:='pond_water_report';
  elsif p_kind='microbiology' then tab:='pond_vibrio_reports'; entity:='pond_vibrio_report';
  else raise exception 'Unknown report type' using errcode='22023'; end if;
  execute format('select to_jsonb(r) from public.%I r where r.id=$1 and r.pond_id=$2 for update',tab)
    into previous using p_entry,p_pond;
  if previous is null then
    execute format('select exists(select 1 from public.%I where id=$1)',tab) into exists_other using p_entry;
    if exists_other then raise exception 'This report belongs to another pond.' using errcode='42501'; end if;
    return;
  end if;
  if (previous->>'crop_id')::uuid is distinct from crop.id then
    raise exception 'This report belongs to a previous pond cycle.' using errcode='22023'; end if;
  if p_expected_revision is null or (previous->>'updated_at')::timestamptz is distinct from p_expected_revision then
    raise exception 'This report changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  execute format('delete from public.%I where id=$1',tab) using p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
    values(auth.uid(),'RECORD_DELETED',entity,p_entry,previous);
end $$;
revoke all on function public.delete_daily_report_observation(uuid,text,uuid,timestamptz) from public,anon;
grant execute on function public.delete_daily_report_observation(uuid,text,uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
