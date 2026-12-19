# BlueTrace database setup — 18 December 2026

## Your current Supabase project

For the project checked in the latest reports, the recommended path is the
[six ordered purpose-based updates](BlueTrace-pending-updates-2026-12-18/README.md).
They retain the already-installed pond identity and reset repairs, complete the
four missing feature updates, restore manual Feed bag weights and correct API
permissions. Follow that guide, then run the installed-update check again.
This path preserves existing records and requires no new APK.

If you are postponing the combined upgrade and have already installed clean
farm reset and Pond Activity, use the smaller
**[Pond Activity reset repair](BlueTrace-pond-activity-reset-repair.sql)** for the
reported reset error. Run the complete file; it changes functions and preserves
records. Its success message is `SUCCESS: Farm reset now clears Pond Activity safely. Existing records were not changed.`
Then reopen the app and use its owner-confirmed Reset Farm action when ready to
discard the selected farm's test data. This server repair needs no new APK.

Use **[BlueTrace-current-project-upgrade-2026-12-18.sql](BlueTrace-current-project-upgrade-2026-12-18.sql)**. This is the combined upgrade matched to the schema report you supplied. You do not need to rerun the older individual updates.

1. Open your current Supabase project → **SQL Editor** → **New query**.
2. Open the upgrade file above, copy **the entire file**, paste it into the editor and click **Run**.
3. The result should be exactly:

   `SUCCESS: BlueTrace database upgrade complete. Existing data preserved.`

4. Close and reopen the app. Check creating a pond, Start Cycle, optional Location, feed, Farm Overview, Reports, Store and Pond Activity with new test records.

The file runs as one transaction, checks known schema versions before writing, checks the resulting schema before committing and reloads the API schema cache. A failure rolls back that run. It can be run again after a successful installation. If it reports an unexpected schema version, retain the full error for diagnosis instead of running old patches at random.

**The upgrade has not been applied to your live project by Codex.** It keeps existing accounts, farms, ponds, crops, records, stock quantities, costs and sharing data. It restores the current repository's access rules; Read access does not permit writing.

## What was missing

The supplied schema corresponds to the current migrations with five updates missing:

- Pond access hardening: Read/Write permission enforcement, confirmed-phone invitation checks, immutable pond links, valid farm timezones and finite numeric inputs.
- Server timestamps for newly recorded applications.
- Saving and validating Report filter settings.
- Store purchase-date safeguards and allocation helpers, so stock cannot supply pond usage before its purchase date.
- Persistent physical pond identity across closed and running cycles.

The combined file now also includes the 18 December Pond Activity reset repair.
It also replaces the specifically reported old `store_feed_identity` constraint,
which allowed only 10/15/20/25 kg bags. Both known versions are checked; an unknown
version causes rollback. Manual weights use the app's positive-weight and
three-decimal-place rules. Existing product quantities and costs are preserved.
Earlier copies generated before that repair are superseded: download the current
file and check its hash against the current manifest. Relative to the supplied
inventory it adds or updates 23 functions, ten triggers and seven constraints.
It also repairs the existing Feed bag-weight constraint.
It also restores the current table, column and function grants and app policies
without replaying historical data conversions. It retains the nursery fix
already installed in your project: shifting into an existing pond reuses that
pond's ID.

The reset repair deletes the selected farm's complete Pond Activity journal and
suppresses only reset-generated deletion events using the private reset scope.
Normal activity, permissions, foreign keys and existing RPC signatures remain.
Farm/creation locking also prevents a concurrent report or root creation from
deadlocking on activity's farm FK or escaping the reset's collected record IDs.

All 89 supplied table shapes match the reconstructed installed schema. Water Report fields were added in a different physical order; their names, types, defaults and nullability match. Both known orders are accepted, so the upgrade preserves that table without rebuilding it. All 300 well-formed application function hashes match the reconstructed installed version. One supplied buyer-validation hash is incomplete; the existing validator must match the canonical function when the upgrade runs. Supabase's separate `rls_auto_enable` helper is retained.

Existing duplicate test pond rows remain unchanged. Preventing future duplicate identities does not merge the old nursery-created duplicate or remove a conflicting active crop. Use a new test farm, or the app's explicit Reset Farm flow when you intentionally want to discard that farm's test records. Do not delete pond rows manually to bypass the name check.

## A completely new Supabase project

Use **[BlueTrace-fresh-project-setup-2026-12-18.sql](BlueTrace-fresh-project-setup-2026-12-18.sql)** only in a new PostgreSQL 17 Supabase project with no application tables or Auth accounts. **Do not run this file in your current project.**

Run the complete file once in SQL Editor. Its final result is:

`SUCCESS: BlueTrace fresh database setup complete.`

This is the final application schema, rather than a concatenation of every historical patch. It includes permanent ponds and separate crops, all application functions and their retained internal helpers, triggers, indexes, constraints, RLS and API grants, the Auth profile-creation trigger, two private Storage buckets and their policies, settings, growth benchmarks, feed-rule configuration and twelve application categories. It contains no demo accounts, farms, purchases, feed products or market prices.

The file uses Supabase's managed Auth/Storage schemas and existing roles. It does not recreate or replace those managed services. `pgcrypto` and PostGIS use the `extensions` schema.

SQL does not configure project secrets, SMS/email delivery, sign-in providers, redirect URLs, mobile app environment values or Edge Function deployments. Configure those separately using the existing project setup. Keep app callback URLs consistent with `supabase/config.toml`. A new project's URL and public key must be used when building an app for that project.

## Earlier SQL files and future updates

Keep `supabase/migrations` and the earlier release files as development history. Old SQL Editor tabs are saved scripts; the running application uses the database objects those scripts installed. There is no requirement to keep every old editor tab open or rerun its contents. These two files replace the installation steps for the current release, not the repository's historical records.

Your project has no `supabase_migrations.schema_migrations` table. These files deliberately do not invent migration-history rows or mark unexecuted conversions as applied. Do not subsequently run the entire migration directory against this project with `supabase db push` without first planning history alignment. Future schema changes should use new, dated upgrades from this consolidated state.

## Verification and limits

The local verification uses synthetic records and a Supabase-shaped Auth/Storage
test harness. **All 45 current workflow suites passed on each installation path:
90 successful runs, zero failed.** It compares final definitions and effective
table, column and function grants, preserves existing rows, forces a failure
after DDL to prove rollback, rejects the wrong setup file and exercises
simultaneous pond-name claims. The added reset regression commits records before
resetting; the earlier single-transaction fixture hid the Pond Activity bug.
Raw results and exact SQL hashes are in
[database-consolidation-20261217](database-consolidation-20261217/).
Focused repair, legacy-data and save/reset race results are in
[pond-activity-reset-repair-20261218](pond-activity-reset-repair-20261218/).

Tests run on PostgreSQL 17.5 and PostGIS 3.5.2. Your supplied project reports
PostgreSQL 17.6 and PostGIS 3.3.7. The files check installed definitions on
execution; isolated SQL tests do not replace testing authentication, Storage
uploads, API calls and the app on the actual hosted project. No app UI, routes
or native configuration changed. Historical migration files remain unchanged;
the reset repair is a new forward migration.

Reproduce the isolated build and checks with the cached `postgis/postgis:17-3.5` Docker image:

```bash
python3 scripts/test-database-consolidation.py
```

The test runner has no live backend URL option, exposes no database port and removes its disposable container when it finishes.
