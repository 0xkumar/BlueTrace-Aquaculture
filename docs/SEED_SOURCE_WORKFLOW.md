# Farmer seed sources — v1.3

## Chosen implementation

One farmer account, optional hatchery purchases, and one authoritative stocking entry per pond crop.
A purchase request is a
confirmation of PL **actually collected**, not a reservation or payment receipt.
For a purchase collected in multiple trips/batches, record each collection separately.

### Listed hatchery

1. Create a mapped pond with just its name and selected farm. Seed quantities are not required.
2. Home → My PL purchases → Record PL purchase (or Marketplace → hatchery → Record purchase).
3. Tap Select hatchery. Search names/towns and select a database-backed listing.
4. Hatchery ID, name, location and phone are reused; a sole farm is selected automatically.
   Species is suggested when only one species is listed as available, but remains reviewable.
5. Enter the actual purchased PL, bonus PL and agreed price once. Select the pricing unit.
   Collection date defaults to today; batch/lot is optional. Amount excludes free bonus.
6. The hatchery sees the farmer/farm, quantities and price and accepts or declines with a reason.
   A declined request can be followed by a new corrected request; accepted purchases are not silently editable.
7. Stock my ponds → select pond and confirmed purchase. A sole available purchase is selected automatically.
   Enter only the **total PL actually released**; purchased/bonus split is calculated proportionally
   against the remaining balances, displayed for review, then saved with the actual stocking date.
8. Repeat for the other ponds. Purchase detail shows the remaining balance and every destination.
   Once saved, use **Correct stocking** only during the next 48 hours. The original
   purchase, supplier and species remain fixed; only quantity and date may be corrected.

### Other suppliers / records-only

Pond → Seed sources → Record stocking → Other supplier. Supplier name is optional.
Enter original stocking date, species and quantities. This does not need a marketplace purchase
or hatchery approval. Daily feed/application records remain available with either source and even
before stocking details are added. Never represent incomplete stocking data as verified provenance.

## Data and safety

- `seed_agreements` now includes farm ID, server-filled farmer/farm names, request key and response note.
- `pond_crop_cycles` records the initial/current crop independently from the physical pond.
- `pond_seed_stockings` records the one purchase/source → pond/crop, purchased/bonus PL, date and actor.
- `PARTNER` means the **purchase** was hatchery-confirmed. It does not prove physical release or insurance coverage.
- `EXTERNAL` is farmer-recorded. Older totals become `LEGACY`, explicitly source-unverified.
- Both purchased and bonus limits are checked on the server, not just the form.
- Pond and agreement row locks serialize competing stock mutations; stable request UUIDs make retries idempotent.
- Different payloads cannot reuse a request key. Accepted/declined requests cannot be reversed by another response.
- Only the owning farmer can request/stock, and only the relevant verified hatchery can respond.
- A pond crop can receive only one stocking record. The correction RPC permits an
  audited quantity/date correction for 48 hours; clients never directly edit source records.
- Pond stock totals are updated by the stocking RPC; clients cannot edit them independently.
- Hatcheries see their own purchase destinations, not unrelated external suppliers or full private pond records.
- Existing ambiguous allocations are preserved and blocked from further automated allocation until reconciled.
- The first stocked source determines crop species; incompatible species and dates are rejected.
- Snapshot names preserve context; real IDs establish identity, not typed supplier names.

## Admin

Admin Console → PL Traceability (`/seed-traceability`) shows farmer, farm, pond, supplier,
purchase ID, batch, crop ID, quantities and source status. It currently shows the latest 250
entries; search/CSV export operate on that displayed set. The normal server-side admin guard
and database RLS apply. A mobile browser's local demo records are not mirrored into the admin demo.

## Explicit limits

The farmer home promotes the 40-day seed guarantee for eligible verified-hatchery
PL and links farmers to their purchase records. Purchase confirmation and source
traceability do not automatically approve a replacement claim. In-app claim
intake, evidence review, approval and replacement issuance are not implemented in
this release and must be handled by BlueTrace operations. Before automating them,
define qualifying evidence, bonus eligibility, partial/mixed-source losses,
approver/supplier responsibilities and whether replacements receive new coverage.

Multiple sources in one pond crop are intentionally not supported. This keeps the
stocked total tied to one accountable purchase/source. A correction retains that
source and is blocked after 48 hours. Crop-close/restart workflows are not introduced in this release.
The crop table establishes current-crop identity but existing daily records remain pond-based.
Do not reuse a pond for a new crop through ad-hoc SQL edits; implement the audited crop lifecycle first.

Live purchase/stock actions require a connection. They are not added to the daily-feed offline queue.
Demo mode stores sample purchases and source records locally and explicitly labels hatchery-response
simulation. It is not proof of a live multi-account Supabase transaction.

## Deployment

Apply `supabase/migrations/202609180001_seed_sources.sql` and
`supabase/migrations/202609200001_single_stocking_correction.sql` **after** the initial and boundary migrations
in a staging Supabase project, verify actual farmer/hatchery/admin accounts, and then release together
with mobile v1.5.2+11 or later. Existing old allocation endpoints intentionally reject new allocations; old
clients should be upgraded. Back up production and reconcile legacy source data before rollout.

The provided debug APK/browser build uses demo storage unless built with valid `SUPABASE_URL`
and `SUPABASE_PUBLISHABLE_KEY` defines. Do not distribute it as a configured live production release.

## Verification

Final checks on this release: `flutter analyze` clean; all **33 Flutter tests** passed;
all **105 database assertions** passed; root repository/domain checks and admin tests/TypeScript
checks passed. Both release web and debug Android builds completed.

The current mobile flow records one source for each pond crop. It shows the farmer the pond name,
total stocking, hatchery/supplier and stocking date, with a green verification mark for a confirmed
hatchery purchase. It does not expose purchased/bonus accounting splits on that pond summary.

- Flutter repository/domain tests: purchase persistence, idempotency, decline, stale balances,
  exact proportional split, one stocking per pond, 48-hour correction and cross-pond purchase caps.
- Widget tests: no PL typing during pond creation, searchable hatchery picker on a 360px phone,
  automatic purchase details and editable allocation quantity.
- pgTAP `supabase/tests/seed_sources.sql`: 43 assertions against real isolated PostgreSQL/PostGIS;
  full migration suite totals 105 assertions. Covers authorization, source visibility,
  separate purchased/bonus caps, immutable records, legacy endpoint protection and audit events.
- The standalone auth/storage fixture in `tests/database/bootstrap.sql` is for tests only;
  do not apply it to Supabase.
