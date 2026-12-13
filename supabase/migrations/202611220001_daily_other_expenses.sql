-- Daily Other Expenses share the existing, permanently cycle-linked ledger.
begin;
alter table public.manual_expenses add column if not exists daily_input_type text;
alter table public.manual_expenses add column if not exists updated_at timestamptz not null default clock_timestamp();

create or replace function public.validate_daily_other_expense() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; today date; day date;
begin
  if tg_op='DELETE' then
    if old.daily_input_type is null then return old; end if;
  elsif new.daily_input_type is null then
    if tg_op='UPDATE' and old.daily_input_type is not null then
      raise exception 'The expense source cannot be changed' using errcode='22023';
    end if;
    return new;
  end if;
  if not public.can_write_pond(coalesce(new.pond_id,old.pond_id))
    or not public.can_view_pond_financials(coalesce(new.pond_id,old.pond_id)) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501';
  end if;
  select * into p from public.ponds where id=coalesce(new.pond_id,old.pond_id) for update;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if p.status is distinct from 'ACTIVE' or c.id is null then
    raise exception 'Expenses can only be changed in a running cycle' using errcode='22023';
  end if;
  if tg_op<>'INSERT' and (old.crop_id is distinct from c.id or old.pond_id is distinct from p.id) then
    raise exception 'This expense belongs to a previous cycle' using errcode='22023';
  end if;
  if tg_op='DELETE' then return old; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  day:=greatest(c.stocking_date,coalesce(p.nursery_effective_date,c.stocking_date));
  if new.expense_date is null or new.expense_date<day or new.expense_date>today
    or new.crop_id is distinct from c.id or new.category is distinct from 'Other expenses'
    or new.store_pl_record_id is not null or new.cycle_edit_request_id is not null
    or new.currency is distinct from 'INR' or new.amount is null or new.amount<=0
    or new.amount>999999999.99 or length(btrim(new.daily_input_type)) not between 1 and 80
    or btrim(new.daily_input_type)='Enter Manually' or length(coalesce(new.description,''))>300 then
    raise exception 'Check the expense date, type, amount and note' using errcode='22023';
  end if;
  if tg_op='UPDATE' and (new.id<>old.id or new.pond_id<>old.pond_id or new.crop_id<>old.crop_id) then
    raise exception 'Expense identity cannot be changed' using errcode='22023';
  end if;
  if tg_op='INSERT' and exists(select 1 from public.audit_logs where action='RECORD_DELETED'
    and entity_type='daily_other_expense' and entity_id=new.id) then
    raise exception 'This expense was deleted elsewhere. Reload before adding it again.' using errcode='40001';
  end if;
  new.daily_input_type:=btrim(new.daily_input_type);
  new.description:=nullif(btrim(new.description),'');
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $$;
revoke all on function public.validate_daily_other_expense() from public,anon,authenticated;
drop trigger if exists validate_daily_other_expense on public.manual_expenses;
create trigger validate_daily_other_expense before insert or update or delete on public.manual_expenses
  for each row execute function public.validate_daily_other_expense();

create or replace function public.get_other_expense_input(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; rows jsonb;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501';
  end if;
  select * into p from public.ponds where id=p_pond;
  select * into c from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if c.id is null or p.status is distinct from 'ACTIVE' then
    raise exception 'Start a running pond cycle before adding expenses' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.expense_date desc,e.created_at,e.id),'[]'::jsonb) into rows
    from public.manual_expenses e where e.pond_id=p_pond and e.crop_id=c.id and e.daily_input_type is not null;
  return jsonb_build_object('cycle_id',c.id,'stocking_date',c.stocking_date,
    'first_record_date',greatest(c.stocking_date,coalesce(p.nursery_effective_date,c.stocking_date)),
    'expenses',rows);
end $$;
revoke all on function public.get_other_expense_input(uuid) from public,anon;
grant execute on function public.get_other_expense_input(uuid) to authenticated;

