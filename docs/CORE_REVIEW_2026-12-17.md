# Core review — 17 December 2026

This review checks the current BlueTrace code against the approved screens and future-record behavior. It does not reset test data, change the live Supabase project, apply migrations, or prepare the combined SQL update. The app remains version 1.8.38+347; the Android compilation in this review is validation, not a new distributed release.

## Structure and identity

The intended ownership chain is **account → farm → permanent pond → crop cycles → dated records**. Store products and receipts belong to the farm. Each cycle has its own ID; closing or restarting a cycle does not create another physical pond. A nursery shift into an existing destination reuses that destination's pond ID and creates the destination crop separately. Preparation records are linked to the appropriate preparation period and retained when its crop starts.

New pond creation and renaming must check normalized names within the selected farm, including closed ponds. A different farm can have the same pond name. The prepared persistent-identity database migration adds server protection, including concurrent requests. It preserves existing test records and requires the earlier nursery integrity upgrade. Neither update was applied to the live database during this review.

Farm changes rebuild scoped pages and expire unfinished session drafts. Account changes recreate scoped repositories. Pond routes check access to the selected farm and pond; shared cycles use their separate authorized read path. The navigation review and widget tests cover opening pages, selecting a pond, returning with Back, history shortcuts, and retaining the requested farm/cycle.

## Confirmed fixes

1. **Local saved observations could disappear on reopening.** Sampling/feed could save a local pond/date cycle identity while Daily Records expected an older fallback ID. Daily Records now accepts the matching local identity while preserving explicit current-cycle ownership, pond/date limits, and deletion controls. A regression verifies that a previous cycle's sample remains excluded.
2. **Local feed reads could show zero for a saved cycle.** When a local pond summary omitted `current_crop_id` but its cycle row existed, feed reads used a different fallback from the record editor. They now resolve the saved open cycle with the same pond and stocking date. The pond-picker regression confirms that feed is read only for the pond selected for entry.
3. **Repository validation was reading generated binary artifacts.** The source validation helper now skips generated build directories and binary formats while retaining its source/configuration secret scan and structural checks.

The first two fixes affect local/demo data. The live equivalents already resolve explicit backend cycle identities. The review did not introduce a new live calculation formula or alter FCR's opening-feed requirement.

Older Flutter tests were updated where they still expected retired tab positions, labels, weight-first displays, missing optional Location, fewer history categories, or reusing a closed pond name for a new physical pond. Store tests now follow the user's confirmed policy: an owner may correct product/pack details while a purchase is entirely unused; used purchases keep those details locked. The local database test checks that same rule.

## Design and refresh behavior

All application UI files, routes, themes, assets and native configuration match the start-of-review source hashes. The approved Current cycle grid remains two rows of three metrics: Total Feed / Today Feed / Est FCR, then Est Biomass / Shrimp Count / Est Survival. The existing compact header, DOC, action menu, Farm tools, optional Location and Pond Activity design remain in place.

The current approved refresh behavior is retained: show the last dated estimates with **Updating cycle summary…** while refreshing; replace them when fresh data arrives. A failed refresh clears those estimates and provides the existing unavailable/retry state. An older growth test that expected values to disappear during a pending refresh conflicted with the newer approved-screen test and was reconciled with the latter.

Seven actual Flutter fixture renders check the fixed grid for DOC 0/1, existing ponds, long values, 320/390 px widths and 200% text. The grid stays in three columns; values remain visible, and labels wrap at large text sizes. These are synthetic widget renders, not installed-phone screenshots.

## Validation evidence

The completed results and raw logs are in [release/core-review-20261217](../release/core-review-20261217/). The final machine-readable verification records the Flutter test totals and Android artifact inspection.

- Flutter static analysis: no issues.
- Full Flutter suite: **2,598 passed**, **73 skipped**, across 276 test files. Optional capture/diagnostic scenarios remain explicitly reported as skipped.
- Additional fixed-grid capture checks: seven passed.
- Repository tests: three passed; repository structural checks and source secret scan passed.
- Admin tests: three passed; production build passed. ESLint reports zero errors and one existing unused-variable warning in the dashboard section page.
- All 121 database migrations install in chronological order on a fresh, isolated Postgres/PostGIS schema.
- All 101 directly named client RPC functions exist in that schema. Argument-name checks pass for 99 statically inspectable parameter maps; this is a static compatibility check, not a substitute for runtime authorization tests.
- Forty-two existing SQL smoke scripts passed against the latest schema. The additional `core_workflows_smoke.sql` passed with new synthetic records: create two farms and ponds, retry Start Cycle without duplicating a pond/crop, save/retry/edit feed, read farm feed before sampling, calculate count/feed estimates, retain Store corrections only while unused, record expenses, shift into the existing destination, conserve feed/costs, open farm reports, and deny another owner access.

The initial sweep also executed 54 historical SQL scripts that did not pass as standalone latest-schema tests. They are **not counted as passing**. Some require setup before a particular migration; others assert superseded behavior such as non-Store feed, repeated same-day reports, one-based DOC, a single owned farm, or combined package-variant balances. Each result and reason is retained in `database-smoke-results.json` and `database-triage.json`. Production rules were not weakened to satisfy those older fixtures. The older all-history database shell runner also postpones migrations in a dependency order that no longer represents a clean current installation; use the chronological review evidence when preparing the combined update and consolidate that test entry point with it.

## Before publishing

This is local source, widget, build and isolated-database verification. It does not certify every device or every future input.

- The combined SQL still needs to be prepared and applied to the app's actual Supabase project. Existing duplicate test pond records remain unchanged; they are not repaired by an APK installation.
- Android release builds currently use the development signing key. Configure the production upload key before publishing to Google Play.
- Test the final database/app pair on real Android and iOS devices, including authentication callbacks, farm switching, location/map permissions, purchase corrections, cycle start/restart and nursery transfers. iOS compilation/signing requires Xcode and was not available in this Linux workspace.
- Android compilation emits the existing optional Cupertino icon-font warning. The app's own icons use Material assets; check native iOS interactions during device QA. iOS blog sharing currently uses its existing copy fallback when the Android-specific native share channel is unavailable.

No live records were deleted, merged, renamed or closed by this review. Historical test-data cleanup can be handled explicitly with the later database update.
