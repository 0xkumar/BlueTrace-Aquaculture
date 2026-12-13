# Pond management review — 2 October 2026

## Scope

Reviewed the farmer app's pond creation, boundary mapping, stocking, feed,
count samples, treatments, tray checks, water and Vibrio reports, harvest
records, cycle closure, insights, invitations, session caches and calculator.
Hatchery screens and workflows were excluded from implementation changes.
Existing unrelated workspace changes were preserved.

## Fixes

- Restricted direct updates to pond/farm identity and crop lifecycle fields.
  An owner cannot move pond records to another farm through a crafted request.
- Financial RPCs now honor a manager's assigned ponds. Removed and suspended
  users lose pond access. Cross-farm member assignments are rejected.
- Invitations use the phone verified by Supabase Auth. Editing a profile's
  contact number cannot claim someone else's invitation. Reinvitation replaces
  old pond assignments; an all-pond READ invitation stays read-only.
- Removed anonymous execution of privileged database functions without
  reopening retired RPCs.
- Repository caches rebuild when the signed-in user changes. A late response
  from a previous account cannot replace the current account's pond list.
- Feed quantities and daily notes/time/fasting save in one database transaction.
  Feed dates must fall within the active crop. Adding feed clears fasting.
  Pricing uses the farm's timezone. Existing correction locks remain enforced.
- Closed crops cannot have feed deleted or stocking corrected. Stocking dates
  cannot be moved after existing operational records.
- Preserved PostgREST count and daily-detail upserts while blocking movement
  of existing records to another pond. Corrections cannot forge their author.
- Recalculation uses the database's authoritative algorithm and authorization.
  It no longer queries a forbidden financial column or treats failed reads as
  zero feed. Removing all feed clears the previous biomass estimate.
- Assigned staff can load operational insights without financial permission;
  unexpected database errors remain visible to the caller.
- New numeric records reject NaN and infinity.
- Water reports now capture ionised and un-ionised ammonia, nitrite (NO₂),
  days of culture, pond area and water depth. The database calculates days of
  culture and mapped area; historical nitrate readings keep their meaning.
- Redesigned calculator navigation, categories, tool cards, form headers and
  result panels. Preserved formulas and species behavior. Fixed narrow-screen
  unit controls and made harvest support scroll when screen height requires it.

## Verification

Completed locally:

- Flutter static analysis: no issues.
- Flutter tests: 221 passed.
- Node domain and endpoint tests: 12 passed.
- Clean migration replay, existing READ-membership upgrade, and all six database suites: passed.
- Android debug APK: built successfully.
- Calculator menu and feed-result previews: rendered and visually inspected.
- Repository validation and `git diff --check`: passed.

The repeatable SQL runner starts an isolated PostgreSQL 16 / PostGIS 3.5
container, installs every migration from scratch, runs the suites below, and
removes its container. It never connects to production.

```bash
bash scripts/test-pond-database.sh
npm test
cd apps/mobile_flutter
flutter analyze
flutter test
flutter build apk --debug
```

Database suites cover two independent owners, assigned/read-only/removed
managers, suspended users, anonymous callers, invitation spoofing, authorized
writes, full-column upserts, crop closure, feed corrections, transaction
rollback, timezone boundaries, metric invalidation, buyer harvest participation,
private expert questions and community permissions. Assertions for new access
regressions check the expected SQLSTATE so syntax errors cannot pass as denials.

Flutter regressions include all existing app tests plus account-switch cache
invalidation, late responses from a previous account, operational-only insights,
calculator navigation/formulas, and 320-pixel layouts at 150% text size.
Node tests exercise domain formulas and the metric endpoint's authorization,
failed reads and invalid inputs.

Previews: `preview/calculator-redesign.png` and
`preview/calculator-feed-redesign.png`.

## Deployment boundary

These changes are local. Apply all pending migrations in order, including
`202610020001_pond_access_hardening.sql` and
`202610020002_water_report_parameters.sql`, before releasing the updated app,
and redeploy `recalculate-pond-metrics`. The updated Quick Input save uses the
new `save_daily_feed_record` RPC. Existing deployed clients retain their older
save endpoints, but need the updated app for atomic daily saves and cache fixes.

Production credentials, live PostgREST configuration, production data, device
login/SMS delivery, and live concurrency/load were not exercised. A debug build
without Supabase dart-defines uses demo storage; it is not a production build.
Demo sample storage is not evidence of production tenant isolation. Platform
admins and trusted server credentials retain their intended elevated access.
No claim of exhaustive testing or zero possible future errors is implied.
