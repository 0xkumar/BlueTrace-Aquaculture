# Pond boundary mapping (historical)

BlueTrace 1.7.93 restores boundary drawing with a separate location outline and manually entered size. See [Current pond boundary location](POND_BOUNDARY_LOCATION.md). The remainder documents the earlier area-derived implementation.

BlueTrace 1.7.92 restores a separate **location pin**, described in
[Pond location pin](POND_LOCATION_PIN.md). It keeps manually entered size and
depth. The boundary-drawing workflow below remains historical.

Map selection has been removed from the current app. Create Pond now accepts a name, size in acres/hectares, and depth in feet/meters using the Start Cycle form design. Apply `supabase/migrations/202610280004_manual_pond_measurements.sql` for this flow. Existing geographic records remain readable. The details below describe the earlier mapping implementation.

Create pond → enter details → **Mark Pond on Map** → find the pond → **Draw boundary** → tap its corners → **Confirm Pond Boundary** → **Save Pond**.

The map opens in satellite view. Search by village/town or by `latitude, longitude`, use the current-location button, or pan and zoom. GPS moves the camera only. An existing location permission is used automatically; otherwise the user may choose to grant it through the current-location button. Denial, disabled location services, and GPS timeouts never prevent manual mapping.

Each tap in drawing mode adds a corner. Three valid corners form a closed polygon. The translucent fill and numbered corners show the saved footprint. Undo removes the latest corner; Clear asks before removing all corners. Drag a corner to refine it. Explore map mode prevents accidental new corners while navigating. Confirmation returns the boundary to the form; cancelling edits preserves the previously confirmed boundary. After saving, open the pond's **Pond boundary** item to view it again.

## Data and calculations

- The source geometry is a single-ring WGS84/EPSG:4326 GeoJSON Polygon. Coordinates are `[longitude, latitude]`; the first vertex is repeated at the end.
- The mobile preview uses a spherical geographic area formula with mean Earth radius 6,371,008.8 m. It is not a screen-pixel calculation.
- PostgreSQL/PostGIS validates the geometry and calculates `ST_Area(geometry::geography, true)` in square meters on the WGS84 spheroid. The final area can differ slightly from the preview.
- `area_square_meters` is authoritative. Generated `area_acres` and `area_hectares` use 4,046.8564224 m²/acre and 10,000 m²/hectare. The map unit selector changes the display only.
- The database also sets centroid latitude/longitude and location creation/update timestamps. Old `area` / `area_unit` fields are synchronized for existing reports.
- The trigger runs on every pond insert/update, so manually submitted area, centroid, or timestamp values cannot override calculated values. RLS still limits access through `farm_id`; farmer ownership remains on `farms.owner_user_id` rather than a duplicate pond owner field.
- Version 1 accepts 3–500 unique corners, one exterior ring, and 1–100,000,000 m². It rejects crossing edges, overlaps, collapsed rings, holes, extra coordinate dimensions, invalid coordinates, alternate CRS declarations, and boundaries spanning the antimeridian.
- A confirmed boundary is required for **new** ponds. Existing unmapped ponds remain readable/editable and retain their legacy area. The database can accept a valid boundary for an existing pond; the existing-pond UI is currently view-only.
- Boundary changes are written to the existing audit log.

Demo mode saves new ponds and their boundaries in local app preferences. Demo area values remain the preview calculation. Supabase mode saves the polygon to the database and reads back the server-calculated values in pond details.

## Backend rollout

Apply `supabase/migrations/202609170001_pond_boundaries.sql` before launching this client against a live project (for a linked Supabase project, use `supabase db push`). This migration installs PostGIS in the `extensions` schema. If an existing project already installed PostGIS in another schema, review that installation before applying the migration; do not drop an existing spatial extension or its data.

The current workspace has been tested against a temporary PostgreSQL 16 / PostGIS 3.5 instance. A minimal auth/storage test fixture was used to load the complete app migrations. This verifies database behavior and app RLS; it does not replace a deployed Supabase Auth/REST end-to-end test.

Run `supabase test db` in a local Supabase stack. `supabase/tests/pond_boundaries.sql` exercises numeric area accuracy, polygon validation, computed-field tampering, timestamp assignment, legacy compatibility, auditing, and cross-farmer access. `tests/database/bootstrap.sql` is only for standalone test databases, never for production.

## Map providers and configuration

The default imagery comes from Esri World Imagery, with attribution displayed below the map. Place search uses Esri's `findAddressCandidates` endpoint with `forStorage=false`; search results are used only to position the camera. The saved polygon is drawn by the farmer, not copied from the geocoder. No public Nominatim service is used.

The map needs an internet connection to load new imagery and place searches. Coordinate search, drawing, undo, and area calculations work without GPS. Tile errors offer retry and retain the in-progress boundary. Imagery resolution and age depend on the provider and location.

Optional build-time configuration:

```bash
flutter run \
  --dart-define=SATELLITE_TILE_URL='https://your-provider.example/tiles/{z}/{x}/{y}.jpg' \
  --dart-define=SATELLITE_ATTRIBUTION='Your imagery provider' \
  --dart-define=SATELLITE_ATTRIBUTION_URL='https://your-provider.example/attribution' \
  --dart-define=MAP_SEARCH_URL='https://your-geocoder.example/findAddressCandidates'
```

The search endpoint must implement the ArcGIS candidate response format. Configure the chosen provider's production license, request capacity, and any public client credentials before rollout. Never put a privileged server key in a Flutter build. For provider details, see [Esri geocoding](https://developers.arcgis.com/rest/geocode/find-address-candidates/), [imagery attribution](https://doc.arcgis.com/en/arcgis-online/reference/display-copyrights.htm), and [PostGIS area calculation](https://postgis.net/docs/ST_Area.html).

Android requests foreground coarse/fine location only. iOS has a When In Use purpose string and does not request background location. For web GPS, use HTTPS or localhost; see the [geolocator platform documentation](https://pub.dev/packages/geolocator). iOS signing/device testing must be done on macOS.

## Verification

```bash
cd apps/mobile_flutter
flutter analyze
flutter test
flutter build web --release
flutter build apk --debug
```

Widget tests use in-memory tiles and a denied-location fixture, so drawing, dragging, Undo, Clear, confirmation, and small-screen layout are reproducible without network or GPS. Unit tests cover GeoJSON order/closure, area at different latitudes, invalid geometry, location-search responses, and saved demo-pond persistence.
