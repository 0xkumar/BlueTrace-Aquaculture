-- A farmer can save a treatment before its product price is known.
-- Earlier quick-record migrations already made this nullable; repeat the
-- change so databases that missed that step can accept the current form.
alter table public.pond_application_entries
  alter column amount drop not null;

-- The original non-negative check remains in place for entered prices.
notify pgrst, 'reload schema';
