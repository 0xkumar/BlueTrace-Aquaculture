# Pond insights protocol

Final rules confirmed on 18 October 2026. This document supersedes the earlier [review draft](POND_INSIGHTS_CALCULATION_REVIEW.md) and the behavior shipped in 1.5.80.

## One shrimp weight estimate across pond pages

Pond Overview and Pond Insights use the same operational estimate and the same weight-selection logic. The estimated weight on Pond Overview must match **Average shrimp weight** on Pond Insights, including its two-decimal display and unavailable state. The estimate follows the DOC/density and sampling stages below; it is not calculated separately for each page.

The species-only `AP_VANNAMEI_V1` benchmark and its **Expected Growth** value are retired from the app. The app does not request benchmark tables or compare the operational weight against that chart. The supplied density-model growth curve remains part of the approved protocol; it is independent of the retired benchmark.

Sampling stages, updated 23 October 2026: density and DOC determine weight through DOC 30, a valid crop count takes precedence during DOC 31–45, and a count is required from DOC 46. Missing or unsupported inputs do not cause a fallback to the retired chart. Both pages refresh their shared operational estimate after feed, count, stocking, crop or nursery-transfer changes, and do not display a previous crop's weight while its replacement is loading or unavailable.

## DOC and calculation stages

Stocking day is **DOC 0**. Nursery transfers preserve the original biological stocking date and DOC. A destination receives its own physical arrival date, area, PL and feed/count records.

| DOC | Shrimp weight | Biomass and survival | Sixth overview card |
| --- | --- | --- | --- |
| 0–25 | Predefined density/DOC growth | Biomass assumes 95% of available PL | Today Blind Feed |
| 26–30 | Predefined density/DOC growth, even if an early count exists | Selected daily feed and the modeled weight determine biomass and survival | Estimated survival |
| 31–45 without count | Predefined density/DOC growth | Selected daily feed and modeled weight determine biomass and survival | Estimated survival |
| 31–45 with count | Weight from count | Selected daily feed and sampled weight determine biomass and survival | Estimated survival |
| 46 onward | Count required; no density-model fallback | Selected daily feed and sampled weight; retain valid dated values when count is stale | Estimated survival |

The six overview cards, in order, are **Stocked PL, Total Feed used, Average shrimp weight, FCR, Biomass, and Today Blind Feed/Estimated survival**. FCR appears once. Biomass always displays in kg; Feed rate remains an internal input.

During **DOC 0–30 inclusive**, start directly with the Overview cards and hide the top estimate/context notice (including its date and count action). From **DOC 31**, show the normal estimate/count notice again. The calculation assumptions remain available in **How is biomass calculated?**; this display rule does not change biomass, survival, FCR or blind-feed calculations.

## Stocking history and nursery transfers

```text
original stocked PL = recorded purchased PL + bonus PL for this crop
shifted PL = outbound nursery transfers for this crop through the current date
available PL = original stocked PL − shifted PL
```

Original stocked PL stays in history. After shifting, the source card shows available PL and the quantity shifted. For example, 100,000 originally stocked and 20,000 transferred gives **Available: 80,000 PL · Shifted: 20,000 PL**. The transferred shrimp are not mortality.

- Source calculations use its remaining available PL.
- Destination calculations use its transferred PL, its own mapped area, its own physical-arrival feed/count records and the original crop DOC.
- A transfer at DOC 20 starts destination calculations at DOC 20.
- Previous-crop transfers cannot reduce a new crop's available stock.
- Repeated transfers are accumulated once, within the correct crop.
- Biological estimates from before a transfer cannot be reused against a different available population.

The post-transfer feed basis must describe the current population. Current feed-based calculations use today's recorded feed first, falling back to yesterday when today has no feed record. The selected date must be on/after the latest outbound shift and the pond's physical arrival date. Immediately after a shift, weight can remain known while biomass/survival/FCR wait for an eligible daily feed record. Pre-transfer feed is not treated as feed for the smaller remaining population.

## Density and predefined growth

```text
adjusted population = available PL × 0.95
effective density = adjusted population / physical pond area in m²
modeled weight g = supplied growth curve at that density and original DOC
```

The **95%-adjusted density remains in use** when weight comes from the predefined model. This density assumption is independent of the feed-derived survival shown from DOC 26 onward. Do not repeatedly adjust the growth curve using its own calculated survival.

At an original 40 PL/m², the model uses 38 shrimp/m² before transfers. With 80,000 available PL and 2,500 m² area, it uses `80,000 × 0.95 / 2,500 = 30.4 shrimp/m²`.

