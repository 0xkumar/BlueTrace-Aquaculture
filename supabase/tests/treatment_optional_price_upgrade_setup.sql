-- Recreate the original required-price column immediately before the repair.
alter table public.pond_application_entries alter column amount set not null;
do $$
begin
  if not (select attnotnull from pg_attribute
          where attrelid = 'public.pond_application_entries'::regclass
            and attname = 'amount') then
    raise exception 'Legacy application price is not required';
  end if;
end $$;

insert into auth.users(id, phone, raw_user_meta_data) values
  ('b1000000-0000-0000-0000-000000000001', '+919700000011',
   '{"full_name":"Treatment owner"}');
insert into public.farms(id, name, owner_user_id) values
  ('b2000000-0000-0000-0000-000000000001', 'Treatment Farm',
   'b1000000-0000-0000-0000-000000000001');
insert into public.ponds(
  id, farm_id, name, species, stocking_date, purchased_pl, created_by,
  boundary_geojson
) values (
  'b3000000-0000-0000-0000-000000000001',
  'b2000000-0000-0000-0000-000000000001',
  'Treatment Pond', 'VANNAMEI', current_date - 5, 10000,
  'b1000000-0000-0000-0000-000000000001',
  '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'
);
insert into public.pond_application_entries(
  pond_id, application_date, treatment_date, display_name_snapshot,
  quantity, unit, amount, entered_by
) values (
  'b3000000-0000-0000-0000-000000000001', now(), current_date - 1,
  'Priced mineral', 1, 'kg', 1250.50,
  'b1000000-0000-0000-0000-000000000001'
);
