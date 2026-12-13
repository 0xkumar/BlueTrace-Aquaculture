# Farm Store

The current PL Purchase behavior and the single SQL update from the confirmed
1.5.97 database baseline are documented in
[BlueTrace 1.5.99 release notes](../release/BlueTrace-1.5.99-release-notes.md).
PL cost includes transportation and is shared across purchased plus bonus PL.
Store-backed pond stocking transfers that saved cost into one PL expense.
Other inventory categories retain their existing FIFO costing.

Feed and treatment costs now count only when the activity uses **From Store: Yes**. **No** keeps the product, date and quantity, with an unknown cost excluded from money totals, even if an older record contains a catalog or manually entered price. Historical raw snapshots remain stored for audit. Store purchase prices and quantities determine the cost when consumed; adding unused stock alone does not add a pond expense. PL, transportation and other manually recorded expenses retain their existing accounting.

Apply the [Store-only economics SQL update](../release/BlueTrace-store-only-economics-database-update.sql) after database updates through 1.6.16 before using this costing policy. It includes `202610270001_store_only_economics.sql` and `202610270002_store_only_nursery_costs.sql`. Pond history and Store reports retain outside quantities, mark their costs as Unpriced and keep financial completeness false while those costs are unknown. Feed totals and biological calculations continue to include all recorded feed quantities.

Nursery destinations also retain an unpriced status when their source used outside feed/treatment or had unknown opening feed costs through the shifting date. This follows the transfer chain; later source activities do not make an earlier destination incomplete. Known Store money still transfers proportionally, and these flags do not change feed kilograms or recorded financial amounts.

Store is available from the farmer Home shortcuts and Quick Input menu. It now opens to the Unified Overview with batch economics, current warehouse stock, and direct pond consumption records. Warehouse retains category filters, search, package counts, purchase totals, and the earlier detailed stock tables under Full stock breakdown. Its small Stock history link shows the actor, date, and before/added/after quantities for each addition. See [Unified Store and stock history](STORE_OVERVIEW_AND_HISTORY.md) for the 1.5.66 update and required database migration.

Feed purchases accept bags or kilograms, bag weights 10/15/20/25 kg, and a price per bag. The reference-style Manage Item purchase form puts quantity and unit side by side, requires an explicit feed number and bag weight, and calculates kilograms, bag equivalents, purchase cost, and cost per kg. Probiotics and Minerals require each package's weight in kilograms. Other products use their chosen quantity unit and total purchase price. Package equivalents can be fractional.

Feed has initially unselected Stock Yes/No radio buttons above Feed Product. The searchable product sheet uses regular text and shows inventory names such as Avanti Feed 2 without weight or kg suffixes. Yes lists that farm's available inventory feeds as brand plus feed size and uses the purchase lots' costs automatically. No lists active admin feeds and ends with Enter manually, which asks only for Feed Name and Total Feed. A new manual feed has an unknown cost; existing recorded prices are retained when correcting the same manual activity. New feed entries use the daily total in kg; saved days retain their optional session editor and daily balance. Treatment keeps its From Store Yes/No selector and uses the inventory product's displayed base unit (kg for packaged products). There is no application recorder on the Store screen.

## Persistence and costing

Apply `supabase/migrations/202610070002_farm_inventory.sql` after all earlier repository migrations, including the separate pond/cycle migration. Apply the inventory migration once; it is transactional. The APK does not install database migrations.

The live client uses these owner/member-authorized RPCs:

- `add_inventory_purchase`: owner-only, request UUID prevents duplicate receipts.
- `get_inventory_stock`: members can read quantities; purchase prices are excluded.
- `save_inventory_feed_record`: saves the daily record, lot allocations, and cost together.
- `save_inventory_treatment`: saves a treatment and its allocations together; the activity UUID deduplicates retries.
- `get_inventory_pond_usage` and `get_inventory_crop_usage`: respect each pond's financial access.
- `save_named_feed_record` (migration `202610080002_simple_manual_feed.sql`): saves Feed Name and quantity without a required price, preserves old recorded prices on same-activity corrections, and atomically returns prior inventory. New costs remain unknown and appear as Unpriced.
- `save_manual_feed_record` (migration `202610080001_manual_feed_record.sql`): validates pond write access, snapshots the farmer-entered price, and atomically returns any prior inventory allocation when changing the day's feed to a manual product. Manual products stay outside the active admin catalog; global admin prices remain unchanged.

Receipts belong to a farm, independently of its crop cycles. FIFO allocation locks stock before deducting and rejects quantities above availability. Each allocation retains the receipt's unit cost, and each saved feed/treatment retains its final cost. Later receipts never reprice earlier activity.

