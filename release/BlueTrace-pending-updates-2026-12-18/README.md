# BlueTrace — six purpose-based database updates

Use these files for the existing project checked on 18 December 2026, after
pond identity protection and the Pond Activity reset repair were installed.
They address the reported missing updates, extra permissions and old Feed
bag-weight constraint. This set is an alternative to the combined upgrade.

## Install in this order

Open each file, copy its **entire contents** into Supabase → **SQL Editor → New
query**, and click **Run**. Complete one file before opening the next.

| Order | File | Purpose |
|---|---|---|
| 01 | [Pond access and validation](01-pond-access-and-validation.sql) | Current access functions, record ownership checks, farm assignment/timezone guards and finite-number validation. |
| 02 | [Application timestamps](02-application-timestamps.sql) | Server time for new application records. Existing timestamps are preserved. |
| 03 | [Saved Report filters](03-saved-report-filters.sql) | Store and validate Report filter settings. |
| 04 | [Store purchase dates](04-store-purchase-dates.sql) | Prevent purchases from supplying usage dated before their purchase date. |
| 05 | [Feed bag weights](05-feed-bag-weights.sql) | Valid manual weights, including 30 kg and decimal weights, with up to three decimal places. |
| 06 | [API permissions](06-api-permissions.sql) | Intended table, column and function permissions; remove extra anonymous/public rights while retaining the trusted service role. |

Each file returns one result beginning **`SUCCESS 01/06`**, **`SUCCESS 02/06`**,
and so on. The last file returns:

`SUCCESS 06/06: API permissions updated. Existing records preserved.`

If a file fails, keep the full error and stop before running the next file.
Each file is a transaction: that file's changes roll back on failure. Files
already completed remain installed and may be reapplied safely.

## Confirm the result

Run [the installed-update read-only check](../BlueTrace-installed-updates-check-read-only.sql)
again and paste its single `diagnostic` result into the conversation. Expected:

- `overall_status`: `ALL_EXPECTED_OBJECTS_CURRENT`
- All six feature statuses: `CURRENT`
- Every summary section: `missing: 0`, `different: 0`
- `differences`: `[]`

The platform helper `rls_auto_enable()` may still appear under
`additional_objects`. These updates preserve it.

Then check a manual 30 kg Feed purchase, creating and starting a pond, Feed
records, Report filters and Pond Activity in the app. Use Reset Farm when you
intend to discard the selected farm's test records.

## Data and application compatibility

These updates install definitions and permissions. They do not reset farms,
merge ponds, delete records or rewrite historical timestamps, quantities or
costs. Existing RPC signatures are retained. No APK is required.
Codex has not applied these files to the hosted project.

## Developer notes

The SQL files are byte-for-byte copies of forward migrations `202612180002`
through `202612180007` in `supabase/migrations`. Each has one purpose and a
stable chronological position. Historical migrations remain unchanged. Apply
future changes as new migrations rather than replaying older function versions.

The current project has no recorded Supabase migration history. These manual
upgrades do not invent history entries. Plan history alignment before adopting
`supabase db push` for this existing project.

Reproduce the local module checks with:

```bash
python3 scripts/test-purpose-database-updates.py
```

The harness reconstructs the reported definitions and effective permissions
using synthetic data in a disposable PostgreSQL 17/PostGIS container without
networking. It checks order, rollback, preservation, reapplication, the final
catalog and all 45 current workflow suites. Results are in
[purpose-updates-verification-20261218](../purpose-updates-verification-20261218/).
The fresh and combined-upgrade paths also passed 45 suites each: 135 successful
workflow runs across the three paths, with zero failures.

Local tests use PostgreSQL 17.5 and PostGIS 3.5.2; the hosted report identifies
PostgreSQL 17.6 and PostGIS 3.3.7. The post-install report and app check confirm
the outcome on the actual hosted project.
