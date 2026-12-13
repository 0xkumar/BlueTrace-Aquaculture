-- Update a personal block atomically without changing farming records.
begin;

create or replace function public.update_pond_block(
  p_block uuid, p_name text, p_pond_ids uuid[] default '{}'
) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_name text:=btrim(regexp_replace(p_name,'[[:space:]]+',' ','g'));
  v_pond_ids uuid[];
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  -- Shares the create lock so edits and creates cannot assign the same pond.
  perform 1 from public.profiles where id=auth.uid() for update;
  if not exists(select 1 from public.pond_blocks where id=p_block and user_id=auth.uid()) then
    raise exception 'This block is no longer available.' using errcode='42501';
  end if;
  if v_name is null or char_length(v_name) not between 1 and 60 then
    raise exception 'Enter a block name, up to 60 characters.' using errcode='22023';
  end if;
  if exists(select 1 from public.pond_blocks
    where user_id=auth.uid() and id<>p_block and lower(name)=lower(v_name)) then
    raise exception 'A block with this name already exists.' using errcode='22023';
  end if;
  if exists(select 1 from unnest(coalesce(p_pond_ids,'{}'::uuid[])) id
    where id is null or not public.can_access_pond(id)) then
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
revoke all on function public.update_pond_block(uuid,text,uuid[]) from public,anon,authenticated;
grant execute on function public.update_pond_block(uuid,text,uuid[]) to authenticated;

notify pgrst,'reload schema';
commit;