create or replace function public.save_other_expense_inputs(p_pond uuid,p_crop uuid,p_date date,p_entries jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; item jsonb; previous public.manual_expenses;
  saved public.manual_expenses; today date; result jsonb:='[]'::jsonb; entry_id uuid; kind text; note text; cost numeric; revision timestamptz;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into c from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p_crop is null or c.id is distinct from p_crop or p.status is distinct from 'ACTIVE' then
    raise exception 'This pond cycle changed. Reload before saving.' using errcode='40001'; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if p_date is null or p_date<greatest(c.stocking_date,coalesce(p.nursery_effective_date,c.stocking_date)) or p_date>today then
    raise exception 'Choose an expense date during the running cycle, up to today' using errcode='22023'; end if;
  if p_entries is null or jsonb_typeof(p_entries)<>'array' or jsonb_array_length(p_entries) not between 1 and 50 then
    raise exception 'Save between 1 and 50 expenses at a time' using errcode='22023'; end if;
  if (select count(*) from jsonb_array_elements(p_entries))<>(select count(distinct value->>'id') from jsonb_array_elements(p_entries)) then
    raise exception 'Duplicate expense identities' using errcode='22023'; end if;
  for item in select value from jsonb_array_elements(p_entries) loop
    entry_id:=(item->>'id')::uuid; kind:=btrim(item->>'type'); note:=nullif(btrim(item->>'note'),'');
    cost:=(item->>'amount')::numeric; revision:=nullif(item->>'revision','')::timestamptz;
    if entry_id is null or kind is null or cost is null or cost<=0 or cost>999999999.99
      or cost<>round(cost,2) then raise exception 'Enter a positive amount with up to 2 decimals' using errcode='22023'; end if;
    select * into previous from public.manual_expenses where id=entry_id for update;
    if found then
      if previous.pond_id<>p_pond or previous.crop_id is distinct from c.id or previous.daily_input_type is null then
        raise exception 'This expense belongs to another pond or cycle' using errcode='42501'; end if;
      if previous.expense_date=p_date and previous.daily_input_type=kind and previous.amount=cost
        and coalesce(previous.description,'')=coalesce(note,'') then
        result:=result||jsonb_build_array(to_jsonb(previous)); continue; end if;
      if revision is null or previous.updated_at is distinct from revision then
        raise exception 'This expense changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
      update public.manual_expenses set expense_date=p_date,daily_input_type=kind,description=note,amount=cost
        where id=entry_id returning * into saved;
    else
      if revision is not null then raise exception 'This expense was removed elsewhere. Reload before saving.' using errcode='40001'; end if;
      insert into public.manual_expenses(id,pond_id,crop_id,expense_date,category,daily_input_type,description,amount,entered_by)
        values(entry_id,p_pond,c.id,p_date,'Other expenses',kind,note,cost,auth.uid()) returning * into saved;
    end if;
    result:=result||jsonb_build_array(to_jsonb(saved));
  end loop;
  return result;
end $$;
revoke all on function public.save_other_expense_inputs(uuid,uuid,date,jsonb) from public,anon;
grant execute on function public.save_other_expense_inputs(uuid,uuid,date,jsonb) to authenticated;

create or replace function public.delete_other_expense_input(p_pond uuid,p_crop uuid,p_entry uuid,p_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare previous public.manual_expenses;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond for update;
  if not exists(select 1 from public.pond_crop_cycles where id=p_crop and pond_id=p_pond and closed_at is null) then
    raise exception 'This pond cycle changed. Reload before deleting.' using errcode='40001'; end if;
  select * into previous from public.manual_expenses where id=p_entry for update;
  if not found then return; end if;
  if previous.pond_id<>p_pond or previous.crop_id is distinct from p_crop or previous.daily_input_type is null then
    raise exception 'This expense belongs to another pond or cycle' using errcode='42501'; end if;
  if p_revision is null or previous.updated_at is distinct from p_revision then
    raise exception 'This expense changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  delete from public.manual_expenses where id=p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
    values(auth.uid(),'RECORD_DELETED','daily_other_expense',p_entry);
end $$;
revoke all on function public.delete_other_expense_input(uuid,uuid,uuid,timestamptz) from public,anon;
grant execute on function public.delete_other_expense_input(uuid,uuid,uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
