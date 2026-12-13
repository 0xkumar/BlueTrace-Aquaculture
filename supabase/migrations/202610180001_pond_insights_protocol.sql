-- Owner-confirmed DOC 0 and Pond insights rules, 18 October 2026.
-- Local migration only; applying it to a live project is a separate action.
begin;

alter table public.platform_settings add column if not exists pond_insights_protocol_version integer not null default 0;
alter table public.pond_crop_cycles
  add column if not exists registered_on date,
  add column if not exists registration_kind text check(registration_kind in ('SAME_DAY','EXISTING_CROP')),
  add column if not exists previous_feed_kg numeric(15,3) check(previous_feed_kg>=0 and previous_feed_kg<'Infinity'::numeric),
  add column if not exists previous_feed_through date;

create or replace function public.set_cycle_registration() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_timezone text;
begin
  select f.timezone into v_timezone from public.ponds p join public.farms f on f.id=p.farm_id where p.id=new.pond_id;
  new.registered_on := (new.created_at at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  new.registration_kind := case when new.stocking_date=new.registered_on then 'SAME_DAY' else 'EXISTING_CROP' end;
  new.previous_feed_through := case when new.previous_feed_kg is not null then new.registered_on-1 else null end;
  return new;
end $$;
drop trigger if exists set_cycle_registration on public.pond_crop_cycles;
create trigger set_cycle_registration before insert on public.pond_crop_cycles for each row execute function public.set_cycle_registration();
update public.pond_crop_cycles c set registered_on=(c.created_at at time zone f.timezone)::date,
  registration_kind=case when c.stocking_date=(c.created_at at time zone f.timezone)::date then 'SAME_DAY' else 'EXISTING_CROP' end
from public.ponds p join public.farms f on f.id=p.farm_id
where c.pond_id=p.id and c.registered_on is null;

-- Current-cycle feed total. Historical feed covers its cutoff; daily records
-- inside that period are already included and must not be counted a second time.
create or replace function public.pond_insights_total_feed(p_pond uuid, p_through date)
returns table(total_kg numeric, complete boolean)
language plpgsql stable security definer set search_path='' as $$
declare v_crop public.pond_crop_cycles; v_start date;
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then raise exception 'Pond access not granted' using errcode='42501'; end if;
  select * into v_crop from public.pond_crop_cycles where pond_id=p_pond order by stocking_date desc limit 1;
  select stocking_date into v_start from public.ponds where id=p_pond;
  if v_start is null then return query select null::numeric,false; return; end if;
  return query select
    coalesce(v_crop.previous_feed_kg,0) + coalesce(sum(e.quantity_kg),0),
    (v_crop.previous_feed_kg is not null and (v_crop.previous_feed_through is null or p_through>=v_crop.previous_feed_through)) or coalesce(v_crop.registered_on-v_crop.stocking_date between 0 and 1,false)
  from public.pond_feed_entries e where e.pond_id=p_pond and e.feed_date>=v_start and e.feed_date<=p_through
    and (v_crop.previous_feed_kg is null or v_crop.previous_feed_through is null or e.feed_date>v_crop.previous_feed_through);
end $$;
revoke all on function public.pond_insights_total_feed(uuid,date) from public,anon;
grant execute on function public.pond_insights_total_feed(uuid,date) to authenticated;

create or replace function public.pond_insights_weight(p_density numeric,p_doc integer) returns numeric
language plpgsql immutable set search_path='' as $$
declare
  xs numeric[]:=array[1,10,25,40,125]; ds numeric[]:=array[45,52,58,65,75];
  weights numeric[]:=array[0.01,0.06,0.12,0.18,0.24,0.31,0.38,0.45,0.52,0.6,0.68,0.76,0.84,0.93,1.02,1.11,1.2,1.3,1.4,1.5,1.6,1.71,1.82,1.93,2.04,2.16,2.28,2.4,2.53,2.65,2.78,2.92,3.05,3.19,3.33,3.47,3.62,3.76,3.91,4.06,4.22,4.38,4.54,4.7,4.87,5.03,5.2,5.38,5.55,5.73,5.91,6.09,6.28,6.47,6.66,6.85,7.05,7.24,7.45,7.65,7.85,8.056,8.264,8.474,8.685,8.898,9.112,9.327,9.544,9.763,9.983,10.204,10.427,10.652,10.878,11.105,11.334,11.565,11.797,12.03,12.265,12.502,12.739,12.979,13.22,13.462,13.706,13.952,14.199,14.447,14.697,14.949,15.202,15.456,15.712,15.97,16.229,16.489,16.752,17.015,17.28];
  d numeric:=75; tau numeric; lo integer; hi integer; i integer;
begin
  if p_density is null or p_density<1 or p_density>300 or p_doc is null or p_doc<0 then return null; end if;
  if p_density>125 then
    d:=75+20*(p_density-125)/175;
  else
    for i in 2..5 loop
      if p_density<=xs[i] then d:=round(ds[i-1]+(ds[i]-ds[i-1])*(p_density-xs[i-1])/(xs[i]-xs[i-1])); exit; end if;
    end loop;
  end if;
  tau:=70.0790*power(p_doc::numeric/d,1-0.15*(least(p_density,125)-1)/124);
  if tau>100 then return null; end if;
  lo:=floor(tau); hi:=ceil(tau);
  return weights[lo+1]+(weights[hi+1]-weights[lo+1])*(tau-lo);
end $$;

create or replace function public.pond_insights_feed_percent(p_weight numeric) returns numeric
language plpgsql immutable set search_path='' as $$
declare rates numeric[]:=array[184.95,168.24,151.52,138.81,118.09,101.38,84.66,67.94,51.23,34.51,32.31,30.11,27.91,25.71,23.5,21.3,19.1,16.9,14.7,14.48,14.27,14.06,13.84,13.63,13.41,13.2,12.98,12.77,12.55,12.42,12.29,12.16,12.03,11.89,11.76,11.63,11.5,11.37,11.21,11.04,10.88,10.71,10.55,10.39,10.22,10.06,9.89,9.73,9.64,9.54,9.45,9.35,9.26,9.16,9.07,8.97,8.88,8.78,8.72,8.65,8.59,8.52,8.46,8.4,8.33,8.27,8.2,8.14,8.09,8.03,7.98,7.93,7.88,7.82,7.77,7.72,7.66,7.61,7.61,7.61,7.61,7.61,7.6,7.6,7.6,7.6,7.6,7.55,7.5,7.44,7.39,7.34,7.29,7.24,7.18,7.13,7.08,7.06,7.04,7.02,7.0,6.97,6.95,6.93,6.91,6.89,6.87,6.83,6.79,6.75,6.75,6.68,6.64,6.6,6.56,6.52,6.49,6.45,6.42,6.38,6.35,6.32,6.28,6.25,6.21,6.18,6.2,6.22,6.24,6.26,6.28,6.29,6.31,6.33,6.35,6.37,6.36,6.34,6.33,6.31,6.3,6.28,6.27,6.25,6.24,6.23,6.22,6.21,6.2,6.19,6.18,6.17,6.16,6.15,6.14,6.13,6.11,6.1,6.09,6.07,6.06,6.05,6.04,6.02,6.01,6.0,5.99,5.98,5.97,5.95,5.94,5.93,5.92,5.91,5.9,5.89,5.88,5.87,5.86,5.86,5.85,5.84,5.83,5.82,5.81,5.81,5.8,5.8,5.79,5.78,5.78,5.77,5.76,5.76,5.75,5.74,5.74,5.73,5.72,5.72,5.71,5.7,5.7,5.69,5.69,5.68,5.67,5.67,5.66,5.66,5.65,5.64,5.64,5.63,5.62,5.62,5.61,5.6,5.6,5.59,5.59,5.58,5.57,5.57,5.56,5.56,5.55,5.55,5.54,5.53,5.53,5.52,5.52,5.51,5.51,5.5,5.5,5.49,5.49,5.49,5.48,5.48,5.48,5.47,5.47,5.47,5.46,5.46,5.45,5.45,5.45,5.44,5.44,5.43,5.43,5.42,5.42,5.42,5.41,5.41,5.41,5.4,5.4,5.39,5.39,5.38,5.38,5.38,5.37,5.37,5.37,5.36,5.36,5.35,5.35,5.35,5.34,5.34,5.34,5.33,5.33,5.33,5.32,5.32,5.32,5.31,5.31,5.3,5.3,5.3,5.29,5.29,5.29,5.29,5.29,5.28,5.27,5.27,5.26,5.26,5.26,5.25,5.25,5.24,5.24,5.23,5.23,5.22,5.22,5.21,5.21,5.2,5.2,5.19,5.19,5.18,5.18,5.17,5.17,5.17,5.16,5.15,5.15,5.15,5.14,5.14,5.13,5.13,5.12,5.12,5.11,5.1,5.1,5.09,5.09,5.08,5.08,5.07,5.07,5.06,5.05,5.05,5.04,5.04,5.03,5.02,5.02,5.01,5.01,5.0,5.89,5.89,5.88,5.88,5.87,5.87,5.86,5.86,5.85,5.84,5.84,5.83,5.83,5.82,5.82,5.81,5.81,5.8,5.79,5.79,5.78,5.78,5.77,5.77,5.76,5.76,5.75,5.74,5.74,5.73,5.73,5.72,5.72,5.71,5.71,5.7,5.69,5.69,5.68,5.68,5.67,5.67,5.66,5.66,5.65,5.64,5.64,5.63,5.63,5.62,5.62,5.61,5.61,5.6,5.59,5.59,5.58,5.58,5.57,5.57,5.56,5.56,5.55,5.54,5.54,5.53,5.53,5.52,5.52,5.51,5.51,5.5,5.49,5.49,5.48,5.48,5.47,5.47,5.46,5.46,5.45,5.44,5.44,5.43,5.43,5.42,5.42,5.41,5.41,5.4,5.39,5.39,5.38,5.38,5.37,5.37,5.36,5.36,5.35,5.34,5.34,5.33,5.33,5.32,5.32,5.31,5.31,5.3,5.29,5.29,5.28,5.28,5.27,5.27,5.26,5.26,5.25,5.24,5.24,5.23,5.23,5.22,5.22,5.21,5.21,5.2,5.19,5.19,5.18,5.18,5.17,5.17,5.16,5.16,5.15,5.14,5.14,5.13,5.13,5.12,5.12,5.11,5.11,5.1,5.09,5.09,5.08,5.08,5.07,5.07,5.06,5.06,5.05,5.04,5.04,5.03,5.03,5.02,5.02,5.01,5.01,5.0,4.99,4.99,4.98,4.98,4.97,4.97,4.96,4.96,4.95,4.94,4.94,4.93,4.93,4.92,4.92,4.91,4.91,4.9,4.9,4.89,4.89,4.89,4.88,4.88,4.88,4.87,4.87,4.86,4.86,4.86,4.85,4.85,4.84,4.84,4.84,4.83,4.83,4.83,4.82,4.82,4.82,4.81,4.81,4.81,4.8,4.8,4.8,4.79,4.79,4.78,4.78,4.78,4.77,4.77,4.77,4.76,4.76,4.76,4.75,4.75,4.74,4.74,4.74,4.73,4.73,4.73,4.73,4.72,4.72,4.72,4.71,4.71,4.71,4.71,4.7,4.7,4.7,4.7,4.69,4.69,4.69,4.69,4.68,4.68,4.68,4.67,4.67,4.66,4.66,4.65,4.65,4.64,4.64,4.64,4.63,4.63,4.62,4.62,4.61,4.61,4.6,4.6,4.59,4.59,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.58,4.57,4.57,4.57,4.56,4.56,4.56,4.56,4.55,4.55,4.55,4.54,4.54,4.54,4.53,4.53,4.53,4.52,4.52,4.52,4.51,4.51,4.5,4.49,4.48,4.47,4.45,4.44,4.43,4.42,4.41,4.4,4.39,4.37,4.36,4.35,4.34,4.33,4.32,4.3,4.29,4.28,4.27,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.26,4.25,4.25,4.24,4.24,4.24,4.23,4.23,4.23,4.22,4.22,4.22,4.21,4.21,4.2,4.2,4.2,4.2,4.19,4.19,4.18,4.18,4.18,4.18,4.17,4.17,4.17,4.17,4.17,4.17,4.16,4.16,4.16,4.16,4.16,4.15,4.15,4.15,4.15,4.15,4.14,4.14,4.14,4.14,4.13,4.13,4.12,4.12,4.11,4.11,4.1,4.1,4.09,4.08,4.08,4.07,4.07,4.06,4.06,4.05,4.04,4.04,4.03,4.03,4.02,4.02,4.01,4.01,4.0,3.99,3.99,3.98,3.98,3.97,3.97,3.96,3.95,3.95,3.95,3.94,3.93,3.93,3.92,3.92,3.91,3.91,3.9,3.89,3.89,3.88,3.88,3.87,3.87,3.86,3.86,3.85,3.85,3.85,3.84,3.84,3.84,3.83,3.83,3.83,3.83,3.82,3.82,3.82,3.81,3.81,3.81,3.81,3.8,3.8,3.8,3.79,3.79,3.79,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.78,3.77,3.77,3.76,3.75,3.75,3.74,3.73,3.73,3.72,3.72,3.71,3.7,3.7,3.69,3.68,3.68,3.67,3.67,3.66,3.65,3.65,3.64,3.63,3.63,3.62,3.62,3.61,3.61,3.61,3.6,3.6,3.6,3.59,3.59,3.59,3.58,3.58,3.58,3.57,3.57,3.57,3.57,3.56,3.56,3.56,3.55,3.55,3.55,3.54,3.54,3.54,3.54,3.53,3.53,3.53,3.53,3.52,3.52,3.52,3.52,3.51,3.51,3.51,3.51,3.5,3.5,3.5,3.5,3.49,3.49,3.49,3.49,3.48,3.48,3.48,3.48,3.47,3.47,3.47,3.47,3.47,3.46,3.46,3.46,3.46,3.45,3.45,3.45,3.45,3.44,3.44,3.44,3.44,3.43,3.43,3.43,3.43,3.42,3.42,3.42,3.42,3.42,3.42,3.41,3.41,3.41,3.41,3.41,3.41,3.41,3.41,3.41,3.4,3.4,3.4,3.4,3.4,3.4,3.4,3.4,3.4,3.39,3.39,3.39,3.39,3.39,3.39,3.38,3.38,3.38,3.38,3.37,3.37,3.37,3.37,3.36,3.36,3.36,3.36,3.35,3.35,3.35,3.35,3.34,3.34,3.34,3.34,3.34,3.33,3.33,3.33,3.33,3.32,3.32,3.32,3.32,3.31,3.31,3.31,3.31,3.3,3.3,3.3,3.3,3.29,3.29,3.29,3.29,3.28,3.28,3.28,3.28,3.28,3.27,3.27,3.27,3.27,3.26,3.26,3.26,3.26,3.25,3.25,3.25,3.25,3.24,3.24,3.24,3.24,3.23,3.23,3.23,3.23,3.22,3.22,3.22,3.22,3.21,3.21,3.21,3.21,3.21,3.21,3.2,3.2,3.2,3.2,3.2,3.2,3.2,3.2,3.2,3.19,3.19,3.19,3.19,3.19,3.19,3.19,3.19,3.18,3.18,3.18,3.18,3.18,3.18,3.18,3.18,3.17,3.17,3.17,3.17,3.17,3.17,3.17,3.17,3.17,3.16,3.16,3.16,3.16,3.16,3.16,3.16,3.16,3.15,3.15,3.15,3.15,3.15,3.15,3.15,3.15,3.14,3.14,3.14,3.14,3.14,3.14,3.14,3.14,3.14,3.13,3.13,3.13,3.13,3.13,3.13,3.13,3.13,3.13,3.12,3.12,3.12,3.12,3.12,3.12,3.12,3.12,3.11,3.11,3.11,3.11,3.11,3.11,3.11,3.11,3.1,3.1,3.1,3.1,3.1,3.1,3.1,3.1,3.1,3.09,3.09,3.09,3.09,3.09,3.09,3.09,3.09,3.08,3.08,3.08,3.08,3.08,3.08,3.08,3.08,3.07,3.07,3.07,3.07,3.07,3.07,3.07,3.07,3.07,3.06,3.06,3.06,3.06,3.06,3.06,3.06,3.06,3.05,3.05,3.05,3.05,3.05,3.05,3.05,3.05,3.04,3.04,3.04,3.04,3.04,3.04,3.04,3.04,3.04,3.03,3.03,3.03,3.03,3.03,3.03,3.03,3.03,3.02,3.02,3.02,3.02,3.02,3.02,3.02,3.02,3.01,3.01,3.01,3.01,3.01,3.01,3.01,3.01,3.01,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,3.0,2.99,2.99,2.99,2.99,2.99,2.99,2.99,2.99,2.99,2.99,2.98,2.98,2.98,2.98,2.98,2.98,2.98,2.98,2.98,2.98,2.97,2.97,2.97,2.97,2.97,2.97,2.97,2.97,2.97,2.97,2.96,2.96,2.96,2.96,2.96,2.96,2.96,2.96,2.96,2.96,2.95,2.95,2.95,2.95,2.95,2.95,2.95,2.95,2.95,2.94,2.94,2.94,2.94,2.94,2.94,2.94,2.94,2.94,2.94,2.93,2.93,2.93,2.93,2.93,2.93,2.93,2.92,2.92,2.92,2.92,2.92,2.92,2.92,2.91,2.91,2.91,2.91,2.91,2.91,2.91,2.91,2.91,2.91,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.9,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.89,2.88,2.88,2.88,2.88,2.88,2.88,2.88,2.88,2.88,2.88,2.88,2.87,2.87,2.87,2.87,2.87,2.87,2.87,2.87,2.87,2.86,2.86,2.86,2.86,2.86,2.86,2.86,2.86,2.86,2.86,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.85,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.84,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.83,2.82,2.82,2.82,2.82,2.82,2.82,2.82,2.82,2.82,2.82,2.81,2.81,2.81,2.81,2.81,2.81,2.81,2.81,2.81,2.81,2.81,2.8,2.8,2.8,2.8,2.8,2.79,2.78,2.78,2.77,2.76,2.75,2.74,2.74,2.73,2.72,2.71,2.7,2.7,2.69,2.68,2.67,2.66,2.66,2.65,2.64,2.63,2.62,2.62,2.61,2.6,2.59,2.58,2.58,2.57,2.56,2.57,2.57,2.58,2.58,2.59,2.59,2.6,2.6,2.61,2.62,2.62,2.63,2.64,2.64,2.65,2.65,2.66,2.66,2.67,2.67,2.68,2.69,2.69,2.7,2.7,2.71,2.71,2.72,2.72,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.73,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.72,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.71,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.7,2.69,2.69,2.69,2.69,2.69,2.69,2.69,2.69,2.68,2.68,2.67,2.67,2.67,2.66,2.66,2.65,2.65,2.65,2.65,2.65,2.64,2.65,2.64,2.64,2.64,2.64,2.64,2.63,2.63,2.63,2.63,2.63,2.63,2.63,2.62,2.62,2.62,2.62,2.62,2.62,2.61,2.61,2.61,2.61,2.61,2.61,2.61,2.6,2.6,2.6,2.6,2.6,2.6,2.6,2.6,2.59,2.59,2.59,2.59,2.59,2.59,2.59,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.58,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.57,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.56,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.55,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.54,2.53,2.53,2.53,2.53,2.53,2.53,2.53,2.53,2.53,2.53,2.52,2.52,2.52,2.52,2.52,2.52,2.52,2.52,2.52,2.52,2.51,2.51,2.51,2.51,2.51,2.51,2.51,2.51,2.51,2.51,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.5,2.49,2.49,2.49,2.49,2.49,2.49,2.49,2.48,2.48,2.48,2.48,2.48,2.48,2.48,2.47,2.47,2.47,2.47,2.47,2.47,2.47,2.46,2.46,2.46,2.46,2.46,2.46,2.46,2.45,2.45,2.45,2.45,2.45,2.45,2.45,2.44,2.44,2.44,2.44,2.44,2.44,2.44,2.43,2.43,2.43,2.43,2.43,2.43,2.43,2.42,2.42,2.42,2.42,2.42,2.42,2.42,2.41,2.41,2.41,2.41,2.41,2.41,2.41,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.4,2.39,2.39,2.39,2.38,2.38,2.38,2.37,2.37,2.37,2.36,2.36,2.36,2.35,2.35,2.35,2.34,2.34,2.34,2.33,2.33,2.33,2.32,2.32,2.32,2.31,2.31,2.31,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.3,2.29,2.29,2.29,2.29,2.28,2.28,2.28,2.28,2.28,2.27,2.27,2.27,2.27,2.26,2.26,2.26,2.26,2.25,2.25,2.25,2.24,2.24,2.24,2.24,2.23,2.23,2.23,2.23,2.23,2.22,2.22,2.22,2.21,2.21,2.21,2.21,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.2,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.1,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0,2.0]; pos numeric; lo integer; hi integer;
begin
  if p_weight is null or p_weight<0.01 or p_weight>30 then return null; end if;
  pos:=p_weight*100-1; lo:=floor(pos); hi:=ceil(pos);
  return rates[lo+1]+(rates[hi+1]-rates[lo+1])*(pos-lo);
end $$;


-- Same calculation stages for SAME_DAY and EXISTING_CROP registrations.
create or replace function public.refresh_feed_derived_biomass(p_pond uuid)
returns void language plpgsql security definer set search_path='' as $$
declare
  p public.ponds; c public.count_samples; previous public.count_samples;
  today date; asof_day date; doc integer; age integer;
  w numeric; rate numeric; feed numeric; biomass numeric; population bigint; survival numeric;
  daily_growth numeric; total_feed numeric; complete boolean; method text;
  latest public.pond_metric_snapshots;
begin
  select * into p from public.ponds where id=p_pond and status='ACTIVE';
  if not found or p.stocking_date is null or p.total_stocked_pl<=0 then return; end if;
  -- Serialize count/feed-triggered refreshes and page refreshes for this pond.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_pond::text,1831));
  select (now() at time zone timezone)::date into today from public.farms where id=p.farm_id;
  doc:=today-coalesce(p.culture_origin_date,p.stocking_date);
  if doc<0 then return; end if;
  select * into c from public.count_samples where pond_id=p_pond and sample_date>=p.stocking_date and sample_date<=today order by sample_date desc,created_at desc,id desc limit 1;
  select * into latest from public.pond_metric_snapshots where pond_id=p_pond and calculated_at >= (p.stocking_date::timestamp at time zone (select timezone from public.farms where id=p.farm_id)) order by calculated_at desc,id desc limit 1;
  if doc<=30 or (doc<=44 and c.id is null) then
    method:='DENSITY_DOC';
    if p.species='VANNAMEI' and p.area_square_meters>0 then w:=public.pond_insights_weight((p.total_stocked_pl*0.95/p.area_square_meters)::numeric,doc); end if;
    biomass:=p.total_stocked_pl*0.95*w/1000;
    population:=case when w is not null then round(p.total_stocked_pl*0.95) else null end;
    survival:=case when w is not null then 95 else null end;
    rate:=public.pond_insights_feed_percent(w);
    asof_day:=today;
  else
    method:='YESTERDAY_FEED';
    if c.id is not null then
      w:=1000.0/c.count_value;
      age:=today-c.sample_date;
      -- Age alone does not erase estimates. Keep the last calculated result
      -- for this count, with its original calculated_at and input dates.
      if age>5 and latest.estimated_biomass_kg is not null and latest.latest_count_sample_id=c.id and (latest.calculation_payload_json->>'count_value')::numeric=c.count_value and coalesce((latest.calculation_payload_json->>'count_sample_date')::date,(latest.calculated_at at time zone (select timezone from public.farms where id=p.farm_id))::date-(latest.calculation_payload_json->>'count_age_days')::integer)=c.sample_date then return; end if;
      asof_day:=case when age>5 then c.sample_date else today end;
      if p.species='VANNAMEI' then rate:=public.pond_insights_feed_percent(w);
      else
        select r.feed_percent into rate from public.feed_rules r where r.species=p.species and r.active and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now()) and w>=r.min_abw_g and w<r.max_abw_g order by r.version desc,r.effective_from desc limit 1;
      end if;
      select sum(e.quantity_kg) into feed from public.pond_feed_entries e where e.pond_id=p_pond and e.feed_date=asof_day-1 and e.feed_date>=p.stocking_date;
      if feed>0 and rate>0 then
        biomass:=feed/(rate/100);
        population:=round(biomass*1000/w);
        survival:=population*100.0/p.total_stocked_pl;
      elsif latest.estimated_biomass_kg is not null and latest.latest_count_sample_id=c.id and (latest.calculation_payload_json->>'count_value')::numeric=c.count_value and coalesce((latest.calculation_payload_json->>'count_sample_date')::date,(latest.calculated_at at time zone (select timezone from public.farms where id=p.farm_id))::date-(latest.calculation_payload_json->>'count_age_days')::integer)=c.sample_date then return;
      end if;
    end if;
  end if;
  if c.id is not null then
    select * into previous from public.count_samples where pond_id=p_pond and sample_date>=p.stocking_date and sample_date<c.sample_date order by sample_date desc,created_at desc,id desc limit 1;
    if previous.id is not null then daily_growth:=(1000.0/c.count_value-1000.0/previous.count_value)/(c.sample_date-previous.sample_date); end if;
  end if;
  select t.total_kg,t.complete into total_feed,complete from public.pond_insights_total_feed(p_pond,today) t;
  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,average_daily_feed_kg,estimated_biomass_kg,estimated_population,estimated_survival_percent,daily_growth_g,weekly_growth_g,fcr,rule_version,calculation_payload_json
  ) values (
    p_pond,clock_timestamp(),
    case when method='DENSITY_DOC' then null else c.id end,case when feed is not null then 1 else 0 end,feed,biomass,population,survival,daily_growth,daily_growth*7,
    case when complete and biomass>0 then total_feed/biomass else null end,20261018,
    jsonb_build_object('method',method,'doc',doc,'assumed_survival_percent',case when method='DENSITY_DOC' then 95 else null end,'average_body_weight_g',w,'feed_percent',rate,'count_value',case when method='DENSITY_DOC' then null else c.count_value end,'count_sample_date',case when method='DENSITY_DOC' then null else c.sample_date end,'count_age_days',age,'feed_date',asof_day-1,'basis_date',asof_day,'total_stocked_pl',p.total_stocked_pl,'total_feed_kg',total_feed,'total_feed_complete',complete,'species',p.species)
  );
