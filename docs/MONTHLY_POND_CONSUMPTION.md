# Monthly Pond Consumption — BlueTrace 1.8.6

The Store page now reports calendar-month pond expenditure instead of stocking batches. It includes all recorded pond expenses, as requested. The month remains selected when a correction removes its last entry.

## Reporting rules

| Source | Reporting date | Amount counted |
| --- | --- | --- |
| Feed | `feed_date` | Saved Store cost snapshot |
| Application, including preparation | `treatment_date`, or legacy timestamp in the farm timezone | Saved Store amount |
| PL stocking and corrections | Manual expense `expense_date` | Allocation expense, including landed transport; signed corrections retained |
| Separately recorded transportation | Manual expense `expense_date` | Recorded amount |
| Labour, electricity, repairs and other costs | Manual expense `expense_date` | Recorded amount |

The report reads each source record once, grouped by immutable pond ID. It includes closed-cycle and preparation records without joining through cycle date windows. Historical category/name snapshots are retained where available. Stock purchases enter pond expenses when allocated/consumed; purchase invoices are not added again. Nursery cost reallocations are not new spending, so the original expense remains with the pond and month where it occurred. The receiving pond shows its own subsequent dated spending.

A date-only correction changes month membership without recalculating stock or FIFO allocation. The current month is determined by the farm timezone. Month bounds include the first day and exclude the first day of the following month. Amounts are in INR. Unsupported currencies and legacy outside-Store usage remain visible with an unavailable-price warning; they are not silently treated as fully priced zero-cost entries. Negative correction expenses remain signed.

## UI and refresh

There is one month selector with previous/next navigation, a monthly total, pond totals and a dated entry breakdown for each pond. Batch navigation is removed from the Store page. Existing historical batch metadata and backend APIs are retained for compatibility; this update does not delete farm records.

Summary and detail providers share a revision signal. Feed/application and other-expense saves/deletes capture it before awaiting the write, then update it before checking whether the form is still mounted. Stocking, cycle corrections, pond edits, nursery transfers, legacy feed editing and Store repricing refresh monthly data too. Pull-to-refresh on a pond detail refreshes the shared report revision. Financial restrictions show a permission state; a limited-access total is explicitly labelled as permitted ponds.

## Risks and limits

- A historical opening balance without a dated expense cannot honestly be assigned to a month and is excluded. This is recorded monthly spending, rather than a reconstruction of unrecorded historical costs.
- Missing prices make the known amount incomplete. The overview, pond row, category and entry views expose this.
- Existing restrictions on editing closed or transferred history still apply. Reporting does not grant editing rights or relax date validation.
- PL transportation already embedded in the PL allocation is included under PL. A separate transportation expense is a separate recorded cost; duplicate manual entry by a person cannot be identified automatically.
- PL corrections use their saved expense date. Changing cycle metadata alone does not rewrite expense dates.
- This report does not display harvest revenue or batch profit. It displays pond expenditure for the selected month.
- The month list reads dates from permitted history. Detailed descriptions and costs are restricted to the selected month; detail entries are loaded for one pond and rendered lazily.
- This environment has no authorized live database session. SQL deployment and physical Android installation remain untested.

## Deployment

Apply `release/BlueTrace-1.8.6-database-update.sql` to the existing Supabase database before installing the APK. The bundle includes the 1.8.5 nursery repair and the new monthly RPC; it is safe to apply after the 1.8.5 database update. It requires the repository schema through 1.8.4. Installing an APK does not apply SQL. The report gives an explicit update-required error when the RPC is missing.

Use the ARM64 APK for most current phones or the ARMv7 APK for older 32-bit devices. Install over the existing application. Release verification checks package ID, increased version code, matching signing certificate, production backend configuration, unchanged permissions and ZIP/signature integrity.

## Verification

`./scripts/test-monthly-pond-consumption.sh` creates an isolated PostgreSQL container with no exposed ports. It applies all migrations, reapplies the monthly migration, and checks monthly reporting plus nursery usage, preparation, daily expenses, lifecycle protection and farm reset. The monthly SQL test covers month corrections, unchanged stock, deletion, PL/transport, preparation, closed history, month normalization, timezone fallback, missing prices, non-INR entries, financial restrictions and cross-farm/detail isolation. The exact delivered SQL bundle is tested separately.

Flutter regression tests cover summary/detail behavior, empty months, phone/tablet layouts with larger text, date correction/deletion, all expense categories, unknown pricing, permissions, retry, and a save completing after its form closes. Existing feed, application, cycle, Store and nursery tests are included. Two older feed tests were updated to assert the product variant label that the existing dropdown displays; the first failure was reproduced using the exact prior-release form code.

An unchanged `inventory_smoke.sql` fixture calls cycle creation without the previous-feed value now required by the existing schema. It is not included in this update's database suite. Inventory balances and protection remain covered by the nursery and lifecycle tests.
