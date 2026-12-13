# Count sampling protocol

The count schedule starts after PL stocking. Stocking day is DOC 0. The optional-count boundary was confirmed through DOC 45 on 23 October 2026; see [Pond insights protocol](POND_INSIGHTS_PROTOCOL.md) for the calculations.

| Crop stage | Farmer UI | Attention warning |
|---|---|---|
| Pond created, not stocked | Ready for stocking | No |
| DOC 0–25 | Density/DOC weight and 95%-assumed biomass | No count required |
| DOC 26–30 | Density/DOC weight; yesterday's feed determines biomass and survival | No count required |
| DOC 31–45 | Count optional; modeled or sampled weight with yesterday's feed | Provided stale estimates show an update reminder |
| DOC 46+ without a count | Count missing | Yes |
| DOC 46+ with a count older than the configured freshness limit | Count due | Yes |
| Fresh count | Data current | No |

The freshness limit is five days. From DOC 46, count is mandatory. A missing count in the optional stage can still use modeled weight and actual feed. Once a supplied count becomes older than five days, Pond insights identifies its retained values and asks for an update, including voluntary samples. The pond-list schedule still treats DOC 31–45 as optional.

Age alone does not erase a valid matching estimate. Biomass, survival and FCR retain their original calculation dates; FCR stays frozen until count is updated while Total Feed continues to update. Retention must match the current crop, count revision and transfer-adjusted available stock.

This protocol is centralized in `PondCountProtocol` for mobile pond cards and screens.
The `recalculate-pond-metrics` endpoint delegates the calculations to the authorized database RPC, including count-free early estimates.

Boundary tests cover stocking day 0, DOC 25/26, DOC 30/31, DOC 45/46 and count age 5/6. Pond insights shows **Update Count For Accurate values** when a required count is missing or a count-based estimate is stale. Nursery destinations preserve the original DOC while using their own population, area and records.


Add Sampling supports editing, cancelling an edit and deleting the selected
saved observation, with confirmation. Save/delete RPCs validate the pond,
current crop, observation ID and revision. One observation per pond/day is
retained; changing an observation's date cannot silently overwrite another.
Deleted IDs cannot be restored by stale editors, and retries of committed
writes are safe. Older local observations receive persistent IDs/revisions
before they become editable. A fresh observation may be added after deletion.

Sampling changes invalidate prior biological/growth estimates before the
current protocol recalculates from retained observations. Historical snapshots
are preserved with an invalidation marker; a removed count's snapshot reference
is detached while its identity remains in the audit payload. These snapshots
cannot supply current Pond Insights or financial valuation. Count revisions use
monotonic timestamps, including repeated writes in one transaction.

Weekly growth uses the latest two remaining samples on different dates. Editing
or deleting an earlier sample therefore changes the interval too; fewer than
two samples means no growth figure. Deleting the latest sample falls back to
the latest remaining sample, with its true age and the existing freshness rules.
Deleting every sample returns to DOC/density estimates where the current DOC
allows them (including DOC36); at DOC46+ count-dependent estimates stay blank
until a sample is available. No deleted value is treated as zero or retained as
a current observation. DOC continues to come from stocking/culture origin.

Add Feeding Tray exposes Edit observation and Delete observation on collapsed
saved feed sections, as well as the existing shared edit/cancel/save flow.
Deleting a tray observation removes its time and readings only. Actual feed,
Store usage and count samples remain intact; the corresponding feed section
becomes available for a fresh observation. Changes refresh Daily Records,
Pond Insights, pond/farm summaries and cycle history. A deleted tray observation
has no independent effect on biomass/FCR/growth, which use feed and sampling.

APK 1.6.29 requires the accompanying sampling/tray SQL update on the existing
Store and Pond Insights baseline. The SQL is packaged for user deployment; no
live database is changed by local tests or APK builds.
