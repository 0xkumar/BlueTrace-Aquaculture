begin;

-- Share the pond lock with Save before checking the deletion tombstone.
-- This also protects older single-entry callers from restoring deleted IDs.
create or replace function public.prevent_deleted_tray_observation_restore() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.ponds where id=new.pond_id for update;
  if exists(select 1 from public.audit_logs where action='RECORD_DELETED'
      and entity_type='pond_tray_check' and entity_id=new.id) then
    raise exception 'This observation was deleted elsewhere. Reload before adding a new observation.' using errcode='40001';
  end if;
  return new;
end $$;
drop trigger if exists prevent_deleted_tray_restore on public.pond_tray_checks;
create trigger prevent_deleted_tray_restore before insert on public.pond_tray_checks
  for each row execute function public.prevent_deleted_tray_observation_restore();
revoke all on function public.prevent_deleted_tray_observation_restore() from public,anon,authenticated;

create or replace function public.delete_feeding_tray_observation(p_pond uuid,p_entry uuid,p_expected_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare pond public.ponds; crop public.pond_crop_cycles; previous public.pond_tray_checks;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=pond.id and closed_at is null;
  if p_entry is null or pond.status is distinct from 'ACTIVE' or crop.id is null then
    raise exception 'Start an active pond cycle first' using errcode='22023'; end if;
  select * into previous from public.pond_tray_checks where id=p_entry for update;
  if not found then return; end if; -- Retry after a lost successful response.
  if previous.pond_id<>pond.id then raise exception 'Observation belongs to another pond' using errcode='42501'; end if;
  if previous.crop_id is distinct from crop.id or previous.feeding_date<crop.stocking_date then
    raise exception 'This observation belongs to a previous pond cycle' using errcode='22023'; end if;
  if p_expected_revision is null or p_expected_revision is distinct from previous.updated_at then
    raise exception 'This observation changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  delete from public.pond_tray_checks where id=p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
    values(auth.uid(),'RECORD_DELETED','pond_tray_check',p_entry);
end $$;
revoke all on function public.delete_feeding_tray_observation(uuid,uuid,timestamptz) from public,anon;
grant execute on function public.delete_feeding_tray_observation(uuid,uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