The supplied vannamei reference weights and original anchors remain unchanged. Effective density supports **1–300 shrimp/m²**. Through 125/m², preserve the original rounded-day anchors. Above 125/m²:

```text
days to 10 g = 75 + (density − 125) × 20 / 175
```

| Effective density /m² | DOC to reach 10 g |
| --- | --- |
| 125 | 75 |
| 168.75 | 80 |
| 212.5 | 85 |
| 256.25 | 90 |
| 300 | 95 |

The extension is continuous without whole-day rounding and retains the reference shape exponent 0.85 above 125/m². Unsupported density, missing area or an unsupported reference time does not produce an invented weight.

## Biomass and survival

During DOC 0–25:

```text
biomass kg = available PL × 0.95 × modeled weight g / 1,000
```

From DOC 26 onward, use the applicable modeled or count-derived weight:

```text
sampled weight g = 1,000 / count per kg
feed percentage = supplied chart percentage for the applicable weight
biomass kg = selected daily feed kg / (feed percentage / 100)
estimated surviving shrimp = biomass kg × 1,000 / weight g
estimated survival % = estimated surviving shrimp / available PL × 100
```

If this calculation indicates 80% survival, biomass follows the feed-derived result. It is not overwritten with a fixed 95% biomass assumption. Both modeled-weight and sampled-weight calculations use the same supplied [3,000-row feed chart](reference/pond-insights-feed-chart-2026-10-17.txt).

Fractional weights interpolate between adjacent chart rows. All supplied values are preserved, including the jump at 3.50/3.51 g and early rates above 100%. No chart extrapolation beyond 0.01–30 g is introduced. No survival cap is added.

Current estimates use the sum of today's recorded feed first. If today has no feed entry, use yesterday's recorded feed; the two days are never added together or averaged. An explicitly recorded fasting day is zero and prevents fallback to a different day's feeding. Today's total can be a total so far and updates as more sessions are saved. Total cumulative feed, previous-feed balances and source-pond feed cannot substitute for the selected daily record. Missing records do not become zero automatically. A known sampled/model weight remains visible when both eligible daily inputs are missing; an already valid matching estimate can remain visible with its original date.

## Total Feed used and previous feed

```text
Total Feed used = farmer-provided previous feed + subsequently recorded cycle feed
```

This remains the same at every DOC. Previous feed is saved once with its cutoff; overlapping backdated daily records are not counted twice. A new crop does not inherit the previous crop's balance.

Start Cycle displays **Total feed used (kg)** only when registration is **two or more calendar days after stocking**. The farmer must enter a quantity, including 0 if none was used. The field is hidden for same-day and next-day registration. Stocking 1 October and registering 3 October requires this input.

Previous feed covers the period through the day before registration. Quantities accept up to three decimal places; retrying the same save does not add the balance twice. The balance does not invent daily feeding history, feed prices, expenses or inventory deductions.

Case classification stays fixed at registration: same-day registration is Case 1; a past stocking date is Case 2. Both follow the same DOC rules. Nursery arrival creates a separate own-record feed baseline despite the inherited biological DOC.

Legacy imported cycles requiring a previous balance remain incomplete when it was never supplied. No quantity is guessed. An opening balance through a later date cannot establish an exact historical cumulative total for an earlier count date.

## FCR and dated retained values

```text
FCR = Total Feed used kg / estimated biomass kg
```

FCR requires positive biomass and a known cumulative feed quantity. Feed prices and Store sourcing do not affect it. Unknown opening feed quantities keep FCR unavailable even when today's feed can produce biomass and survival. Current-crop record ownership excludes earlier crops' feed from both the daily input and FCR total. The FCR card identifies a missing previous-feed balance, missing biomass or zero biomass.

While a count is current (age 0–5 calendar days), today's recorded feed, or yesterday's fallback, can refresh count-based values. Once count is **older than five days**, retain its last matching biomass, survival and **FCR** with their original dates until count is updated. **FCR is frozen; it is not recalculated using an increasing current feed total against old biomass.** Total Feed used continues to display the current recorded total independently.

- Retention matches crop, sample/value/date/revision and transfer/population state.
- Saving an updated count invalidates the prior retained calculation, including a same-date/value resave.
- A changed crop, changed count or nursery transfer cannot reuse an unrelated estimate.
- Historical reconstruction for a stale count continues to use the day before its historical basis date and the historical cumulative feed total at that basis date. If the historical total is incomplete, do not invent FCR.
- Missing daily inputs may retain a valid calculation only for the same crop/count/population, with its original date.
- Without count or a valid historical calculation from DOC 46 onward, show unavailable values and **Update Count For Accurate values**. Do not manufacture a calculation date.

