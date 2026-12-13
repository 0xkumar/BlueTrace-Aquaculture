# Pond boundary location — BlueTrace 1.7.94

Create Pond requires a confirmed map boundary. The compact Pond Location field opens Draw Pond in satellite view. Search or GPS moves only the camera; tap at least three corners to create the outline. Drag corners, Undo, Clear (with confirmation), and switch to Explore map for navigation. Confirm Pond Boundary returns the outline to the form. Back asks before discarding changed corners, and cancelling retains the previous form selection.

Place suggestions appear automatically after three characters and a 350 ms pause. The keyboard stays open while typing; clearing or shortening the query removes the list. Results prefer the current map area. Selecting a suggestion resolves that exact place and moves only the camera. Older responses, including place-resolution responses, are ignored after new text is entered. Manual Search and coordinate entry remain available. No additional database migration is required for the 1.7.94 autocomplete update.

Pond Size defaults to Acres and Pond Depth to Feet, with full unit labels at the right. Hectares and Meters remain available. Clearer input outlines are scoped to pond setup. The entered size remains the source for density, volume and other calculations; the mapped area is a location preview.

Existing ponds can draw or edit their boundary from Edit Pond. Old single pins provide the starting camera position, and historical boundaries reopen as outlines. Existing unmapped ponds remain editable without requiring retroactive mapping. Ordinary form saves omit unchanged location values so they preserve changes made by another device.

## Storage and rollout

Apply `release/BlueTrace-1.7.93-database-update.sql` before installing the APK. It includes the idempotent 1.7.92 pin migration followed by `202612060002_pond_boundary_location.sql`. This work does not modify the production database.

`map_boundary_geojson` stores the location outline independently of `boundary_geojson`, the historical geometry used to derive area. PostGIS validates 3–500 distinct corners, closure, coordinate ranges, non-crossing geometry and area limits. The server normalizes the ring, derives the pin centroid and sets its timestamp. Entered area/depth and existing financial/cycle calculations are preserved. Boundary changes are audited under existing pond access policies.

Create and Edit use separate atomic RPCs, with no silent fallback against an old schema. Failed boundary saves roll back all associated form changes. Client-generated pond IDs make a retry safe; a different previously saved outline requires Edit Pond. Ordinary size corrections preserve the new location outline. Complete Farm Reset removes the outline with its pond.

## Verification

- `pond_place_suggestions_test.dart`: automatic suggestions, debounce, fast edits, stale responses, selection/retry, disposal and keyboard layouts.
- `pond_map_search_test.dart`: suggestion filtering, selected-place resolution, Unicode labels, coordinates, service errors and WGS84 camera results.
- `pond_boundary_test.dart`: geographic validation and GeoJSON edge cases.
- `pond_boundary_screen_test.dart`: drawing, dragging, undo, clear, denied GPS and confirmation.
- `pond_boundary_safety_test.dart`: search/GPS do not create corners, stale GPS responses, cancellation, duplicate confirmation and responsive layouts.
- `pond_boundary_location_test.dart`: persistence, measurement preservation, canonical geometry, atomic RPC selection, retry and missing-schema behavior.
- `pond_location_forms_test.dart`: required creation boundary and Edit Pond selection/cancellation.
- `scripts/test-pond-boundary-location.sh`: isolated current-schema PostGIS checks, migration reapplication and existing pond preparation/edit/reset regressions.

Rendered form captures are in `preview/pond-boundary-implemented-20261206`. They are Flutter widget renders, not screenshots from Android hardware. Hardware GPS, installation and live map gestures have not been verified on a connected Android device.

Autocomplete implementation follows the provider's [suggest/selected-place flow](https://developers.arcgis.com/rest/geocode/suggest/). A read-only live probe for the partial query `Bhim` returned five suggestions and resolved Bhimavaram; see `release/BlueTrace-1.7.94-place-service-probe.json`.
