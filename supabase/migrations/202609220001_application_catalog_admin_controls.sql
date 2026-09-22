-- Platform application catalog items are retired instead of deleted so that
-- historical pond entries keep their original catalog reference.
create or replace function public.set_platform_application_active(
  p_item_id uuid,
  p_active boolean
) returns public.application_catalog_items
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before public.application_catalog_items;
  v_after public.application_catalog_items;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;

  select * into v_before
  from public.application_catalog_items
  where id = p_item_id and scope = 'PLATFORM'
  for update;

  if not found then
    raise exception 'Platform application not found' using errcode = 'P0002';
  end if;

  update public.application_catalog_items
  set active = p_active, updated_at = now()
  where id = p_item_id
  returning * into v_after;

  insert into public.audit_logs(
    actor_user_id, action, entity_type, entity_id, before_json, after_json
  ) values (
    auth.uid(),
    case when p_active then 'APPLICATION_CATALOG_RESTORED' else 'APPLICATION_CATALOG_RETIRED' end,
    'application_catalog_item',
    p_item_id,
    to_jsonb(v_before),
    to_jsonb(v_after)
  );

  return v_after;
end;
$$;

revoke all on function public.set_platform_application_active(uuid, boolean) from public, anon;
grant execute on function public.set_platform_application_active(uuid, boolean) to authenticated;
