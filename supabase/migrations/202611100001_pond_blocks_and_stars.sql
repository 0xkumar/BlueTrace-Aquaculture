-- Pond organization belongs to the signed-in user. Blocks never grant access
-- to ponds, and public bookmarks never copy or retain shared farming data.
begin;

create table if not exists public.pond_blocks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60 and name=btrim(name)),
  created_at timestamptz not null default clock_timestamp(),
  unique(user_id,id)
);
create unique index if not exists pond_blocks_user_name
  on public.pond_blocks(user_id,lower(name));

create table if not exists public.pond_block_members (
  user_id uuid not null,
  block_id uuid not null,
  pond_id uuid not null references public.ponds(id) on delete cascade,
  primary key(user_id,pond_id),
  foreign key(user_id,block_id) references public.pond_blocks(user_id,id) on delete cascade
);
create index if not exists pond_block_members_block on public.pond_block_members(block_id);

create table if not exists public.pond_stars (
  user_id uuid not null references public.profiles(id) on delete cascade,
  pond_id uuid not null references public.ponds(id) on delete cascade,
  primary key(user_id,pond_id)
);
create table if not exists public.shared_pond_stars (
  user_id uuid not null references public.profiles(id) on delete cascade,
  share_code text not null references public.pond_cycle_shares(share_code) on delete cascade,
  primary key(user_id,share_code)
);

-- Only the checked RPCs below can read or write these personal records.
alter table public.pond_blocks enable row level security;
alter table public.pond_block_members enable row level security;
alter table public.pond_stars enable row level security;
alter table public.shared_pond_stars enable row level security;
revoke all on public.pond_blocks,public.pond_block_members,public.pond_stars,
  public.shared_pond_stars from public,anon,authenticated;

create or replace function public.get_pond_organization() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  return jsonb_build_object(
    'blocks',coalesce((select jsonb_agg(jsonb_build_object(
      'id',b.id,'name',b.name,'pond_ids',coalesce((
        select jsonb_agg(m.pond_id order by m.pond_id) from public.pond_block_members m
        where m.block_id=b.id and m.user_id=auth.uid() and public.can_access_pond(m.pond_id)
      ),'[]'::jsonb)) order by b.created_at,b.id)
      from public.pond_blocks b where b.user_id=auth.uid()),'[]'::jsonb),
    'starred_pond_ids',coalesce((select jsonb_agg(s.pond_id order by s.pond_id)
      from public.pond_stars s where s.user_id=auth.uid() and public.can_access_pond(s.pond_id)),'[]'::jsonb),
    'starred_shared_codes',coalesce((select jsonb_agg(s.share_code order by s.share_code)
      from public.shared_pond_stars s where s.user_id=auth.uid()),'[]'::jsonb)
  );
end $$;
revoke all on function public.get_pond_organization() from public,anon,authenticated;
grant execute on function public.get_pond_organization() to authenticated;

create or replace function public.create_pond_block(p_name text,p_pond_ids uuid[] default '{}') returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_name text:=btrim(regexp_replace(p_name,'[[:space:]]+',' ','g'));
  v_pond_ids uuid[]; v_block uuid;
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  -- Serialize this account's creates; the unique keys also enforce these rules
  -- if future writers are introduced.
  perform 1 from public.profiles where id=auth.uid() for update;
  if v_name is null or char_length(v_name) not between 1 and 60 then
    raise exception 'Enter a block name, up to 60 characters.' using errcode='22023';
  end if;
  if exists(select 1 from public.pond_blocks where user_id=auth.uid() and lower(name)=lower(v_name)) then
    raise exception 'A block with this name already exists.' using errcode='22023';
  end if;
  if exists(select 1 from unnest(coalesce(p_pond_ids,'{}'::uuid[])) id
    where id is null or not public.can_access_pond(id)) then
    raise exception 'Choose ponds you can access.' using errcode='42501';
  end if;
  select coalesce(array_agg(distinct id order by id),'{}'::uuid[])
    into v_pond_ids from unnest(coalesce(p_pond_ids,'{}'::uuid[])) id;
  if exists(select 1 from public.pond_block_members
    where user_id=auth.uid() and pond_id=any(v_pond_ids)) then
    raise exception 'A selected pond already belongs to a block.' using errcode='22023';
  end if;
  insert into public.pond_blocks(user_id,name) values(auth.uid(),v_name) returning id into v_block;
  insert into public.pond_block_members(user_id,block_id,pond_id)
    select auth.uid(),v_block,id from unnest(v_pond_ids) id;
  return jsonb_build_object('id',v_block,'name',v_name,'pond_ids',to_jsonb(v_pond_ids));
end $$;
revoke all on function public.create_pond_block(text,uuid[]) from public,anon,authenticated;
grant execute on function public.create_pond_block(text,uuid[]) to authenticated;

create or replace function public.set_pond_starred(
  p_pond uuid default null,p_shared_code text default null,p_starred boolean default true
) returns void
language plpgsql volatile security definer set search_path='' as $$
declare v_code text:=lower(btrim(p_shared_code));
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  if (p_pond is null)=(v_code is null) or p_starred is null
    or (v_code is not null and v_code !~ '^[a-z0-9]{6}$') then
    raise exception 'Choose one pond or a valid shared cycle ID.' using errcode='22023';
  end if;
  if p_pond is not null then
    if not p_starred then
      delete from public.pond_stars where user_id=auth.uid() and pond_id=p_pond;
    else
      if not public.can_access_pond(p_pond) then
        raise exception 'Choose a pond you can access.' using errcode='42501';
      end if;
      insert into public.pond_stars(user_id,pond_id) values(auth.uid(),p_pond) on conflict do nothing;
    end if;
  elsif not p_starred then
    -- Removal remains possible after publication or farm access is revoked.
    delete from public.shared_pond_stars where user_id=auth.uid() and share_code=v_code;
  else
    -- Bookmarks require a successful exact-ID lookup. This prevents the star
    -- endpoint from becoming an unmetered code discovery endpoint.
    if not exists(select 1 from public.pond_share_successful_lookups l
      join public.pond_cycle_shares s on s.crop_id=l.crop_id
      where l.user_id=auth.uid() and s.share_code=v_code)
      or public.shared_pond_cycle_summary(v_code) is null then
      raise exception 'Find an available shared cycle before starring it.' using errcode='42501';
    end if;
    insert into public.shared_pond_stars(user_id,share_code) values(auth.uid(),v_code) on conflict do nothing;
  end if;
end $$;
revoke all on function public.set_pond_starred(uuid,text,boolean) from public,anon,authenticated;
grant execute on function public.set_pond_starred(uuid,text,boolean) to authenticated;

create or replace function public.get_starred_shared_pond(p_code text) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare v_code text:=lower(btrim(p_code));
begin
  if not public.has_app_data_access() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  if not exists(select 1 from public.shared_pond_stars
    where user_id=auth.uid() and share_code=v_code) then return null; end if;
  -- Known saved IDs use the refresh budget, preserving discovery searches.
  if not public.consume_pond_share_lookup('DETAIL') then
    return jsonb_build_object('error','RATE_LIMITED');
  end if;
  return public.shared_pond_cycle_summary(v_code);
end $$;
revoke all on function public.get_starred_shared_pond(text) from public,anon,authenticated;
grant execute on function public.get_starred_shared_pond(text) to authenticated;

notify pgrst,'reload schema';
commit;
