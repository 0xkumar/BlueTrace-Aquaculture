# Store entry corrections

Open **Store → Purchase history → Edit**, then choose a saved purchase.
Search and category filters include the separate PL ledger. The editor changes
the existing purchase rather than saving a second purchase. Quantity,
date and permitted price fields can be corrected. Product, category, brand and
package corrections are available while the purchase has no allocated stock.

The current app has no **Remove from Store** action. The editor excludes historical
stock and PL removals, and the removal-editing form branch has been removed.
Historical removal allocations remain in the ledger so purchase corrections still
respect previously consumed stock and preserve accurate costs.

For liquid probiotics and minerals, apply
[the liquid-unit migration](../supabase/migrations/202611050001_store_liquid_purchase_units.sql)
after the Store corrections migration. Liquid purchases and their corrections
retain liters separately from kg products.

Purchases can also be edited directly from **Store → Purchase History → select
a purchase → Edit purchase**. This opens the original purchase-entry form in
its saved category, with the original date, quantity, input unit, product and
package details filled in. **Save changes** updates that receipt and returns to
Purchase History. Price fields follow the existing role permissions, and
quantity-only edits keep the precise saved unit rate.

Apply [the 1.6.52 database update](../release/BlueTrace-1.6.52-store-edits-database-update.sql)
before using live editing. It includes the preceding cycle editing/sharing
update and requires the existing Store database through
`202610300003_store_purchase_input_units.sql`. The bundle can be rerun. An APK
installation does not execute database migrations.

## Quantity and cost rules

- Each purchase must retain enough stock to cover its own pond allocations and
  manual removals. A different purchase of the same product cannot replace that
  obligation. For example, 50 kg purchased and 30 kg used can be corrected to
  30 kg or more; 20 kg is rejected.
- Increasing a purchase adds only the difference to the remaining stock.
  Quantities are converted using the saved package size and rounded to the
  stock ledger's three decimal places. Zero, negative, non-finite, excessive
  precision and oversized quantities are rejected.
- Quantity-only corrections preserve the exact saved unit rate, including
  fractional paise. An owner can also correct the total price after stock has
  been used. That correction reprices the receipt's pond and removal allocations,
  updates recorded feed/treatment costs and carries the correction through
  nursery transfers. Historic pond costs and profit change accordingly.
- Product, category, brand, feed number and package size can be corrected on a
  purchase with no stock allocated to pond use or removals. Its quantity and
  value move from the old product to the corrected product atomically. Other
  purchases of either product retain their identity and allocations. Allocated
  purchases keep their product identity.
- Stock change shows corrected before/added/after values. Later snapshots for
  the same named product and stock unit also shift, including different package
  sizes. Corrections that would make a known historical balance negative are
  rejected. Missing legacy balances remain unknown. When changing a product
  makes its original historic balance impossible to reconstruct, the corrected
  addition quantity is shown with unknown before/after values.
- The stock baseline and remaining value are updated along with the receipt.
  Returned or increased stock restores an archived product's visibility.
- Editing the displayed date does not reorder the original FIFO allocation.

## PL records

PL purchases appear in the main Purchase history ledger and its **PL Purchase**
filter. Opening a PL receipt shows purchased and bonus counts, the invoice price,
transport and landed cost. **Edit purchase** opens the existing PL purchase editor.
Warehouse's PL card opens a popup listing those purchases alongside current stock.
Removals and pond-cycle returns remain stock movements and are excluded from the
purchase list.

Apply [the PL balance value migration](../supabase/migrations/202611070001_store_pl_balance_value.sql)
to expose current carrying value through the live balance API. Supplier prices and
PL value remain visible only to farm owners. An omitted cost is treated as
unavailable, separately from an explicitly saved zero price.

Purchased PL and bonus PL remain separate balances. Corrections cannot make
either component, the total stock, or its carrying value negative at any saved
point. A later addition cannot fund earlier stock use. Quantity-only
corrections preserve landed cost per PL, including transport and bonus PL.
Explicit purchase-price corrections replay the weighted carrying cost through
later removals, pond stocking and cycle returns, updating linked pond expenses
and nursery shares. Historical removals remain in that costing calculation.

PL entries created by pond stocking or cycle corrections are edited through
the pond's **Edit Cycle** workflow. Stocking removals are excluded from the Store
purchase editor so the cycle and its Store cost cannot diverge.

## Access and simultaneous edits

Farm owners can edit purchases. Store write managers can
correct their own additions and cannot see or set supplier prices. Existing
farm membership and permissions are checked again when saving.

Every saved entry has a revision. An outdated screen cannot overwrite a newer
correction; **Reload saved entries** refreshes stock and history before retrying.
Repeated submission of the same request applies once. Changing a submission
uses a new request. A private database audit preserves the pre-edit record and
original purchase/removal request payloads remain intact for creation retries.

## History layout and filtering

Purchase History defaults to **All** and offers **1 Month**, **3 Months**,
**6 Months**, and **Custom Date**. Month presets use calendar-month cutoffs from
the India farm day, clamping dates at month ends. Custom Date includes its
selected day and every later entry. Unknown legacy dates remain visible in All
and are excluded while a date filter is active. Search and category filters
continue to apply together with the date filter.

Store pond usage and Pond History have slightly smaller date headings and an
additional 20 logical pixels between tables, approximately the requested 0.5 cm.

## Verification

`flutter analyze` and `flutter test` validate the app. Focused suites include
`store_edit_repository_test.dart`, `store_edit_screen_test.dart`,
`purchase_history_period_test.dart`, `purchase_history_page_test.dart`, and
`pond_history_table_spacing_test.dart`.

Run `bash scripts/test-store-entry-edits.sh` for a fresh isolated PostGIS install,
repeat migration/release-bundle application, stock conservation, access tests,
and concurrent edit/feed/removal races. `bash scripts/test-pond-database.sh`
includes the Store corrections after the existing database regressions. Neither
script connects to the production database.
