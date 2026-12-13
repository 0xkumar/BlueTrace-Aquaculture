# Pond History

Home has a Pond History shortcut immediately after Store. It opens every saved
pond, including ponds whose latest crop is closed. Selecting a
pond opens its cycles; selecting a cycle opens its own overview and records.

Displayed cycle numbers restart at 1 in each pond and each stocking calendar
year, ordered by stocking date from earliest to latest. A cycle stocked in
December 2025 and harvested in February 2026 belongs to 2025; its harvest does
not move it into 2026. Numbers are calculated from the complete pond cycle
list before filtering, so selecting a status or year does not renumber them.
The summary below the pond name counts all cycles across all years. The cycle
list displays both the start date and the latest recorded harvest date.
Closing a cycle does not invent a harvest: the closing date remains separate,
and a missing harvest date is shown as not recorded. Partial harvests remain
within their running cycle until the farmer closes it.

Each selected cycle shows stocking details, hatchery, feed, treatment, check
trays, sampling, water, microbiology, harvest, expenses, revenue and nursery
transfers. Completed-cycle views contain recorded facts and costs, rather than
current pond metrics or current market prices. Financial information retains
the pond's existing financial permissions. Unknown prices remain identifiable.

Pond Overview → Pond History and Pond Overview → Pond Economics now load only
the current running crop, using the crop ID and the existing cycle-history RPC.
The direct History entry retains its eight shared record designs without adding
a cycle chooser or Overview tab. All record types, transfers and financial
figures belong to that running crop. When no crop is running, both pages show an
empty state rather than reusing a closed crop. Home → Pond History still permits
explicit selection of historical cycles.

Pond Economics shows only two sections. The top contains Harvest Revenue,
Standing pond value, Total Cycle Expenses and Estimated profit/Loss. The bottom
contains Seed & Transport, Total Feed used, Fed in this pond, Feed Carried in,
Feed shifted out, Total feed cost, Application Expenses, Other recorded
Expenses and Total pond Expenses. Both expense totals equal seed/transport,
feed, applications and other recorded expenses for this crop. No automatic miscellaneous allowance is added anywhere: the shared economics
calculator, expense repository and legacy reports all use recorded costs only.

Store-only costs and financial access permissions remain enforced. Unpriced
current usage is excluded from known costs and prevents a definitive profit.
A concise note under the expense total identifies partial costs or missing sale
prices. Old-cycle usage cannot trigger these completeness checks. The old
missing-cost and feed-coverage banners, harvest detail tables, valuation detail
card and transfer adjustment card are removed from this compact screen.

Standing value keeps the three-calendar-day feed trend. It ends today when a
feed or fasting record exists today; otherwise it ends yesterday, so an
unfinished day is not reported as missed feed. A saved fasting day is zero and
takes precedence over yesterday fallback. Crop feed quantities and transfer
allocations come only from the running crop. Current reference prices and the
approved feed rate are fetched separately, without pond-wide cost queries.

These changes require APK 1.6.25, with no additional SQL beyond the previously
applied Store and Pond Insights update. Pond Insights and its FCR completeness
checks are unchanged.

The Home Pond History browser shares the Your Ponds layout, including its pale
header, compact search field, borderless dropdown, result count and pond/block
cards. History pond cards are compact bordered boxes, stacked vertically like
the block boxes. Each shows only the pond name, its block name when assigned,
and Running or Ready. Tapping the box opens that pond's cycles. Its dropdown
contains exactly All, Blocks, Running and Ready. Blocks use
the signed-in account's existing organization; opening one shows only its member
ponds, with searchable, swipeable All/Running/Ready tabs. Pond cards open cycle
history. Returning from a block or cycle preserves the parent search and filter.
The History filter is remembered per account on this device across page visits
and app restarts until manually changed. It does not change the saved Your Ponds
filter, and tabs inside a block do not overwrite it. Farm headings
are hidden, as on Your Ponds. Running ponds precede ready ponds, preserving order
within each status. The cycle list uses the same pale header and a single
stocking-year dropdown on the left, with All years selected initially. Running
and closed cycles are included together for the selected year. Year options
appear only when tapped. The pond name is on the left and the total
number of cycles across all years is on the far right of the same row. Running
and closed subtotals are omitted from this header. Dates, missing-harvest labels,
stocked PL and saved batch months are preserved. Large text wraps rather than
overflowing. The compact pond boxes ship in APK 1.6.90 and require no new SQL.
Remembered History filters and the simplified cycle controls ship in 1.6.91.
The cycle-status filter is removed in 1.6.92; All years takes its place.

