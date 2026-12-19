# Multiple farms

One farmer account can create and switch between independent farms. Profile → Farm Settings contains **Switch Farm**, **Create Farm**, **Join a farm**, **Team & permissions**, and the owner's **Reset farm data** action. New farms start empty. Switching saves the selection for that account on that device and clears unfinished forms; queued operations retain their original pond/farm IDs.

Each farm keeps its own ponds, cycles, Store inventory and purchases, operational records, reports, custom name suggestions, blocks, invitations and team. A person can have a different role and pond permission in each farm, with a separate invitation required for each membership. Team owners can invite managers/workers with view-only or write access, choose all or selected ponds, and remove a member from that farm. Existing verified-phone invitation requirements remain in effect.

Account identity, public community content, published platform catalogs, reference prices and explicitly bookmarked shared-cycle links remain account/platform features. A farm's operational data is never copied when another farm is created.

## Implementation

- `activeFarmProvider` restores and validates an account-specific farm choice. Selection writes are serialized; delayed older switches cannot overwrite newer selections.
- Repository providers capture the selected farm future. Pond/Store/seed/report queries use its ID. A pending operation retains its original scope.
- Farm pages are rebuilt for an account/farm change. Direct pond links verify the selected farm before mounting record screens.
- Farm listings include owned farms and active memberships. Owner controls use the selected farm's owner status, rather than interpreting every accessible farm as owned.
- New report, overview and organization RPCs take a farm ID. Reports validate membership and accessible cycles. Team functions validate the target farm independently of app controls.
- Custom feed definitions are readable through farms that use them; platform definitions remain shared.
- The migration assigns legacy empty blocks to their previous default farm and splits any mixed-farm block without losing pond memberships. Block names can repeat across farms.
- Reset removes only the target farm. Local selection recovery follows its replacement only if the saved selection still points to a retired farm. A later explicit switch is preserved.

## Database installation

Apply all earlier migrations first, including the nursery integrity/calculation updates required by the existing app. Then apply these in order:

1. `supabase/migrations/202612140001_clean_farm_reset.sql`
2. `supabase/migrations/202612140002_multiple_farms.sql`

The release's `BlueTrace-1.8.20-database-update.sql` combines these two files in that order. Both updates have been checked for safe reapplication in an isolated database. The APK does not apply SQL. No live database was changed by this implementation.

For the existing test-build custom-name cleanup decision and catalog provenance limits, see `docs/CLEAN_FARM_RESET.md`.

## Validation

`bash scripts/test-clean-farm-reset.sh` uses an isolated PostGIS container. It covers migration/reapplication, old block upgrades, idempotent creation, membership/role isolation, same-user different roles, selected-pond permissions, hidden foreign feed definitions, report/overview access, independent removal/reset, existing reset/pond/nursery regressions and concurrent save/reset behavior.

Flutter tests cover switching, persistence/restart, separate record queries, empty new farms, old-response ordering, retired IDs, owner/member Settings actions, creation, direct-link isolation, reset selection and responsive Settings layouts. Captures are in `preview/multiple-farms`.

The full project test run and focused reruns are retained under `release/BlueTrace-1.8.20-*.log`. The release verification report records the exact passing/failing counts; the full suite is not claimed to be entirely green. No Android device was connected, so an installed-device test has not been performed.
