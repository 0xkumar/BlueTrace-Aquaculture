# Activity

Activity replaces Prices in the farmer's second bottom navigation position.
Prices occupies the former Farm Guide slot in the Home tools grid and opens the
existing Today Prices screen.

Version 1.8.43 renames the combined page and bottom navigation from Farm Activity
to Activity, including empty/error messages. Routes and repository identifiers
retain their existing names. Pond Activity now shows each recorded farm time
below its action using the approved left-aligned grid. Its native captures match
the approved preview exactly at 390px and 320px. All 113 focused release checks
and static analysis passed; evidence is in
`preview/pond-activity-alignment-implemented-20261219/`.

## Combined history

The page combines the existing Pond Activity and Store Activity feeds for the
active farm. It preserves their original timestamps, names, historical values,
access rules, and detail inspectors. Rows show action/time, product, quantity,
and pond or Store name with the person who recorded the change.

As of 1.8.42, Farm Activity shares `InventoryPage` with Pond and Store Activity,
including the same title/subtitle typography and theme. Action text uses the
reference's medium weight and shared Add/Edit/Delete colour functions; dropdown
labels and arrows use the same neutral ink as Pond Activity's sort control.
The Store menu entry and its page title both read **Store Activity**.

The compact dropdown has two independent selections:

- Activity: All Activity, All Pond Activity, or Store Activity.
- Product: All products, Feed, Minerals, Probiotics, Chemicals, or Seed.

For example, select All Pond Activity and Feed to see feed changes across all
ponds. Changing the activity source retains the chosen product. Clear filters
resets both selections and search. Search includes older history, rather than
only the rows already displayed. Time sorting is the default; Ponds sorts names
within each date, matching the Pond Activity convention.

The repository merges the two time-ordered streams using separate keyset
cursors and preserves unconsumed records between loads. Cursor scope includes
the farm, source, product, and search. Sparse filters continue scanning older
pages before reporting no matches. A failed source produces an error and Retry;
an older-page failure preserves existing rows. Changing farms or filters
discards stale responses. The existing authorized `get_pond_activity` and
`get_store_activity` RPCs are reused; this feature adds no database migration.

## Farm Guide removal

Removed the mobile guide list, articles, checklist screens and loader, their
routes and navigation entries, plus the admin guide section, publisher action,
loader and component. Technician access and Ask Expert remain available with
their existing authorization. Historical database tables and migrations are
retained; no stored records were deleted.

## Verification

Feature tests cover merged pagination, timestamp ties, cross-source keys,
source/product combinations, historical category edits, search across older
pages, cursor scope, retries, refresh, stale responses, farm switching, both
detail inspectors, and Home/Farm Activity/Prices navigation. Layout tests and
native Flutter captures cover 320, 390 and 768 logical pixels, including 2× text
at 320 pixels. Large text uses stacked labeled rows to remain readable.

Run from `apps/mobile_flutter`:

```sh
flutter analyze --no-pub
flutter test --no-pub test/farm_activity_repository_test.dart test/farm_activity_screen_test.dart test/home_navigation_update_test.dart
flutter test --no-pub
```

To regenerate native widget captures, run the screen and navigation tests with
`BLUETRACE_CAPTURE_FARM_ACTIVITY=1`. They use synthetic fixtures and the real
Flutter widgets, fonts, navigation, and detail inspectors; they are not live
production data or physical-device screenshots. Captures are written to
`preview/farm-activity-implemented/`.

Admin verification includes the guide-removal regression, technician action
authorization, TypeScript checking, and linting. Root repository validation and
tests should also pass.

### Implementation verification, 19 December 2026

- Farm Activity repository, screen and Home navigation: 28 tests passed.
- Flutter analysis: no issues. Formatting and `git diff --check`: passed.
- Full Flutter regression run: 2,608 passed, 72 skipped, five failures. All five
  were Store tests looking for the generic Add a Store Record button on category
  pages, which already use category-specific action labels. Updated those
  selectors to the existing stable action key. Both affected files then passed
  in full: 31 inventory tests and 27 warehouse tests. The full suite was not
  repeated after this test-only correction; no failed case remains unresolved.
- Admin: all four test files passed; TypeScript, changed-file lint, and the Next.js
  production build passed. Removed guide sections and publisher actions are
  covered while technician authorization remains checked.
- Root repository validation and all three root test files passed.
- Visually inspected native Flutter captures of the combined timeline, dropdown,
  Pond + Feed selection, record details, navigation, and enlarged-text layout.

These checks used local code and synthetic test fixtures. No physical-device or
hosted production verification, deployment, or database deletion was performed.

The 1.8.42 style alignment passed 110 focused checks across Farm/Pond/Store
Activity, Home navigation, Store menu navigation, inventory and warehouse flows.
Analysis remained clean. Fresh native renders are in
`preview/activity-style-aligned-20261219/`, including 320/390/768-pixel Farm
Activity layouts and enlarged text. The full project suite was not repeated for
this styling and label update.