For the same inventory feed day, recording its session breakdown consumes no additional stock. Increasing the total allocates only the increase; decreasing it releases the latest allocations and retains the cost of the stock still consumed. Switching product or choosing No returns the prior allocation before saving the replacement, in the same transaction. An invalid replacement rolls the whole transaction back.

Inventory feed is corrected in Quick Input. Database guards prevent the older individual-session editor from changing or deleting an inventory row without reconciling stock. Existing external feed sessions continue to use the existing editor. Treatment inventory records are immutable through direct REST updates.

The pond usage report includes all feed/treatment quantities within each culture's dates, but only Store-sourced activity costs contribute to money totals. The All view shows recorded pond expenses and per-product totals. Category views use seven-day blocks starting on the pond's stocking date, with one row per date and weekly totals. DOC follows culture origin for nursery-shifted ponds. Outside activities and other unpriced activities are marked Unpriced and excluded from money totals.

The demo build uses the same purchase/usage behavior in SharedPreferences and serializes stock mutations. Live builds use only Supabase inventory persistence.

## Verification

`flutter test test/inventory_test.dart` covers receipt retries, FIFO costing, feed corrections, overselling, package conversion, treatment retries, backend parameters, phone layouts, and the integrated Yes selectors. `scripts/test-pond-database.sh` applies the complete migration chain in isolated PostGIS and runs `supabase/tests/inventory_smoke.sql` with the existing regression checks. The inventory SQL test also checks current-crop costs, subsequent-cycle reuse, switching to external feed, and cross-farm isolation.

## Manage Item: purchases and farm stock removals (1.5.60)

The stock screen's action is **Manage Item**. Its form has **Add Item To Store** and **Remove Item From Store** radio choices, and the bottom action switches between **Add To Store** and **Remove From Store**. Add mode retains the existing purchase form and calculations.

Removal only offers categories and products with positive remaining stock. Feed brand, feed number and bag weight choices come from actual inventory, including previously purchased local brands. Other categories select an existing product and package variant. Quantities can use the product's base unit or its saved package unit; weight and price cannot be edited during removal. The form displays available stock and validates the limit. The server independently checks the current quantity under a product lock, so concurrent feed, treatment and removal saves cannot oversell.

`202610080003_manage_inventory_stock.sql` adds the owner-only `remove_inventory_stock` RPC and private removal/receipt allocation ledgers. A request UUID deduplicates retries and rejects altered retry payloads. Removal uses FIFO receipt allocations at their original costs. It reduces receipt `remaining` without changing purchased quantities, past pond usage or culture input costs. Correcting a pond activity returns only that activity's own receipt allocation. Removal is a farm adjustment, not a pond activity. It does not delete products or purchase history.

Run the new migration once in the same Supabase project's SQL Editor. It is transactional and safe to rerun. The app shows a backend update message if the RPC is missing. The APK does not apply SQL automatically.

Regression coverage includes bag, packet and liquid conversions; exact availability limits; missing products, invalid units and quantity precision; empty stock; changed and repeated requests; concurrent demo feed/removal saves; FIFO costs; preserved purchased totals and pond history; and authorization/ledger access across farms. The SQL suite reruns the migration to check idempotence.


## Store naming and table presentation (1.5.61)

All visible Inventory labels are now Store, including Home, Quick Input, page titles, treatment source controls, usage details, help and errors. Backend error text containing the old term is translated before it appears on Store-related forms. Technical identifiers, routes and backend tables retain their existing names for compatibility.

Manage Item uses Add Item To Store and Remove Item From Store radio choices. The bottom actions read Add To Store and Remove From Store. The longer choices are stacked vertically to stay readable at narrow phone widths. Feed tables omit bag weight, kg columns, purchased captions and the extra footer. Product tables place kilograms above package equivalents, such as 100 kg with (25 packets), for Total and Remaining separately.

This release adds no SQL migration. Existing purchases, stock removal limits, deductions and pond cost history retain their earlier behavior. The 1.5.60 stock removal SQL is still required if it has not already been applied.

## Restock totals, FIFO supplier returns and culture reports (1.5.62)

Apply `release/BlueTrace-1.5.62-database-update.sql` once in SQL Editor before using this APK. The transactional bundle includes the repeat-safe manual feed and stock removal repairs, plus `202610090001_store_restock_and_usage.sql`. It has been tested twice in an isolated database; it has not been applied to the live project by the build. The existing farm inventory schema is a prerequisite.

The new migration initializes existing displayed Totals to current Remaining, once. On every new receipt, it snapshots Remaining including the new purchase as Total. If Total used to be 100 bags and Remaining is 5, adding 50 bags shows Total 55 and Remaining 55. Subsequent usage or supplier returns reduce only Remaining until the next restock. This applies to every category. Package variants grouped under the same product name receive their own updated baselines together. A purchase retry cannot reset those baselines. If a pond correction restores stock above its baseline, Total is raised to Remaining so the display stays consistent.

