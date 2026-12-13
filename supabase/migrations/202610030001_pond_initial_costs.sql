-- Save optional pond setup costs in the existing financial ledger. Keep
-- expense rows available only to staff explicitly granted financial access.
drop policy expenses_member_select on public.manual_expenses;
create policy expenses_member_select on public.manual_expenses
  for select to authenticated
  using (public.can_view_pond_financials(pond_id) or public.is_platform_admin());

create function public.create_pond_with_initial_costs(
  p_pond jsonb,
  p_total_pl_price numeric,
  p_transportation_other_expenses numeric
) returns uuid
language plpgsql security invoker set search_path = ''
as $$
declare
  v_pond_id uuid;
  v_expense_date date;
begin
  if p_pond is null or jsonb_typeof(p_pond) <> 'object' then
    raise exception 'Complete the pond details' using errcode = '22023';
  end if;
  if (p_total_pl_price is not null and
      (p_total_pl_price < 0 or p_total_pl_price > 999999999999.99 or
       p_total_pl_price <> round(p_total_pl_price, 2) or
       p_total_pl_price in ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric)))
     or (p_transportation_other_expenses is not null and
      (p_transportation_other_expenses < 0 or
       p_transportation_other_expenses > 999999999999.99 or
       p_transportation_other_expenses <> round(p_transportation_other_expenses, 2) or
       p_transportation_other_expenses in ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric))) then
    raise exception 'Enter valid non-negative rupee amounts with at most two decimal places'
      using errcode = '22023';
  end if;

  v_pond_id := coalesce(nullif(p_pond->>'id', '')::uuid, gen_random_uuid());
  insert into public.ponds(
    id, farm_id, name, species, stocking_date, purchased_pl, bonus_pl,
    initial_survival_percent, boundary_geojson, created_by,
    check_tray_count, planned_total_seed, planned_stocking_date, hatchery_name
  ) values (
    v_pond_id,
    (p_pond->>'farm_id')::uuid,
    p_pond->>'name',
    (p_pond->>'species')::public.species,
    (p_pond->>'stocking_date')::date,
    coalesce((p_pond->>'purchased_pl')::bigint, 0),
    coalesce((p_pond->>'bonus_pl')::bigint, 0),
    coalesce((p_pond->>'initial_survival_percent')::numeric, 90),
    p_pond->'boundary_geojson',
    auth.uid(),
    coalesce((p_pond->>'check_tray_count')::integer, 0),
    (p_pond->>'planned_total_seed')::bigint,
    (p_pond->>'planned_stocking_date')::date,
    p_pond->>'hatchery_name'
  );

  select (now() at time zone f.timezone)::date into v_expense_date
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = v_pond_id;

  if p_total_pl_price is not null then
    insert into public.manual_expenses(
      pond_id, expense_date, category, description, amount, entered_by
    ) values (
      v_pond_id, v_expense_date, 'PL purchase',
      'Total PL price entered during pond creation', p_total_pl_price, auth.uid()
    );
  end if;
  if p_transportation_other_expenses is not null then
    insert into public.manual_expenses(
      pond_id, expense_date, category, description, amount, entered_by
    ) values (
      v_pond_id, v_expense_date, 'Transportation and other expenses',
      'Transportation and other expenses entered during pond creation',
      p_transportation_other_expenses, auth.uid()
    );
  end if;
  return v_pond_id;
end $$;

revoke all on function public.create_pond_with_initial_costs(jsonb,numeric,numeric)
  from public, anon;
grant execute on function public.create_pond_with_initial_costs(jsonb,numeric,numeric)
  to authenticated;
-- Older installed builds used p_feeding_date (one build sent an uppercase P).
-- Keep their named RPC calls working alongside the current p_feed_date function.
create function public.save_daily_feed_record(
  p_pond_id uuid,
  p_feed_product_id uuid,
  p_sessions numeric[],
  p_total numeric,
  p_feeding_time time,
  p_fasting boolean,
  p_notes text,
  p_feeding_date date default null,
  "P_feeding_date" date default null
) returns void
language plpgsql security invoker set search_path = ''
as $$
begin
  if (p_feeding_date is null and "P_feeding_date" is null)
     or (p_feeding_date is not null and "P_feeding_date" is not null) then
    raise exception 'Choose exactly one feeding date' using errcode = '22023';
  end if;
  perform public.save_daily_feed_record(
    p_pond_id, coalesce(p_feeding_date, "P_feeding_date"),
    p_feed_product_id, p_sessions, p_total, p_feeding_time, p_fasting, p_notes
  );
end $$;

revoke all on function public.save_daily_feed_record(
  uuid,uuid,numeric[],numeric,time,boolean,text,date,date
) from public, anon;
grant execute on function public.save_daily_feed_record(
  uuid,uuid,numeric[],numeric,time,boolean,text,date,date
) to authenticated;
notify pgrst, 'reload schema';