Display **Calculated on [date]** using the estimate's biological basis date. Identify the daily feed date and the frozen FCR basis date. The server timestamp for reading or reconstructing a result must not make older biological inputs appear current.

## Blind feed

```text
blind feed grams = DOC base grams × (available PL / 25,000)
blind feed kg = blind feed grams / 1,000
```

Show Today Blind Feed only during **DOC 0–25 inclusive**. Replace it with Estimated survival from **DOC 26**. The full supplied DOC 0–35 base array remains available to the standalone calculator.

Examples:

- 100,000 available PL at DOC 14: `1,375 × 4 = 5,500 g = 5.5 kg/day`.
- 80,000 available PL after shifting, DOC 14: `1,375 × 3.2 = 4,400 g = 4.4 kg/day`.
- 350,000 available PL at DOC 25: `2,575 × 14 = 36,050 g = 36.05 kg/day`.

## Growth and presentation

```text
daily growth g/day = (latest sample weight − previous sample weight) / days between samples
weekly growth g/week = daily growth × 7
```

Use two distinct eligible sample dates in the same physical pond's crop. Do not create a zero-day denominator or substitute entry dates for sample dates.

The page keeps current Total Feed visible if an auxiliary feed-breakdown request fails. Refresh reloads count status as well as estimates. Financial rows and the calculation explanation support narrow screens and larger text. Original stock, available stock and shifted quantity remain distinguishable.

Implemented previews use test fixtures, not production data: [early](../preview/pond-insights-reviewed/early.png), [density and feed](../preview/pond-insights-reviewed/density-feed.png), [current count](../preview/pond-insights-reviewed/current.png), [retained count](../preview/pond-insights-reviewed/retained.png), [nursery shift](../preview/pond-insights-reviewed/shifted.png).

## Database update and validation

The downloadable [1.5.81 database update](../release/BlueTrace-1.5.81-database-update.sql) combines [202610180001](../supabase/migrations/202610180001_pond_insights_protocol.sql) and additive [202610180002](../supabase/migrations/202610180002_pond_insights_refinement.sql) in one transaction. Apply it after the preceding 1.5.77 database updates. It also supports projects that already applied the 1.5.78 update. The first migration introduces DOC 0 and previous-feed metadata; the second implements the refined biological rules, available stock, dated FCR retention and consistent snapshot selection. The combined update and individual migrations can be rerun. Existing release files are preserved.

Backend and mobile calculations use the same supplied model and chart. Biological and financial access checks remain enforced, and valuation uses the same selected biological snapshot without changing the existing price rules. Validation covers DOC 25/26, 30/31, 44/45, count age 5/6, historical feed completeness, count edits, repeated transfers/new crops, preserved destination DOC, missing inputs, migration reapplication and foreign-pond denial.

No production migration or device installation is performed by local implementation or APK creation.

## Pond Overview presentation (1.6.3)

Overview and Insights use the same `PondWeightReading`. DOC 0–30 always uses
density/DOC growth, even when a count is already recorded. DOC 31–45 inclusive
uses the supplied count when available and otherwise keeps the density/DOC
estimate. DOC 46 onward uses only supplied count weight; without a count,
Overview offers **Add shrimp count** and never presents a modeled late weight.
The Overview label is **Estimated Growth** for a modeled reading and **Shrimp
weight** for a count reading.

**Calculated on** uses the saved biological basis date, falling back to the
actual calculation timestamp or actual sample date. It never invents today's
date for missing values. Retained estimates keep their historical dates. The
[1.6.3 SQL update](../release/BlueTrace-1.6.3-database-update-from-1.6.0.sql) makes
the same DOC 45/46 change in both backend snapshot calculation and selection.
Apply it after the 1.6.0 database update; installing an APK does not apply SQL.

## Today-first feed update (27 October 2026)

Apply [the combined Store and Pond Insights SQL update](../release/BlueTrace-store-and-insights-database-update.sql) after database updates through 1.6.16. It includes the pending Store-only cost policy and `202610270003_today_first_pond_insights.sql`. The individual migration can also be applied after the Store-only migrations. Stale-count retention, feed-chart limits and DOC stages remain unchanged. No production database was modified during implementation.