end $$;
revoke all on function public.refresh_feed_derived_biomass(uuid) from public,anon,authenticated;

-- Reading insights refreshes the current crop, so date transitions and feed
-- entries are reflected even when no previous snapshot exists. Authorize first.
create or replace function public.get_pond_operational_metrics(p_pond uuid)
returns table(calculated_at timestamptz,latest_count_sample_id uuid,feed_window_days integer,average_daily_feed_kg numeric,estimated_biomass_kg numeric,estimated_population bigint,estimated_survival_percent numeric,daily_growth_g numeric,weekly_growth_g numeric,fcr numeric,rule_version integer,calculation_payload_json jsonb)
language plpgsql volatile security definer set search_path='' as $$
declare today date; total_feed numeric; complete boolean; stocked bigint;
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then raise exception 'Pond access not granted' using errcode='42501'; end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  select (now() at time zone f.timezone)::date,p.total_stocked_pl into today,stocked from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond;
  select t.total_kg,t.complete into total_feed,complete from public.pond_insights_total_feed(p_pond,today) t;
  return query select m.calculated_at,m.latest_count_sample_id,m.feed_window_days,m.average_daily_feed_kg,m.estimated_biomass_kg,m.estimated_population,m.estimated_survival_percent,m.daily_growth_g,m.weekly_growth_g,
    case when complete and m.estimated_biomass_kg>0 then total_feed/m.estimated_biomass_kg else null end,
    m.rule_version,m.calculation_payload_json||jsonb_build_object('total_feed_kg',total_feed,'total_feed_complete',complete,'total_stocked_pl',stocked)
  from public.pond_metric_snapshots m where m.pond_id=p_pond order by m.calculated_at desc,m.id desc limit 1;
