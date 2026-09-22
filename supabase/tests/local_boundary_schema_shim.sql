-- Plain PostGIS images install the extension in public and cannot relocate it.
-- These columns let later, non-map migrations be exercised independently.
alter table public.ponds
  add column boundary_geojson jsonb,
  add column centroid_latitude double precision,
  add column centroid_longitude double precision,
  add column area_square_meters double precision,
  add column location_created_at timestamptz,
  add column location_updated_at timestamptz;
