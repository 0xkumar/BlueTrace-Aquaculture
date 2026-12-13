# Today Prices and Admin price editor

BlueTrace 1.6.71 shows the current saved Vannamei India prices through count 200 in **Today Prices**. Each market's saved count list stays available across days until Admin changes it. Saving a changed price replaces the displayed amount; unchanged counts remain. Only Vannamei is visible in Admin and the farmer screen.

Admin's **Shrimp market prices** page opens the current saved lists. Edit Count and Price cells, add counts, remove with Undo, then choose **Save all changes**. Drafts survive switching markets and the browser warns before leaving with unsaved edits. Cleared markets remain selectable so their counts can be entered again.

Farmer tables retain Count and Price columns, sorted counts, fractional rupee values, refresh/retry and Harvest Support. The date in the page heading is today's India date; saved prices continue to appear even when they were entered earlier. Opening or refreshing the page fetches the current saved rates.

## Database behavior

The `reference_price_lists` table records complete published lists per species, normalized market and legacy price date. `current_reference_price_lists` includes the current publication even when empty, while `current_reference_shrimp_prices` contains its count rows. This prevents deleted counts or a cleared list from falling back to older historical prices. Both views use the caller's row-level access policies.

`save_current_reference_price_batch` edits the active list in place. It retains row IDs and original author metadata, validates the entire list and compares the expected saved rows under the same lock as the legacy batch API. A stale editor receives a conflict. Only active platform admins can publish; demo mode cannot save illustrative prices.

The migration selects each existing market's newest eligible list without rewriting its rates. Legacy future-dated rows remain unpublished until an explicit nonfuture Admin write; advancing the calendar alone does not activate them. Rerunning the migration preserves cleared lists and publication eligibility.

Today Prices and pond valuation read the current India price source. The farmer market selector is removed. Exact Admin prices take priority through count 200; higher counts have no price. See [Farm Overview](FARM_OVERVIEW.md) and [Estimated stock value](ESTIMATED_STOCK_VALUE.md) for the confirmed calculation rules.

## Installation

1. Apply [BlueTrace 1.6.71 database update](../release/BlueTrace-1.6.71-database-update.sql) to the existing BlueTrace backend before rolling out the new clients. It can be rerun.
2. Continue using the persistent-price Admin introduced in 1.6.70, locally or hosted. This release needs no further Admin deployment. If that Admin update is not installed yet, use its supplied source with the existing environment configuration.
3. Install the 1.6.71 APK over the existing app. App identity, signing certificate and live public connection settings match 1.6.70.

The new clients require the supplied current-price views and save function. The SQL, Admin source and APK are a coordinated update. No live database migration, price write or hosted Admin deployment was performed during this implementation.

## Validation

- Mobile repository tests cover prices saved on earlier days, replacement, removed counts, empty lists, pagination, failures and the shared valuation source.
- Farmer screen tests cover Vannamei-only presentation, count sorting, fractional values, market isolation, refresh/retry, narrow screens, large text and Harvest Support navigation.
- Admin tests cover current loading and pagination, cleared markets, one atomic save, no browser-selected price date, validation, conflict/error handling, role checks and disabled Tiger entry.
- The isolated PostgreSQL runner exercises the full baseline migration sequence, backfill, repeat application, complete replacement, empty publications, eligible and future lists, financial valuation, permissions and concurrent stale editors. It uses a disposable local database.

Release build and signature checks are recorded in `release/BlueTrace-1.6.71-build-verification.json`.