end $$;
revoke all on function public.get_pond_operational_metrics(uuid) from public,anon;
grant execute on function public.get_pond_operational_metrics(uuid) to authenticated;

-- Replace the old eight-argument entry point to avoid ambiguous RPC overloads.
drop function if exists public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species);
create or replace function public.create_pond_cycle(
  p_pond_id uuid, p_request_id uuid, p_total_seed bigint,
  p_stocking_date date, p_batch_month date, p_check_trays integer,
  p_hatchery text, p_species public.species, p_previous_feed_kg numeric default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_stock public.pond_seed_stockings;
  v_today date;
  v_last_closed date;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_pond from public.ponds where id = p_pond_id for update;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_pond.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can start this cycle' using errcode = '42501';
  end if;
  select (now() at time zone f.timezone)::date into v_today
    from public.farms f where f.id = v_pond.farm_id;
  if p_request_id is null or p_total_seed is null or p_total_seed < 1 or
     p_total_seed > 1000000000 or p_stocking_date is null or
     p_stocking_date < '2015-01-01' or p_stocking_date > v_today or
     p_batch_month is null or extract(day from p_batch_month) <> 1 or
     p_batch_month < '2015-01-01' or
     extract(year from p_batch_month) > extract(year from v_today) + 1 or
     p_check_trays is null or p_check_trays not between 1 and 5 or
     nullif(btrim(p_hatchery), '') is null or length(btrim(p_hatchery)) > 120 or
     p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode = '22023';
  end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999 or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023';
  end if;
  -- Retry identity belongs to the crop, allowing later crops in the same pond.
  select * into v_crop from public.pond_crop_cycles where id = p_request_id;
  if found then
    select * into v_stock from public.pond_seed_stockings
      where crop_id = v_crop.id and request_key = p_request_id;
    if v_crop.pond_id <> p_pond_id or v_crop.species <> p_species or
       v_crop.stocking_date <> p_stocking_date or
       v_crop.previous_feed_kg is distinct from p_previous_feed_kg or
       v_crop.batch_month is distinct from p_batch_month or
       v_crop.check_tray_count is distinct from p_check_trays or
       v_crop.hatchery_name is distinct from btrim(p_hatchery) or
       v_stock.id is null or v_stock.purchased_pl <> p_total_seed or
       v_stock.entered_by <> auth.uid() then
      raise exception 'Request already used with different details' using errcode = '22023';
    end if;
    return v_crop.id;
  end if;
  if v_today-p_stocking_date>=2 and p_previous_feed_kg is null then
    raise exception 'Enter previous total feed for the running crop (zero if none)' using errcode='22023';
  end if;
  if exists (select 1 from public.pond_crop_cycles
      where pond_id = p_pond_id and closed_at is null) or
     (v_pond.status = 'ACTIVE' and v_pond.stocking_date is not null
       and v_pond.total_stocked_pl > 0) then
    raise exception 'This pond already has a running cycle' using errcode = '22023';
  end if;
  select max((c.closed_at at time zone f.timezone)::date) into v_last_closed
    from public.pond_crop_cycles c join public.farms f on f.id = v_pond.farm_id
    where c.pond_id = p_pond_id;
  if v_last_closed is not null and p_stocking_date <= v_last_closed then
    raise exception 'Stocking date must be after the previous cycle closed' using errcode = '22023';
  end if;
  -- Old records stay intact. Only the pond's current-cycle summary changes.
  update public.ponds set status = 'ACTIVE', closed_at = null,
    stocking_date = null, purchased_pl = 0, bonus_pl = 0,
    culture_origin_date = null, nursery_effective_date = null,
    species = p_species, planned_total_seed = p_total_seed,
    planned_stocking_date = p_stocking_date, check_tray_count = p_check_trays,
    hatchery_name = btrim(p_hatchery), batch_month = p_batch_month
    where id = p_pond_id;
  insert into public.pond_crop_cycles(
    id, pond_id, species, stocking_date, batch_month, check_tray_count, hatchery_name, previous_feed_kg
  ) values (
    p_request_id, p_pond_id, p_species, p_stocking_date,
    p_batch_month, p_check_trays, btrim(p_hatchery), p_previous_feed_kg
  );
  perform public.record_pond_stocking(p_pond_id, null, btrim(p_hatchery),
    p_species, p_total_seed, 0, p_stocking_date, p_request_id);
  -- Hide stale metrics from the previous crop until fresh measurements exist.
  insert into public.pond_metric_snapshots(pond_id, calculated_at, calculation_payload_json)
    values(p_pond_id, clock_timestamp(), jsonb_build_object(
      'method', 'NEW_CYCLE', 'crop_id', p_request_id));
  perform public.refresh_feed_derived_biomass(p_pond_id);
  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, after_json)
    values(auth.uid(), 'CYCLE_STARTED', 'pond_crop_cycle', p_request_id,
      jsonb_build_object('pond_id', p_pond_id, 'batch_month', p_batch_month));
  return p_request_id;
