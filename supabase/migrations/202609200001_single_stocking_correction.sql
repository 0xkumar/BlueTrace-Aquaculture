-- A crop has one authoritative stocking event. It may be corrected shortly
-- after entry, while retaining its original source and purchase provenance.
create function public.prevent_second_stocking() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.pond_seed_stockings where crop_id=new.crop_id) then
    raise exception 'This pond is already stocked. Correct it within 48 hours instead';
  end if;
  return new;
end $$;

create trigger one_stocking_per_crop
before insert on public.pond_seed_stockings
for each row execute function public.prevent_second_stocking();

create function public.correct_pond_stocking(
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
  if not found then raise exception 'Current crop not found'; end if;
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

revoke all on function public.prevent_second_stocking() from public,anon,authenticated;
revoke all on function public.correct_pond_stocking(uuid,bigint,bigint,date) from public,anon;
grant execute on function public.correct_pond_stocking(uuid,bigint,bigint,date) to authenticated;
