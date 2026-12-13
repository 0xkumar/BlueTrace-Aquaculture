> BlueTrace 1.7.93 replaces the form pin picker with boundary drawing. See [Current pond boundary location](POND_BOUNDARY_LOCATION.md). Existing pins remain stored and usable.

# Pond location pin

Create Pond and Edit Pond include **Locate Pond**. A farmer searches for a village,
town or coordinates, or uses **Current location** to move the satellite map. They
tap the actual pond and choose **Confirm Location**. The confirmed pin is saved
when the parent form is saved. Leaving the map without confirmation keeps the
previous form value; abandoning a changed selection asks before discarding it.

GPS and search position the camera only. They never silently select a pond.
Permission denial, unavailable GPS and timeouts leave manual selection usable.
Location is optional, including for existing ponds. Size and depth remain entered
manually; a pin does not calculate or replace area, stocking density or volume.

## Database update

Apply `supabase/migrations/202612060001_pond_location_pin.sql` to the existing
database before using pin saving in BlueTrace 1.7.92. The APK release includes an
identical `BlueTrace-1.7.92-database-update.sql` for SQL Editor use. It can be
reapplied safely and retains the existing creation/edit RPC signatures for older
clients. Test scripts use an isolated local PostGIS container, never production.

Dedicated `pin_latitude`, `pin_longitude` and `pin_updated_at` columns keep pins
separate from legacy boundary centroids and geographic area. Coordinates must be
finite, paired, and within WGS84 ranges. The server assigns the change timestamp.
Pin changes are audited and use existing farm access rules. Only the owner can
use Edit Pond, matching the existing details editor.

`create_pond_with_location` and `edit_pond_details_with_location` commit the pin
and other form details together. A missing migration causes a clear save error;
the app does not retry through an API that silently ignores location. Ordinary
edits omit unchanged pin values, preserving a location changed on another device.
Existing mapped ponds keep their geometry on name, depth or pin-only edits. An
explicit pond-size correction retains the current manual-area behavior.

Complete farm reset continues to delete pond setup and its pins. It does not
restore the historical archive-and-copy reset behavior.

## Map services

The prior Esri World Imagery and place-search configuration is reused. Attribution
appears on the map and in search results. The supported build defines remain
`SATELLITE_TILE_URL`, `SATELLITE_ATTRIBUTION`, `SATELLITE_ATTRIBUTION_URL`, and
`MAP_SEARCH_URL`; provider setup and usage requirements are described in
[the historical configuration notes](POND_BOUNDARY_MAPPING.md#map-providers-and-configuration).
The map needs a connection for new imagery and place searches. Coordinate search
is local. A failed tile load has Retry and does not discard the selected point.
There is no background location request or ongoing tracking.

## Verification

`bash scripts/test-pond-location-pin.sh` checks the new migration against the full
current schema, reapplies it, and verifies pin persistence, area independence,
invalid inputs, owner isolation, legacy boundaries, preparation and farm reset.
Flutter tests cover form integration, cancellation, denied GPS, search, stale GPS
responses, zero coordinates, missing migrations, and small/large-text, landscape
and tablet layouts. Widget tests use in-memory tiles. Hardware GPS, Android
installation and real satellite-map gestures require a connected device; they
are not represented as verified by widget tests.