The cycle list and selected-cycle heading use the same annual numbering helper.
Selected history reads only the existing authorized cycle metadata for labels;
records, costs and quantities still come from the exact selected crop. If label
metadata is unavailable, the heading identifies the crop by stocking date and
still shows its records. Lifetime database cycle numbers and crop IDs remain
unchanged for relationships and legacy first-cycle handling. The UI uses existing
Flutter widgets and providers with no new assets or dependencies. This update
requires APK 1.6.28 and no SQL changes.

The live history service validates the pond and cycle together. Legacy records
without a cycle identifier are bound to their original cycle during migration;
subsequent cycles do not replace that association. Existing observations and
purchase cost snapshots remain in place. New local demo crops also receive
permanent internal cycle numbers when saved; displayed annual numbers are
computed separately.

Your Ponds uses compact cards with All ponds, Blocks, Running, Ready and Starred
filters. A stocked open crop, including DOC 0, is Running. Every other saved pond
is Ready, including a pond with a closed previous crop. Therefore All equals
Running plus Ready. Counts are calculated from actual ponds. Ready cards can
start another cycle, and Cycle History remains accessible.

The Start Cycle pond chooser uses the approved small outlined cards. The form's
existing focus fix is retained so picker selections do not return to completed
numeric fields.

The 1.6.0 SQL package includes the pending Start Cycle and PL landed-cost
updates after the last confirmed 1.5.97 baseline. Run the complete release SQL
file before installing the matching APK. The APK does not apply migrations.
No live database changes are performed during local validation or packaging.


Harvest corrections (1.6.30)

Harvest and Partial allows one saved manual harvest per pond per calendar day,
regardless of partial/full type. Opening a saved date offers Edit harvest and
confirmed Delete harvest. A date correction to an occupied day is rejected;
adding a replacement after deletion uses a new identity. Database checks hold a
pond lock, protecting simultaneous saves and direct inserts from older APKs.
Existing duplicate records are retained and remain individually accessible for
correction/deletion; the upgrade does not discard historical receipts.

The save/delete RPCs enforce current active cycle ownership, write permissions,
exact record IDs and expected revisions. Stale edits cannot restore a deleted
harvest. Revenue is recomputed from the saved weight and unit price with exact
currency rounding. Quantity edits retain hidden or historically unknown prices;
they never replace an unknown price with an invented amount. Full harvest entry
does not implicitly close the cycle. Buyer-deal finalizations keep their existing
separate workflow and same-date reconciliation policy.

Successful changes refresh the record calendar, history, cycle/pond totals,
Pond Economics and Store usage summaries. Harvest weight, latest harvest date,
recorded revenue, recorded profit/loss, final-cycle FCR and harvested shrimp
counts derive from remaining records. Removing the final manual receipt clears
its weight/date/revenue rather than retaining stale totals. Feed purchases,
consumption and samples remain intact. Live Pond Insights retains the approved
feed/sample based biomass, survival, FCR and growth rules; it does not infer an
extra population deduction from a corrected manual harvest.

Apply `release/BlueTrace-1.6.30-observation-controls-database-update.sql` before
installing 1.6.30. This single repeatable SQL package includes the pending 1.6.29
sampling/tray update and the harvest controls. It is incremental to the already
applied Store and Pond Insights database update.


Water and Microbiology report controls (1.6.31)

Each pond accepts one Water report and one Microbiology report per farm day.
Saved reports expose Edit and confirmed Delete. Changing a report to an occupied
date is rejected without changing either record. A backdated Save reloads the
report already saved for today, if one exists. After deletion a new report may
be recorded for that date. Historical duplicate reports are retained and can
be selected individually for correction or deletion; the upgrade does not
silently merge or remove them.

Database checks also cover direct inserts from older APKs and simultaneous
saves. Corrections use exact record revisions and the active crop. The Water
panel updates its visible chemistry readings while retaining saved contextual
values that are not shown in Add Water Report. Microbiology edits recompute the
colony total from yellow and green counts while retaining older plate counts
and notes that the current form does not show. Deletions remove the selected
row from current cycle history and record calendars. Feed, samples and harvests
remain intact. Revision checks prevent stale edits from overwriting corrections
or restoring deleted rows.

Apply `release/BlueTrace-1.6.31-observation-controls-database-update.sql`
before installing APK 1.6.31. This single repeatable package includes pending
sampling/tray, harvest, Water and Microbiology controls and follows the
previously applied Store and Pond Insights database update.
