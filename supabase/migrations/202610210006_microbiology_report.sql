begin;
-- Total Count remains the existing generated yellow + green column.
-- An unmeasured total plate count is absent, not zero or a copy of that sum.
alter table public.pond_vibrio_reports alter column total_bacteria_count drop not null;
notify pgrst,'reload schema';
commit;
