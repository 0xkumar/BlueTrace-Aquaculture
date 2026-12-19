# Clean farm reset

Reset removes the selected farm's ponds, cycles, purchases, stock, operational
records, team/invitations and associated history. A new empty farm keeps the
name and owner. Login/profile, other farms, community content and managed
platform catalog options survive. Minimal request and retired-ID markers prevent
retries or delayed writes from restoring deleted records.

Custom Store brands, hatcheries and feed/treatment choices now use device storage
keys containing both account and farm IDs. Reset removes the selected farm's
keys, report selections/editor caches and pending commands. As approved during
testing, it also removes the current account's older shared suggestion lists,
including retired crop-name suggestions. Other accounts and other farms' scoped
choices remain. Old unscoped lists are not imported into the new farm.

Database provenance records UUID ownership before ordinary records are deleted.
Reset can therefore delete their later audit messages and snapshots, even if the
original report or purchase is already gone. Private feed definitions remain
while another farm or historical record still references them, and are deleted
when the final owning farm is reset. Managed catalog entries and priced products
are protected. The upgrade recognizes old Store definitions with matching
creation timestamps/brand/feed code and no platform stage, species scope or
price. Older global entries whose origin cannot be established are preserved.

The app journals reset intent before the RPC. Confirmed resets clear local data;
a failed server transaction leaves it intact. After a lost response, loading the
farm list checks a read-only receipt and finishes any committed cleanup. Recovery
does not initiate another reset. Failed device-storage writes reload the cache
and leave cleanup retryable. Local writes to retired farms/ponds are fenced.

## Applying the update

For an existing project with clean farm reset and Pond Activity installed, run
[`BlueTrace-pond-activity-reset-repair.sql`](../release/BlueTrace-pond-activity-reset-repair.sql)
as one complete SQL Editor query. This purpose-specific update changes three
functions; installing it preserves all existing records. Reset is still an
explicit, owner-confirmed action in the app. Reapplication is supported.

For migration-based installation, apply migrations chronologically through
[`202612180001_pond_activity_farm_reset.sql`](../supabase/migrations/202612180001_pond_activity_farm_reset.sql).
The mobile reset uses
`reset_farm_data_cleanly`; older databases cannot silently use the incomplete
endpoint. Installing an APK does not apply SQL. No live database has been changed
by the implementation or test scripts.

Pond Activity deliberately retains snapshots after an ordinary pond/record
deletion. Farm reset clears that entire farm's journal, including deleted-pond
history, before deleting the farm. The protected transaction/actor reset scope
suppresses reset-generated Delete events. Normal events and the farm foreign key
remain enabled. Reset uses a farm `NO KEY UPDATE` lock so an in-flight pond
writer can complete its activity FK check; new pond/product creation takes a
farm `SHARE` lock so reset cannot miss a newly created root record. Delayed writes
are rejected after the old farm is gone. No request flag can grant reset scope.

## Verification

`python3 scripts/test-pond-activity-reset-repair.py` uses a disposable PostgreSQL
17/PostGIS container with networking disabled. It reproduces the original FK
error before the repair, verifies installation/reapplication preserve every row,
and checks committed activity, deleted-pond history, duplicate legacy names,
rollback, permissions, retry, populated nursery/Store data and other-farm
isolation. Concurrent report saves and pond/product creation exercise both
save-first and reset-first ordering. Unknown function versions are rejected
before changes. Evidence is in
[`pond-activity-reset-repair-20261218`](../release/pond-activity-reset-repair-20261218/).

`python3 scripts/test-database-consolidation.py` verifies 45 current workflow
suites against both fresh and upgraded schemas, including the new committed-data
reset regression. Creating and resetting a pond in a single transaction alone
does not reproduce the original journal FK failure.

Flutter regression tests include `clean_farm_reset_repository_test.dart`,
`clean_farm_reset_storage_failure_test.dart`, the existing farm-reset tests,
manual-name pickers, Start Cycle and report-filter tests. They cover account and
farm isolation, approved legacy cleanup, stale/concurrent writes, lost responses,
read-only recovery and disk failures. Live-phone verification remains separate.
