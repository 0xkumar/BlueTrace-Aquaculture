-- Optional lab readings stay NULL when omitted; existing results are preserved.
begin;
alter table public.pond_water_reports
  alter column potassium drop not null,
  alter column sodium drop not null,
  alter column total_ammonia drop not null,
  alter column un_ionised_ammonia drop not null,
  alter column nitrites drop not null;
alter table public.pond_water_reports drop constraint if exists water_full_panel_required;
alter table public.pond_water_reports drop constraint if exists water_sodium_required;
alter table public.pond_water_reports add constraint water_full_panel_required check (
  total_alkalinity is not null and bicarbonates is not null and
  calcium is not null and magnesium is not null and total_hardness is not null and
  days_of_culture is not null and
  (carbonates is not null or (ionised_ammonia is not null and pond_area_acres is not null and water_depth_feet is not null))
) not valid;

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
      'un_ionised_ammonia=(s.r).un_ionised_ammonia,nitrites=(s.r).nitrites,'||
      'notes=case when $1->>''update_water_notes''=''true'' then (s.r).notes else t.notes end';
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
  -- Water notes are now visible and editable as the shrimp condition note.
  -- Older clients cannot clear notes they do not display in their edit form.
  -- Stored context, plate counts, author and crop identity remain intact.
  execute format('update public.%I t set %s from (select jsonb_populate_record(null::public.%I,$1) r) s where t.id=$2 returning to_jsonb(t)',tab,assignments,tab)
    into saved using previous||p_entry,entry_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'RECORD_UPDATED',entity,entry_id,previous,saved);
  return saved;
end $$;
revoke all on function public.update_daily_report_observation(text,uuid,jsonb) from public,anon;
grant execute on function public.update_daily_report_observation(text,uuid,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
