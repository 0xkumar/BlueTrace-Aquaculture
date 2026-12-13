-- Verify after applying 202610040003_treatment_optional_price.sql twice.
do $$
begin
  if (select attnotnull from pg_attribute
      where attrelid = 'public.pond_application_entries'::regclass
        and attname = 'amount') then
    raise exception 'Treatment price is still required';
  end if;
end $$;
insert into public.pond_application_entries(
  pond_id, application_date, treatment_date, display_name_snapshot,
  quantity, unit, amount, entered_by
) values (
  'b3000000-0000-0000-0000-000000000001', now(), current_date - 1,
  'Unpriced mineral', null, 'kg', null,
  'b1000000-0000-0000-0000-000000000001'
);
do $$
begin
  if not (select count(*) = 2 and sum(amount) = 1250.50
      from public.pond_application_entries
      where pond_id = 'b3000000-0000-0000-0000-000000000001') then
    raise exception 'Existing treatment price changed after migration';
  end if;
end $$;
select set_config('request.jwt.claim.sub',
  'b1000000-0000-0000-0000-000000000001', false);
do $$
begin
  if not (select application_cost = 1250.50 and total_expenditure = 1250.50
      from public.get_pond_financials('b3000000-0000-0000-0000-000000000001')) then
    raise exception 'Economics did not include the entered price';
  end if;
  begin
    insert into public.pond_application_entries(
      pond_id, application_date, treatment_date, display_name_snapshot,
      quantity, unit, amount, entered_by
    ) values (
      'b3000000-0000-0000-0000-000000000001', now(), current_date - 1,
      'Invalid price', 1, 'kg', -1,
      'b1000000-0000-0000-0000-000000000001'
    );
    raise exception 'Negative treatment price was accepted';
  exception when check_violation then
    null;
  end;
end $$;
select set_config('request.jwt.claim.sub', '', false);
delete from public.pond_application_entries
  where pond_id = 'b3000000-0000-0000-0000-000000000001';
delete from public.pond_seed_stockings
  where pond_id = 'b3000000-0000-0000-0000-000000000001';
delete from public.pond_crop_cycles
  where pond_id = 'b3000000-0000-0000-0000-000000000001';
delete from public.ponds
  where id = 'b3000000-0000-0000-0000-000000000001';
delete from public.farms
  where id = 'b2000000-0000-0000-0000-000000000001';
delete from public.audit_logs
  where actor_user_id = 'b1000000-0000-0000-0000-000000000001';
delete from auth.users
  where id = 'b1000000-0000-0000-0000-000000000001';