Original receipt quantities, prices and allocations are unchanged. Lifetime quantities remain available as `purchased_total` for audit, separate from the displayed Total. Unused farm stock continues across culture cycles. FIFO uses receipt time followed by a stable insertion sequence, including when purchase timestamps tie. Pond usage and supplier returns both take the oldest available receipt first. For 50 kg left at ₹96/kg followed by new stock at ₹105/kg, the next 100 kg costs ₹10,050. Returning unused stock to the supplier uses the same FIFO rule and keeps all pond activity costs unchanged. A pond activity correction still releases that activity's own latest allocations.

`get_store_crop_report` checks pond financial access and returns culture-specific feed/treatment snapshots, recorded PL, transportation and other expenses, and signed nursery cost transfers. Closed cultures retain their own costs after a new culture starts. The All page shows Total Pond Expense, the category cost breakdown and separate per-product totals for each used category. All economics and expense reports use recorded costs only; no automatic miscellaneous allowance is added. Nursery treatment transfers appear as a separate adjustment when their original category shares are unavailable. External treatments without a saved category appear under Other. Unknown prices are explicitly shown as Unpriced rather than invented or replaced with a later purchase price.

The report's category chips are All, Feed, Probiotics, Minerals, Chemicals, Supplements and Other. Weekly tables have exactly seven daily rows for each week containing usage, starting from this pond's stocking date. Each row shows month/day and DOC, product names, quantities and recorded cost. Multiple feed sizes for one brand on the same day combine as `Avanthi (1 + 2)` while the All page keeps those sizes separate. Different units stay separate instead of adding kilograms to litres. DOC follows the biological culture origin for nursery shifts while the first weekly block starts when this pond was stocked.

Verification includes all 462 Flutter tests, phone renders of All, per-product summaries and weekly feed/probiotic tables, the exact release SQL bundle applied twice, closed-culture and cross-farm financial checks, FIFO price changes and supplier returns, restock totals for every category, and an independent database-session race between feeding and stock removal. Only one racing save can consume the last available stock.

## Monthly batch usage

Store → Pond usage now lists batches such as **May 2026**, rather than individual pond names. Membership uses each cycle's selected `batch_month`, scoped to the selected farm. Actual stocking dates and activity dates do not determine membership. A cycle stocked in March can therefore join a selected February batch; reports include the cycle's full life, even across several months. Different years remain separate. Restarting a pond does not move its previous cycle's records.

Opening a batch shows two swipeable tabs using the existing Store styling:

- **Batch economics**: recorded expense, harvest revenue and profit/loss for each cycle, plus batch totals. The table scrolls horizontally on phones. Running-cycle results exclude the estimated value of remaining shrimp. No automatic miscellaneous allowance is added.
- **Pond cycles**: each member cycle's pond name, actual stocking date, running/closed state and recorded expenses. Selecting a cycle opens the existing All/category/product and daily/weekly usage detail screen for that exact cycle.

Apply `supabase/migrations/202610090002_store_batch_usage.sql` after `202610090001_store_restock_and_usage.sql` before running the updated live app. The migration is transactional and repeat-safe. It adds the farm-scoped `get_store_batch_usage` RPC, which uses the same recorded-cost calculation as `get_store_crop_report`, including setup/manual expenses and signed nursery allocations. Nursery destination cycles inherit their source cycle's selected month; existing unlabeled nursery transfers inherit their recorded source batch too. Historical cycles with no known batch remain accessible under **Batch not set**, without guessing a farmer's choice from stocking dates. The client reports a required backend update if the RPC is unavailable. This repository change does not apply SQL to the live project.

Revenue includes Quick Input harvests belonging to the cycle and completed buyer harvests within its culture dates. To match existing pond-history accounting, buyer harvests on dates already recorded in Quick Input are excluded and flagged for review; distinct harvests on the same date must be reconciled by the farmer. Unknown activity/harvest prices are flagged and excluded from known-amount totals. Failed/closed cycles remain included, retaining expenses even when revenue is zero. Financial permissions restrict both cycle details and batch totals to visible cycles.

Start Cycle still requires an explicit batch-month selection. The client prevents saving without it, and `create_pond_cycle` independently rejects a missing or invalid month. The month/year is saved on the crop itself, allowing the same pond to appear as separate cycles in different batches.

`store_batch_usage_test.dart` covers grouping, cross-month stocking, different years, legacy records, historical expenses/revenue, farm isolation, the backend-update message, and navigation through both tabs to the correct old/new cycle details on 360/390-pixel phones. `pond_cycle_creation_test.dart` checks mandatory month selection. `store_batch_usage_smoke.sql` verifies the 10-original/5-replacement scenario, missing prices, failed-cycle losses, buyer-harvest overlap, nursery cost cancellation, and scoped financial access. The database runner applies the new migration twice.
