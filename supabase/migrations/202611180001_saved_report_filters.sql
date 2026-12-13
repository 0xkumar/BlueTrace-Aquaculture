-- Add editor settings without changing fixed cycle selection or legacy clients.
begin;
alter table public.farmer_report_selections add column if not exists filters jsonb;
alter table public.farmer_report_selections drop constraint if exists farmer_report_filters_object;
alter table public.farmer_report_selections add constraint farmer_report_filters_object
  check (filters is null or (jsonb_typeof(filters) = 'object' and octet_length(filters::text) <= 131072));

create or replace function public.save_farmer_report_selection_with_filters(
  p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_saved jsonb;
  v_row public.farmer_report_selections;
  v_key text;
  v_date date;
begin
  if jsonb_typeof(p_filters) is distinct from 'object' or octet_length(p_filters::text) > 131072 then
    raise exception 'Invalid report filters.' using errcode = '22023';
  end if;
  foreach v_key in array array['blocks','ponds'] loop
    if jsonb_typeof(p_filters->v_key) is distinct from 'array' then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
    if exists(select 1 from jsonb_array_elements(p_filters->v_key) item where jsonb_typeof(item) <> 'string') then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
  end loop;
  foreach v_key in array array['from','to'] loop
    if coalesce(p_filters->v_key, 'null'::jsonb) <> 'null'::jsonb then
      if jsonb_typeof(p_filters->v_key) <> 'string' or (p_filters->>v_key) !~ '^\d{4}-\d{2}-\d{2}$' then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end if;
      begin v_date := (p_filters->>v_key)::date;
      exception when invalid_datetime_format or datetime_field_overflow then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end;
    end if;
  end loop;
  if (p_filters->>'from')::date > (p_filters->>'to')::date then
    raise exception 'The From date must be on or before the To date.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_filters->'search') is distinct from 'string' or char_length(p_filters->>'search') > 1000 then
    raise exception 'Invalid report search.' using errcode = '22023';
  end if;
  -- The existing function checks farm membership, ownership and cycle access.
  -- Its row lock remains held while the same transaction writes the filters.
  v_saved := public.save_farmer_report_selection(p_farm, p_name, p_cycle_ids, p_id);
  update public.farmer_report_selections set filters = p_filters
    where id = (v_saved->>'id')::uuid and farm_id = p_farm and owner_user_id = auth.uid()
    returning * into v_row;
  return to_jsonb(v_row);
end $$;
revoke all on function public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) from public,anon,authenticated;
grant execute on function public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
