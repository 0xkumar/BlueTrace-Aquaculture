# Feed Save button and simple manual entry

Version 1.5.58 read `unit_price_snapshot` and `cost_snapshot` directly from
`pond_feed_entries`. The schema intentionally grants authenticated accounts
only operational columns; financial reads go through authorized RPCs. The read
therefore failed with 42501, leaving the day unloaded. The form also required
an initialized saved day before enabling Save, so completing every field did
not enable the button.

Version 1.5.59 removes financial columns from the feed-day query. It computes
Save readiness from Stock, product or manual name, valid total and sessions,
and notes. Input changes immediately update readiness. A failed initial read
can be retried by Save, with unseen existing records restored for explicit
editing before any write. Farmer financial access has not been expanded.

For simplified manual entry, apply `202610080002_simple_manual_feed.sql` after
the earlier inventory and manual-feed migrations. It creates the secured
`save_named_feed_record` RPC and permits an unknown feed price. Only Feed Name
and Total Feed are requested. New manual costs stay null, and usage displays
Unpriced rather than an invented zero. Corrections to an existing priced manual
activity retain its recorded price. The older manual RPC remains compatible.

The ordinary Feed Save fix is an APK change and does not require SQL. The new
name-only manual save requires this SQL update. Installing an APK does not
apply database migrations.

Tests include the exact operational SELECT under authenticated permissions,
a denied raw financial SELECT, manual creation/correction/retry, stock return,
unchanged historical price, unpriced new days, and cross-farm authorization.