end $$;
revoke all on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric) from public,anon;
grant execute on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric) to authenticated;
create or replace function public.capture_pond_growth_observation()
returns trigger language plpgsql security definer set search_path=public as $$
declare
  v_pond public.ponds;
  v_doc integer;
  v_benchmark public.growth_benchmarks;
  v_expected numeric;
  v_abw numeric;
  v_performance numeric;
  v_status text;
begin
  select * into v_pond from public.ponds where id = new.pond_id;
  if not found or v_pond.stocking_date is null then return new; end if;

  v_doc := new.sample_date - coalesce(v_pond.culture_origin_date, v_pond.stocking_date);
  if v_doc < 0 then return new; end if;

  select b.* into v_benchmark
  from public.growth_benchmarks b
  where b.species = v_pond.species and b.region_code = 'AP' and b.active
  order by b.created_at desc
  limit 1;
  if not found then return new; end if;

  select expected_abw_g into v_expected
  from public.growth_benchmark_days
  where benchmark_id = v_benchmark.id and doc = v_doc;
  if not found then return new; end if;

  v_abw := 1000.0 / new.count_value;
  v_performance := v_abw / v_expected * 100.0;
  v_status := case
    when v_performance < 80 then 'POOR'
    when v_performance < 95 then 'AVERAGE'
    when v_performance <= 115 then 'GOOD'
    else 'EXCELLENT'
  end;

  insert into public.pond_growth_observations(
    pond_id, observation_date, doc, count_per_kg, abw_g, benchmark_id,
    benchmark_version, expected_abw_g, performance_percentage, growth_status,
    created_by
  ) values (
    new.pond_id, new.sample_date, v_doc, new.count_value, v_abw,
    v_benchmark.id, v_benchmark.version, v_expected, v_performance, v_status,
    new.entered_by
  ) on conflict(pond_id, observation_date) do update set
    doc = excluded.doc,
    count_per_kg = excluded.count_per_kg,
    abw_g = excluded.abw_g,
    benchmark_id = excluded.benchmark_id,
    benchmark_version = excluded.benchmark_version,
    expected_abw_g = excluded.expected_abw_g,
    performance_percentage = excluded.performance_percentage,
    growth_status = excluded.growth_status,
    created_by = excluded.created_by,
    updated_at = now();
  return new;
