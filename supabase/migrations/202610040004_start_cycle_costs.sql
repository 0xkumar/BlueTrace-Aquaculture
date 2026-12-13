-- Add or correct setup costs in the same transaction that starts a prepared
-- pond. A null parameter keeps the saved amount, including an absent one.
create or replace function public.start_quick_cycle_with_costs(
  p_pond_id uuid,
  p_total_pl_price numeric,
  p_transportation_other_expenses numeric
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_pond public.ponds;
  v_expense_date date;
  v_expense_id uuid;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_pond from public.ponds where id = p_pond_id for update;
  if not found or not exists (
    select 1 from public.farms f
    where f.id = v_pond.farm_id and f.owner_user_id = auth.uid()
      and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can start this cycle'
      using errcode = '42501';
  end if;
  if v_pond.status <> 'ACTIVE' then
    raise exception 'This pond is closed' using errcode = '22023';
  end if;
  -- A successful request may be retried after a lost network response.
  if exists (
    select 1 from public.pond_seed_stockings
    where pond_id = p_pond_id and request_key = p_pond_id
  ) then return; end if;
  if (p_total_pl_price is not null and
      (p_total_pl_price < 0 or p_total_pl_price > 999999999999.99 or
       p_total_pl_price <> round(p_total_pl_price, 2) or
       p_total_pl_price in ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric)))
     or (p_transportation_other_expenses is not null and
      (p_transportation_other_expenses < 0 or
       p_transportation_other_expenses > 999999999999.99 or
       p_transportation_other_expenses <>
         round(p_transportation_other_expenses, 2) or
       p_transportation_other_expenses in
         ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric))) then
    raise exception 'Enter valid non-negative rupee amounts with at most two decimal places'
      using errcode = '22023';
  end if;

  select (now() at time zone f.timezone)::date into v_expense_date
    from public.farms f where f.id = v_pond.farm_id;

  if p_total_pl_price is not null then
    select id into v_expense_id from public.manual_expenses
      where pond_id = p_pond_id and category = 'PL purchase'
        and description in (
          'Total PL price entered during pond creation',
          'Total PL price for pond setup'
        )
      order by created_at, id limit 1 for update;
    if found then
      update public.manual_expenses
        set amount = p_total_pl_price,
            description = 'Total PL price for pond setup'
        where id = v_expense_id;
    else
      insert into public.manual_expenses(
        pond_id, expense_date, category, description, amount, entered_by
      ) values (
        p_pond_id, v_expense_date, 'PL purchase',
        'Total PL price for pond setup',
        p_total_pl_price, auth.uid()
      );
    end if;
  end if;

  if p_transportation_other_expenses is not null then
    v_expense_id := null;
    select id into v_expense_id from public.manual_expenses
      where pond_id = p_pond_id
        and category = 'Transportation and other expenses'
        and description in (
          'Transportation and other expenses entered during pond creation',
          'Transportation and other expenses for pond setup'
        )
      order by created_at, id limit 1 for update;
    if found then
      update public.manual_expenses
        set amount = p_transportation_other_expenses,
            description = 'Transportation and other expenses for pond setup'
        where id = v_expense_id;
    else
      insert into public.manual_expenses(
        pond_id, expense_date, category, description, amount, entered_by
      ) values (
        p_pond_id, v_expense_date, 'Transportation and other expenses',
        'Transportation and other expenses for pond setup',
        p_transportation_other_expenses, auth.uid()
      );
    end if;
  end if;

  perform public.start_quick_cycle(p_pond_id);
end $$;

revoke all on function public.start_quick_cycle_with_costs(uuid,numeric,numeric)
  from public, anon, authenticated;
grant execute on function public.start_quick_cycle_with_costs(uuid,numeric,numeric)
  to authenticated;

notify pgrst, 'reload schema';
