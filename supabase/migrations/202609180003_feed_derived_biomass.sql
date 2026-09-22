-- Feed-derived biomass starts at DOC 15 and remains empty until both recent
-- feed and a shrimp size/count sample exist. Rules are versioned and editable
-- by platform admins; these rows are the initial field defaults.

alter table public.feed_rules alter column created_by drop not null;

insert into public.feed_rules(
  species,min_abw_g,max_abw_g,feed_percent,version,effective_from,active,created_by
) values
  ('VANNAMEI',5.000,10.000,5.000,1,'2026-09-18 00:00:00+00',true,null),
  ('VANNAMEI',10.000,15.000,4.250,1,'2026-09-18 00:00:00+00',true,null),
  ('VANNAMEI',15.000,20.000,3.750,1,'2026-09-18 00:00:00+00',true,null),
  ('VANNAMEI',20.000,25.000,2.750,1,'2026-09-18 00:00:00+00',true,null),
  ('VANNAMEI',25.000,30.000,2.250,1,'2026-09-18 00:00:00+00',true,null),
  ('VANNAMEI',30.000,999.999,2.000,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',0.600,5.000,12.500,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',5.000,10.000,8.000,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',10.000,15.000,5.000,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',15.000,18.000,3.800,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',18.000,22.000,3.200,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',22.000,27.000,3.000,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',27.000,33.000,2.800,1,'2026-09-18 00:00:00+00',true,null),
  ('TIGER',33.000,999.999,2.500,1,'2026-09-18 00:00:00+00',true,null)
on conflict(species,version,min_abw_g,max_abw_g) do nothing;

create or replace function public.refresh_feed_derived_biomass(p_pond uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_pond public.ponds;
  v_count public.count_samples;
  v_rule public.feed_rules;
  v_doc integer;
  v_count_age integer;
  v_max_count_age integer;
  v_feed_days integer;
  v_valid_days integer;
  v_average_feed numeric;
  v_biomass numeric;
  v_population bigint;
  v_survival numeric;
begin
  select * into v_pond from public.ponds where id=p_pond and status='ACTIVE';
  if not found or v_pond.stocking_date is null then return; end if;

  v_doc := current_date-v_pond.stocking_date+1;
  if v_doc < 15 then return; end if;

  select max_count_age_days,feed_average_days
  into v_max_count_age,v_feed_days
  from public.platform_settings where id=true;

  with daily as (
    select feed_date,sum(quantity_kg)::numeric total_kg
    from public.pond_feed_entries
    where pond_id=p_pond and feed_date<=current_date
    group by feed_date
    having sum(quantity_kg)>0
    order by feed_date desc
    limit coalesce(v_feed_days,3)
  )
  select count(*)::integer,avg(total_kg)::numeric
  into v_valid_days,v_average_feed
  from daily;
  if coalesce(v_valid_days,0)=0 or coalesce(v_average_feed,0)<=0 then return; end if;

  select * into v_count
  from public.count_samples
  where pond_id=p_pond
  order by sample_date desc,created_at desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,feed_window_days,average_daily_feed_kg,
      calculation_payload_json
    ) values (
      p_pond,now(),v_valid_days,v_average_feed,
      jsonb_build_object('method','WAITING_FOR_SIZE','doc',v_doc,'species',v_pond.species)
    );
    return;
  end if;

  v_count_age := current_date-v_count.sample_date;
  if v_doc >= 45 and v_count_age > coalesce(v_max_count_age,8) then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,now(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_CURRENT_SIZE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  select * into v_rule
  from public.feed_rules
  where species=v_pond.species
    and active=true
    and effective_from<=now()
    and (effective_to is null or effective_to>now())
    and v_count.average_body_weight_g>=min_abw_g
    and v_count.average_body_weight_g<max_abw_g
  order by version desc,effective_from desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,now(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_RULE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  v_biomass := v_average_feed/(v_rule.feed_percent/100.0);
  v_population := round(v_biomass*1000.0/v_count.average_body_weight_g);
  v_survival := case
    when v_pond.total_stocked_pl>0
      then least(100.0,v_population*100.0/v_pond.total_stocked_pl)
    else null
  end;

  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,
    average_daily_feed_kg,estimated_biomass_kg,estimated_population,
    estimated_survival_percent,rule_version,calculation_payload_json
  ) values (
    p_pond,now(),v_count.id,v_valid_days,v_average_feed,v_biomass,v_population,
    v_survival,v_rule.version,
    jsonb_build_object(
      'method','FEED_DERIVED',
      'doc',v_doc,
      'average_body_weight_g',v_count.average_body_weight_g,
      'count_value',v_count.count_value,
      'count_age_days',v_count_age,
      'feed_percent',v_rule.feed_percent,
      'species',v_pond.species,
      'rule_id',v_rule.id
    )
  );
end $$;

revoke all on function public.refresh_feed_derived_biomass(uuid)
from public,anon,authenticated;

create or replace function public.refresh_biomass_after_feed_change()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
begin
  perform public.refresh_feed_derived_biomass(coalesce(new.pond_id,old.pond_id));
  return coalesce(new,old);
end $$;

create or replace function public.refresh_biomass_after_count_change()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
begin
  perform public.refresh_feed_derived_biomass(coalesce(new.pond_id,old.pond_id));
  return coalesce(new,old);
end $$;

drop trigger if exists pond_feed_refresh_biomass on public.pond_feed_entries;
create trigger pond_feed_refresh_biomass
after insert or update on public.pond_feed_entries
for each row execute function public.refresh_biomass_after_feed_change();

drop trigger if exists pond_count_refresh_biomass on public.count_samples;
create trigger pond_count_refresh_biomass
after insert or update on public.count_samples
for each row execute function public.refresh_biomass_after_count_change();

-- Generate snapshots for eligible existing ponds without fabricating values
-- for new ponds or ponds that lack real feed/count data.
do $$
declare v_id uuid;
begin
  for v_id in select id from public.ponds loop
    perform public.refresh_feed_derived_biomass(v_id);
  end loop;
end $$;
