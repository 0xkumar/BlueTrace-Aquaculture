# Running cycle editing and viewing access

The running Pond Overview has an owner menu with **Edit Cycle**, **Edit Pond**,
and **Viewing access**. Selected-user sharing is displayed as coming later.

Cycle edits retain existing observations. New check-tray entries use the new
tray count; old entries keep their original count, including when corrected.
Store-backed stocking increases consume only the additional PL. Decreases
return the corresponding purchased/bonus mix and carrying value to Store.
The original Store bill remains unchanged; adjustments are recorded separately
and atomically. A stable request ID prevents retrying a save from moving stock
twice. The farm lock serializes edits with other Store removals and allocations.

The original Store/outside source is retained. Stocking associated with a
confirmed hatchery allocation or nursery transfer has quantity, date and species
restrictions to preserve those commitments. Dates cannot move beyond existing
observations or into a previous crop. Pond area/depth edits use the current unit
conversion rules, so density and volume use the new measurements.

Every crop starts private. **Everyone on BlueTrace** reserves a unique
six-character lowercase alphanumeric ID. It appears beside **Manage this Pond**.
Enter the ID in the Your Ponds search field to see only that shared pond. Shared
pages offer farming records and verified current-crop insights, without edit,
delete or financial actions. Private contact information, notes, geography,
Store inventory, prices, costs and economics are excluded from the server
response through explicit field allowlists. Other cycles and other pond names
remain private, including names connected by nursery transfers.

Shared reads require an active authenticated account. Publication is restricted
to the active farm owner. Base table RLS permissions are unchanged. Guessing
codes is limited to 60 attempts per account per hour, including attempts through
the detail endpoint. Previously resolved IDs support 600 refreshes per hour.
Publication is rechecked on every read. Making a crop private, closing it,
archiving its farm or suspending its owner denies subsequent reads. The shared
page checks access on refresh, every 30 seconds and when the app resumes.
As with any displayed information, revocation cannot retract information a
viewer has already seen or copied.

Apply these migrations after all existing migrations through October 30, 2026,
before distributing the updated mobile app:

1. `supabase/migrations/202610310001_cycle_pond_edits.sql`
2. `supabase/migrations/202610310002_cycle_sharing.sql`

The same two migrations are packaged in
`release/BlueTrace-cycle-editing-and-sharing-database-update.sql` for an
existing deployment that is already current through October 30.

The migrations are safe to replay. They do not publish existing crops. Local
demo mode supports cycle/pond editing; cross-account sharing requires a real
BlueTrace sign-in and the database update.

Validation includes `scripts/test-pond-database.sh`, the cycle editing/sharing
Flutter tests, and Flutter analysis. Database smoke tests exercise two-user
isolation, permission denial, private defaults, exact lookups, financial-field
exclusion, current-crop isolation, revocation and stock/value conservation. Two
independent-session races exercise competing cycle allocations and a cycle
allocation competing with a manual Store removal.
