# Nursery transfer integrity

BlueTrace 1.8.15 requires `supabase/migrations/202612130001_nursery_transfer_integrity.sql`
followed by `supabase/migrations/202612130002_nursery_calculation_consistency.sql`.
Apply them after existing migrations before distributing the matching mobile
changes. Both upgrades are transactional and safe to reapply. Installing the APK
does not update production SQL.

Existing destination ponds keep their permanent ID, map outline, location pin,
access and organization. Transfers create a separate crop and TRANSFER stocking
record under that pond. Previous crops and preparation records remain attached.
Source batch, crop label, hatchery, biological age and destination tray count are
recorded on the receiving cycle.

Feed inheritance includes the source crop's opening feed balance, subsequent
daily feed and incoming nursery feed once. A nonzero opening balance cannot be
split before its recorded cutoff without daily historical quantities; new
transfers before that cutoff receive an explicit date error. Tomorrow's DOC is
the transfer-day DOC plus one. Original stocked PL remains the denominator for
every transfer, preserving the established allocation policy.

When the percentage rounded to six decimal places is zero, preview and save both
return `Transfer Quantity is Too small`. Exact stock counts determine shares;
additional stored precision preserves valid transfers close to 100 percent.

Other-expense insertions, edits, date/category corrections and deletions
recalculate source allocations and all descendant crops in the same transaction.
A failure anywhere rolls back the original expense change and all shares. Farm
locks serialize these writes with transfers, feed/treatment records and Store
price corrections. Backdated transfers refresh chronological balance snapshots.
The upgrade also recalculates existing feed and monetary shares using saved crop
links. It preserves legacy duplicate pond rows; it does not guess which existing
physical histories should be merged.

Overview, Insights, shared Insights and FCR use opening feed plus daily feed after
the opening cutoff, plus incoming feed, less outgoing feed. The opening input is
retained as history. For example, 50 kg opening feed and a 20% transfer leaves
40 kg in the source and carries 10 kg into the destination. Another 20 kg recorded
after the cutoff makes the source/destination totals 56 kg and 14 kg.

Feed entries, feed-day details, count samples and grouped Store feed usage retain
their crop IDs. A receiving pond reused on the day its previous crop closes can
record the same session/product/date without modifying the closed crop. The
upgrade backfills ownership from canonical history links and preserves receipt
allocations, prices, quantities and record IDs.

After an outgoing shift, feed-based biomass, population, survival and FCR wait for
feed dated strictly after that shift day. A measured shrimp weight remains visible.
Arrival-day feed in a receiving pond remains eligible. Transfers are date-based;
they do not establish the order of feed and shifting within a calendar day.

Each cost/feed bucket rounds cumulative exact shares and subtracts the previously
rounded boundary. This conserves small pools across many destinations: four 20%
transfers from 0.003 kg and ₹0.03 carry 0.002 kg and ₹0.02 in total, leaving 0.001 kg
and ₹0.01 in the source. Every transfer still uses original stocked PL as its
denominator. Preview and saving use the same rule.

The mobile form retains the identity of an uncertain, already-confirmed save and
replays it before fresh availability validation. Its fields stay locked until the
retry resolves the save. Demo transfers preserve pond identity and crop history,
serialize saves, and use a durable journal of final snapshots to recover
interrupted writes. A later crop's prices cannot overwrite an unidentified
historical crop's saved carried costs.

Validation:

- `bash scripts/test-nursery-transfer-integrity.sh`: clean migration chain,
  upgrade repair of existing stale costs and missing feed, reapplication,
  pond/map preservation, feed, crop metadata, expense chains, injected rollback,
  permissions, quantity boundaries and a concurrent expense correction/downstream
  transfer.
- Flutter nursery, expense, preparation, cycle/history and economics regression
  tests, plus `flutter analyze --no-pub`.

The general `scripts/test-pond-database.sh` runner has an existing ordering problem:
it defers Pond Insights/history prerequisites but applies
`202611080003_running_farm_overview.sql` before them. The focused integrity runner
applies all migrations in their normal chronological order.