end $$;
create or replace function public.validate_water_report_parameters()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_pond public.ponds;
begin
  select * into v_pond from public.ponds where id=new.pond_id;
  if not found or not public.can_write_pond(new.pond_id) then
    raise exception 'Not authorized for this pond' using errcode='42501';
  end if;
  -- These contextual values cannot be spoofed by a caller. A legacy pond
  -- without a mapped boundary can supply an area for this report only.
  new.days_of_culture := new.report_date-coalesce(v_pond.culture_origin_date,v_pond.stocking_date);
  if v_pond.area_square_meters is not null then
    new.pond_area_acres := round((v_pond.area_square_meters / 4046.8564224)::numeric,4);
  end if;
  if new.days_of_culture < 0 or new.pond_area_acres is null or
      new.pond_area_acres not between 0.0001 and 25000 then
    raise exception 'Report date and pond area must match the active pond'
      using errcode='22023';
  end if;
  return new;
end $$;
create or replace function public.preview_nursery_shift(
  p_source_pond_id uuid,
  p_destination_pond_id uuid,
  p_shifted_pl bigint,
  p_shift_date date
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_source public.ponds;
  v_target public.ponds;
  v_crop public.pond_crop_cycles;
  v_original bigint;
  v_remaining bigint;
  v_today date;
  v_timezone text;
  v_origin date;
  v_ratio numeric;
  v_feed_kg numeric := 0;
  v_feed_cost numeric := 0;
  v_pl_cost numeric := 0;
  v_transport_cost numeric := 0;
  v_application_cost numeric := 0;
  v_other_cost numeric := 0;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_source from public.ponds where id = p_source_pond_id;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_source.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can shift this crop'
      using errcode = '42501';
  end if;
  if v_source.status <> 'ACTIVE' or v_source.stocking_date is null then
    raise exception 'Choose a stocked, active source pond'
      using errcode = '22023';
  end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id = v_source.id and closed_at is null;
  if not found then
    raise exception 'Source pond has no active crop' using errcode = '22023';
  end if;
  select f.timezone, (now() at time zone f.timezone)::date
    into v_timezone, v_today from public.farms f where f.id = v_source.farm_id;
  if p_shift_date is null or p_shift_date < coalesce(
      v_source.nursery_effective_date, v_source.stocking_date
    ) or p_shift_date > v_today then
    raise exception 'Choose a shifting date during the active source crop'
      using errcode = '22023';
  end if;
  if p_destination_pond_id is not null then
    select * into v_target from public.ponds where id = p_destination_pond_id;
    if not found or v_target.id = v_source.id or
       v_target.farm_id <> v_source.farm_id then
      raise exception 'Choose another pond in the same farm'
        using errcode = '22023';
    end if;
    if v_target.status = 'CLOSED' and v_target.closed_at is not null and
       p_shift_date < (v_target.closed_at at time zone v_timezone)::date then
      raise exception 'Shifting date must be on or after the destination was closed'
        using errcode = '22023';
    end if;
  end if;

  select source_original_stocked_pl into v_original
    from public.pond_nursery_transfers
    where source_crop_id = v_crop.id
    order by created_at, id limit 1;
  v_original := coalesce(v_original, v_source.total_stocked_pl);
  select v_original - coalesce(sum(pl_shifted), 0) into v_remaining
    from public.pond_nursery_transfers where source_crop_id = v_crop.id;
  if p_shifted_pl is null or p_shifted_pl < 1 or
     p_shifted_pl >= v_remaining then
    raise exception 'Shift fewer than the % shrimp remaining in the source pond',
      greatest(v_remaining, 0) using errcode = '22023';
  end if;
  v_ratio := p_shifted_pl::numeric / v_original;
  v_origin := coalesce(v_source.culture_origin_date, v_source.stocking_date);

  -- These are actual source records through the end of the shifting day.
  select coalesce(sum(quantity_kg), 0), coalesce(sum(cost_snapshot), 0)
    into v_feed_kg, v_feed_cost
    from public.pond_feed_entries
    where pond_id = v_source.id and feed_date <= p_shift_date
      and feed_date >= coalesce(v_source.nursery_effective_date,
                               v_source.stocking_date);
  select v_feed_kg + coalesce(sum(t.inherited_feed_kg), 0)
    into v_feed_kg from public.pond_nursery_transfers t
    where t.destination_crop_id = v_crop.id;
  select v_feed_cost + coalesce(sum(a.feed_cost_rupees), 0),
         v_pl_cost + coalesce(sum(a.pl_cost_rupees), 0),
         v_transport_cost + coalesce(sum(a.transport_cost_rupees), 0),
         v_application_cost + coalesce(sum(a.application_cost_rupees), 0),
         v_other_cost + coalesce(sum(a.other_cost_rupees), 0)
    into v_feed_cost, v_pl_cost, v_transport_cost,
         v_application_cost, v_other_cost
    from public.pond_nursery_transfer_allocations a
    where a.destination_crop_id = v_crop.id;

  select v_pl_cost + coalesce(sum(amount) filter (
           where lower(category) like '%pl purchase%' or
                 lower(category) like '%seed%'), 0),
         v_transport_cost + coalesce(sum(amount) filter (
           where lower(category) like '%transport%'), 0),
         v_other_cost + coalesce(sum(amount) filter (
           where lower(category) not like '%pl purchase%' and
                 lower(category) not like '%seed%' and
                 lower(category) not like '%transport%'), 0)
    into v_pl_cost, v_transport_cost, v_other_cost
    from public.manual_expenses
    where pond_id = v_source.id and (
      expense_date >= v_source.stocking_date or not exists (
        select 1 from public.pond_crop_cycles old
          where old.pond_id = v_source.id and old.stocking_date < v_source.stocking_date
      )
    ) and (
      expense_date <= p_shift_date or description in (
        'Total PL price entered during pond creation',
        'Transportation and other expenses entered during pond creation',
        'Total PL price for pond setup',
        'Transportation and other expenses for pond setup'
      )
    );
  select v_application_cost + coalesce(sum(amount), 0)
    into v_application_cost
    from public.pond_application_entries
    where pond_id = v_source.id and
      coalesce(treatment_date, (application_date at time zone v_timezone)::date) >= v_source.stocking_date and
      coalesce(treatment_date,
        (application_date at time zone v_timezone)::date) <= p_shift_date;

  return jsonb_build_object(
    'share_percent', round(v_ratio * 100, 6),
    'source_original_stocked_pl', v_original,
    'source_remaining_pl_before', v_remaining,
    'source_remaining_pl_after', v_remaining - p_shifted_pl,
    'inherited_feed_kg', round(v_feed_kg * v_ratio, 3),
    'inherited_feed_cost_rupees', round(v_feed_cost * v_ratio, 2),
    'inherited_pl_cost_rupees', round(v_pl_cost * v_ratio, 2),
    'inherited_transport_cost_rupees', round(v_transport_cost * v_ratio, 2),
    'inherited_application_cost_rupees',
      round(v_application_cost * v_ratio, 2),
    'inherited_other_cost_rupees', round(v_other_cost * v_ratio, 2),
    'doc_on_shift_date', p_shift_date - v_origin,
    'doc_next_day', p_shift_date - v_origin + 2,
    'destination_needs_close',
      p_destination_pond_id is not null and
      not (v_target.status = 'CLOSED' or
        (v_target.status = 'ACTIVE' and
         v_target.total_stocked_pl = 0 and not exists (
           select 1 from public.pond_crop_cycles c
           where c.pond_id = v_target.id and c.closed_at is null
         )))
  );
end $$;
create or replace function public.get_live_pond_stock_value(p_pond uuid)
returns numeric language plpgsql stable security definer set search_path='' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_metric public.pond_metric_snapshots;
  v_count public.count_samples;
  v_timezone text;
  v_today date;
  v_price_day date;
  v_start date;
  v_species public.species;
  v_max_count_age integer;
  v_anchor numeric;
  v_price numeric;
  v_lower numeric;
  v_upper numeric;
  v_lower_price numeric;
  v_upper_price numeric;
  v_extra numeric;
  v_deduction numeric:=0;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_pond from public.ponds where id=p_pond;
  if not found then return null; end if;
  if v_pond.status<>'ACTIVE' then return 0; end if;
  if v_pond.stocking_date is null then return null; end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond order by stocking_date desc limit 1;
  if v_crop.closed_at is not null then return 0; end if;
  v_start:=coalesce(v_crop.stocking_date,v_pond.stocking_date);
  v_species:=coalesce(v_crop.species,v_pond.species);
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return null; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  -- Today Prices is published on the India date, independently of DB timezone.
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Inspect the latest snapshot, even when it is a waiting/unavailable state.
  -- Never fall back to an older valid estimate from a previous crop.
  select * into v_metric from public.pond_metric_snapshots
    where pond_id=p_pond order by calculated_at desc,id desc limit 1;
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return null;
  end if;
  select * into v_count from public.count_samples
    where id=v_metric.latest_count_sample_id and pond_id=p_pond
      and sample_date>=v_start and sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return null; end if;
  select max_count_age_days into v_max_count_age from public.platform_settings where id=true;

  -- Below 100: exact published rates; otherwise Rs 5 per extra count
  -- above the lower anchor for a maximum of three counts. Switch earlier
  -- when the reduced rate reaches the upper rate. At +4 use the upper rate.
  -- Above 100/below 160 still uses Rs 1/count; 160+ uses the 200-count rate.
  if v_count.count_value<=100 then
    select count_value into v_anchor from public.reference_shrimp_prices
      where species=v_species and price_date<=v_price_day
        and count_value=v_count.count_value
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      limit 1;
    if v_anchor is null then
      select max(count_value) into v_lower from public.reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>0 and count_value<v_count.count_value
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      select min(count_value) into v_upper from public.reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>v_count.count_value and count_value<=100
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      if v_lower is null or v_upper is null then return null; end if;
      select price_per_kg into v_lower_price from public.reference_shrimp_prices
        where species=v_species and count_value=v_lower and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      select price_per_kg into v_upper_price from public.reference_shrimp_prices
        where species=v_species and count_value=v_upper and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      v_extra:=v_count.count_value-v_lower;
      if v_extra<=3 and round(v_lower_price-5*v_extra,2)>v_upper_price then
        v_anchor:=v_lower;
        v_deduction:=5*v_extra;
      else v_anchor:=v_upper;
      end if;
    end if;
  elsif v_count.count_value<160 then
    v_anchor:=100;
    v_deduction:=v_count.count_value-100;
  else v_anchor:=200;
  end if;
  if v_anchor is null then return null; end if;
  select price_per_kg into v_price from public.reference_shrimp_prices
    where species=v_species and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return null; end if;
  return round(v_metric.estimated_biomass_kg*v_price,2);
end $$;

-- Shift existing DOC-bearing records exactly once. Amounts, measurement dates
-- and benchmark weights do not change. The temporary negative key space avoids
-- collisions while moving the benchmark's compound primary keys down by one.
alter table public.growth_benchmark_days drop constraint if exists growth_benchmark_days_doc_check;
alter table public.pond_growth_observations drop constraint if exists pond_growth_observations_doc_check;
alter table public.pond_water_reports drop constraint if exists pond_water_reports_days_of_culture_check;
alter table public.pond_water_reports disable trigger validate_water_report_parameters;
do $$ begin
  if (select pond_insights_protocol_version from public.platform_settings where id=true)<20261018 then
    update public.growth_benchmark_days set doc=-doc;
    update public.growth_benchmark_days set doc=-doc-1;
    update public.pond_growth_observations set doc=doc-1;
    update public.pond_water_reports set days_of_culture=days_of_culture-1 where days_of_culture is not null;
    update public.platform_settings set pond_insights_protocol_version=20261018,max_count_age_days=5 where id=true;
  end if;
end $$;
alter table public.growth_benchmark_days add constraint growth_benchmark_days_doc_check check(doc between 0 and 149);
alter table public.pond_growth_observations add constraint pond_growth_observations_doc_check check(doc>=0);
alter table public.pond_water_reports add constraint pond_water_reports_days_of_culture_check check(days_of_culture>=0);

alter table public.pond_water_reports enable trigger validate_water_report_parameters;
notify pgrst,'reload schema';
commit;
