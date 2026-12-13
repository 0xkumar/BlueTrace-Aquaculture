# Pond and cycle creation

The compact Start Cycle form, Store PL deduction and transport-inclusive cost
allocation are described in [BlueTrace 1.5.99 release notes](../release/BlueTrace-1.5.99-release-notes.md).
From Store Yes saves the pond's allocated PL cost and stock deduction together.
From Store No leaves Store quantities and costs untouched.

A pond is a saved farm location that can be reused for later shrimp crops.

- Create Pond shows the farm name, pond name, and the existing satellite map boundary picker. Saving persists the pond without seed, stocking, or crop records.
- A centered green-check success dialog offers Create Cycle and Back to Pond List.
- Start Cycle fixes the farm and pond, then asks for total seed, stocking date, batch month (month and year), check trays (1–5), hatchery, and species. Expenses remain separate from this form.
- The 18 October Pond insights update displays Total feed used (kg) only when registration is two or more calendar days after stocking (for example, stocked 1 October and registered 3 October). The quantity is required then, including an explicit zero if none was used; the field is hidden for same-day and next-day registration. It covers feed through the day before registration and is saved once with the cycle. Stocking day is DOC 0. See [the confirmed protocol](POND_INSIGHTS_PROTOCOL.md) and its additional migration before using the updated form against a live database.
- After a confirmed cycle save, the success dialog always offers Back to Pond List. Create Another Pond Cycle appears when another pond is available; a single pond opens directly, while several ponds open a chooser.
- Each cycle has its own retry ID and batch month. Pond history groups crop dates by batch month, with stocking month as the fallback for legacy records.
- Batch month is required: the farmer must explicitly select it before saving. Store Pond usage groups by the selected month/year within each farm, independently of actual stocking dates, and opens Batch economics and Pond cycles tabs. Older Store cycles without a recorded selection remain under Batch not set.
- Completed ponds offer Start Cycle alongside history. A new crop reuses the pond ID and boundary, preserves historical records, and resets the current seed summary and nursery origin. Its stocking date must follow the previous crop's closing date because daily operational records are keyed by pond and date.
- Feed, counts, expenses, and nursery transfer balances for a current crop exclude prior crops. Lifetime financial history remains available through the existing financial RPC.
- Pond Overview → Pond Cycles lists only that permanent pond's cycles, newest stocking date first. Each card shows the selected batch month, Running/Closed status, stocking and closing dates, species, seed stocked, and hatchery. Separate cycles remain separate even in the same batch. Legacy cycles without batch metadata say Batch not set. The option is also available on closed and unstocked pond overviews; pull down to refresh. This view uses existing cycle and stocking records and requires no additional database migration.

## Database upgrade

Apply `supabase/migrations/202610070001_separate_pond_and_cycle_creation.sql` before releasing the updated app. It adds batch metadata, `create_pond_cycle`, and `get_pond_cycle_financials`, with farm-owner authorization and transactional stocking. This repository change does not apply migrations to production.

For the Store batch screens, also apply `supabase/migrations/202610090002_store_batch_usage.sql` after the preceding Store migrations. Nursery destinations inherit their source cycle's selected batch. See `docs/FARM_INVENTORY.md` for recorded-profit rules and upgrade details.

## Validation

`flutter analyze --no-pub`, Flutter widget/repository tests (including `pond_cycle_creation_test.dart`), `npm test`, and `bash scripts/test-pond-database.sh`. The database runner uses an isolated local PostGIS database and includes `pond_cycle_creation_smoke.sql`.
