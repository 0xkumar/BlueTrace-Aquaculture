# Nursery transfers and ongoing Store usage

BlueTrace 1.8.5 fixes a cycle-wide protection rule that rejected new feed and application entries in both nursery-transfer source and receiving ponds.

Apply [the incremental database update](../release/BlueTrace-1.8.5-database-update.sql) in the existing Supabase project's SQL Editor, then install the APK over the existing application. The update requires the database migrations shipped through 1.8.4. It changes functions and triggers without deleting farm data. Installing an APK does not apply SQL. Live deployment has not been performed here.

A receiving pond can record its own feed and applications from its transfer date. An active source pond can record ongoing usage after its latest outgoing transfer day. Source records dated on or before that day remain protected because source feed and costs through that day are included in the transfer. Closed cycles remain protected. Receipt, purchase and PL protections remain at their existing scope.

The date-aware check applies to new entries, corrections, deletions and inventory allocation changes. Both the old and new record dates are checked to prevent moving an entry across the protected boundary. Receiving a transfer alone does not freeze a cycle; making a later outgoing transfer freezes the source history through that new date. The normal pond locks serialize records with transfer calculation.

Run `bash scripts/test-nursery-ongoing-usage.sh` for the isolated PostGIS reproduction and regression checks. The test first reproduces the exact reported failure on the previous schema, applies the migration twice, and verifies ongoing source/destination usage, receiving-pond transfer-day records, protected history, chained transfers, stock conservation, purchase dependencies and reset behavior. Flutter coverage is in `test/nursery_post_transfer_usage_test.dart`.

The release passed 134 focused Flutter tests and static analysis. The older `store_entry_edits_smoke.sql` fixture has the same unrelated package-variant assertion before and after this change; it was reproduced separately. Device installation and production deployment have not been verified.
