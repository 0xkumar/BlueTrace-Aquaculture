# Pond mapping verification — 18 September 2026

- `flutter analyze`: no issues.
- `flutter test`: 19 tests passed, including area/GeoJSON validation, denied-GPS drawing, Undo, Clear, dragging, confirmation, narrow screens, rotation, keyboard layout, geocoder handling, and demo persistence.
- PostgreSQL 16 / PostGIS 3.5 with both app migrations: 62 pgTAP assertions passed (16 existing schema checks and 46 boundary checks). The standalone database used the auth/storage fixture in `tests/database/bootstrap.sql`; no live Supabase project was modified.
- Chrome, 390 × 844 viewport, accessibility enabled: opened Create Pond, searched coordinates, drew five distinct vertices over satellite imagery, confirmed the boundary, saved the pond, refreshed the browser, and reopened the same five vertices and 15.59-acre preview.
- Browser check confirmed persisted GeoJSON coordinate order is `[longitude, latitude]` and the closing coordinate repeats the first.
- A browser accessibility hit-area issue discovered during that check was fixed by keeping raw pointer handling on the map while retaining separate accessible controls.
- Repository validation and domain-rule tests passed.
- Release web build and Android debug APK build passed. The Android build required regenerating damaged generated Dart, Gradle, and CMake caches; the old cache files were moved into a recoverable `.qa/pond-mapping` backup.
- The phone-sized preview endpoint returned HTTP 200 after the final build.

Screenshots are captured from the running Flutter app, not design mockups:

- [Drawing the boundary](../preview/pond-boundary-example.png)
- [Confirmed boundary in the form](../preview/pond-boundary-confirmed.png)

For rollout, apply the new [database migration](../supabase/migrations/202609170001_pond_boundaries.sql). See [mapping setup](POND_BOUNDARY_MAPPING.md) for provider configuration, permissions, and the distinction between demo previews and server-verified area.

The laptop preview can be served after a web build:

```bash
cd apps/mobile_flutter
flutter build web --release
cp ../../preview/pond-mapping-phone.html build/web/phone-preview.html
cd build/web
python3 -m http.server 4190 --bind 127.0.0.1
```

Open `http://localhost:4190/phone-preview.html`. The page embeds the real app at phone width. New ponds in demo mode are stored only in that browser/device.
