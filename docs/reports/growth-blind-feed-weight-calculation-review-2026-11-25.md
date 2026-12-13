# BlueTrace: growth, Blind Feed and shrimp weight calculation review

**Reviewed:** 25 November 2026  
**App source version:** `1.7.60+269`  
**Repository base:** `b33a0e3`, including the current uncommitted workspace changes  
**Purpose:** Explain the implemented calculations and identify decisions to review before changing them.

This report traces the Flutter screens, calculation helpers, repositories, Supabase migrations, shared-pond fallback and existing tests. It describes the current repository implementation. The deployed database functions and installed APK were not inspected, so a live installation with older migrations can behave differently. No application logic or database data was changed for this review.

## Contents

1. [Main findings](#1-main-findings)
2. [Definitions and inputs](#2-definitions-and-inputs)
3. [The first 45 days and the day-46 transition](#3-the-first-45-days-and-the-day-46-transition)
4. [How density produces an estimated shrimp weight](#4-how-density-produces-an-estimated-shrimp-weight)
5. [How sampling produces weight and growth](#5-how-sampling-produces-weight-and-growth)
6. [Blind Feed, including the complete schedule](#6-blind-feed-including-the-complete-schedule)
7. [Feed-derived biomass, population and survival](#7-feed-derived-biomass-population-and-survival)
8. [Cumulative feed and FCR](#8-cumulative-feed-and-fcr)
9. [Old counts and retained estimates](#9-old-counts-and-retained-estimates)
10. [How other events affect the results](#10-how-other-events-affect-the-results)
11. [Day-by-day example through DOC 45](#11-day-by-day-example-through-doc-45)
12. [Differences between calculation paths and screens](#12-differences-between-calculation-paths-and-screens)
13. [Decisions to settle before implementation changes](#13-decisions-to-settle-before-implementation-changes)
14. [Verification and source map](#14-verification-and-source-map)

## 1. Main findings

The app has **three different meanings of growth-related information**:

| Information | What it actually means |
| --- | --- |
| **Estimated Growth** on Pond Overview | An estimated **current weight in grams per shrimp**, derived from DOC and density. It is not grams gained per day. |
| **Shrimp weight / Average shrimp weight** after sampling takes precedence | `1,000 ÷ count per kg`, using the applicable sample. |
| **Daily growth / Weekly growth** in Pond Insights | Weight gained between the latest two eligible samples, divided by the days between them. |

The key rules are:

- **DOC 0–25:** density and DOC estimate weight; biomass assumes 95% of available PL. Pond Insights shows Blind Feed.
- **DOC 26–30:** weight still comes from density and DOC, even when a sample exists. Actual selected daily feed now determines biomass, population and survival.
- **DOC 31–45:** sampling is optional. If any eligible sample exists, its count supplies weight; otherwise density and DOC supply weight.
- **DOC 46 onward:** a sample is required for weight. The density model stops supplying a fallback.
- **Blind Feed uses available PL, without multiplying by 95%.** The density model uses available PL multiplied by 95%. These are separate rules.
- **Today’s feed takes priority over yesterday’s.** The selected amount can be only the feed recorded so far today.
- **A fasting record is an explicit zero.** In the feed-based stages, it produces zero estimated biomass, population and survival when the other inputs are valid.
- **In count-based stages, a count older than five days freezes a matching saved estimate and its FCR.** Current cumulative feed can continue increasing separately.
- **Water, temperature, tray readings and treatments do not directly adjust these biological formulas.** They can influence a farmer’s actual feeding decisions, which then affect feed-based estimates.
- **Partial harvests do not directly subtract stock or biomass in the operational formulas.** Recorded harvest count is also separate from a sampling count.

There are also material differences between the standalone calculator and Pond Insights, and between feed totals on different screens. Those are detailed in section 12.

## 2. Definitions and inputs

### 2.1 DOC: days of culture

```text
biological origin = culture_origin_date, when present; otherwise stocking_date
DOC = current farm calendar date − biological origin
```

Stocking day is **DOC 0**, not DOC 1. For example, stocking on 1 November gives DOC 0 on 1 November and DOC 25 on 26 November. “Through DOC 45” includes DOC 0 and therefore covers 46 date labels.

The backend uses the farm’s timezone. The shared-pond fallback uses the DOC supplied by the server. Demo calculations and some mobile pond-summary date calculations use the device calendar date. A device in a different timezone can therefore cross a date boundary differently from the backend.

Nursery arrivals preserve the original biological origin, while `stocking_date` identifies when the crop arrived in that physical destination pond. A transfer at DOC 20 does not reset biological DOC to zero.

### 2.2 Stock and density

```text
original PL = purchased PL + bonus PL
shifted PL = sum of outbound nursery transfers for this crop through today
available PL = max(0, original PL − shifted PL)
effective model density = available PL × 0.95 ÷ pond area in m²
```

“Available PL” is a recorded stock balance after nursery transfers. It is **not** the model’s estimated surviving population. The transferred shrimp are not treated as deaths.

Example: 100,000 purchased-plus-bonus PL, 20,000 shifted out, and 2,500 m² area:

```text
available PL = 80,000
assumed population for early biomass = 76,000
effective density for modeled weight = 76,000 ÷ 2,500 = 30.4/m²
```

### 2.3 Units and meaning

| Input or result | Unit / meaning |
| --- | --- |
| Count | Shrimp per kilogram; a smaller count means a larger individual shrimp. |
| Average body weight, ABW | Grams per shrimp. |
| Biomass | Kilograms of estimated standing shrimp. |
| Population | Number of estimated surviving shrimp, rounded to a whole shrimp. |
| Feed percentage | Daily feed as a percentage of biomass; `2.43` means `2.43%`, so the divisor is `0.0243`. |
| Blind Feed | Kilograms for the entire pond for one day. |
| Daily growth | Grams per shrimp per day between two samples. |
| Weekly growth | The same sampled rate multiplied by seven. |
| FCR in Pond Insights | Cumulative feed quantity divided by estimated current biomass. |

The current species policy enables **Vannamei** for new use. Some Tiger rules remain readable for legacy data, but the early density-weight model only supports Vannamei.

## 3. The first 45 days and the day-46 transition

| Biological DOC | Backend method | Weight source | Biomass and population source | Count rule | Sixth Insights card |
| --- | --- | --- | --- | --- | --- |
| 0–25 | `DENSITY_DOC` | Density + DOC | Available PL × 95%, then modeled weight | Not required; an early sample does not replace modeled weight | Today Blind Feed |
| 26–30 | `DENSITY_FEED` | Density + DOC | Selected daily feed ÷ feed rate | Not required; modeled weight still takes precedence | Estimated survival |
| 31–45, no eligible sample | `DENSITY_FEED` | Density + DOC | Selected daily feed ÷ feed rate | Optional | Estimated survival |
| 31–45, eligible sample exists | `YESTERDAY_FEED` | `1,000 ÷ sampled count` | Selected daily feed ÷ feed rate, or retained matching estimate | Sample takes precedence; freshness rules apply | Estimated survival |
| 46+, sample exists | `YESTERDAY_FEED` | `1,000 ÷ sampled count` | Selected daily feed ÷ feed rate, or retained matching estimate | Required; freshness rules apply | Estimated survival |
| 46+, no sample | `YESTERDAY_FEED`, waiting for count | Unavailable | Unavailable | Required | Unavailable |

**The name `YESTERDAY_FEED` is historical.** Current code can use today’s feed. Read `feed_date` to know which day actually supplied the amount.

### DOC 25 → 26

This is a change in the **biomass method**, even if estimated shrimp weight changes smoothly:

```text
DOC 25 biomass = available PL × 0.95 × modeled weight ÷ 1,000
DOC 26 biomass = selected daily feed ÷ (feed percentage ÷ 100)
```

Consequences:

- Biomass and survival can jump at DOC 26.
- Without eligible feed, modeled weight can remain visible while biomass and survival become unavailable.
- The Blind Feed card disappears at DOC 26, although the standalone Blind Feed calculator still supports days 26–35.

### DOC 30 → 31

Through DOC 30, a saved count does not replace modeled weight. At DOC 31, the latest eligible sample takes precedence immediately.

The sample does not have to have been collected on DOC 31 or later. An earlier sample from the current physical crop can activate count mode. If it is already older than five days, stale-count rules apply immediately. This can make the weight switch abruptly from today’s model to an older sampled weight.

### DOC 45 → 46

DOC 45 is still optional-count territory. At DOC 46, a pond without a sample loses the density-model fallback. Actual feed alone cannot supply individual shrimp weight.

### Registration of an already running crop

Both same-day and existing-crop registration follow the same biological stages. Registration is not a separate growth curve.

- Registered on stocking day: no opening-feed input required.
- Registered the next day: no opening-feed input required.
- Registered **two or more calendar days after stocking:** Start Cycle requires total previously used feed, accepting zero when that is the true quantity.
- The opening balance covers feed through the day before registration. It supplies cumulative history, not a fabricated daily feed schedule.

## 4. How density produces an estimated shrimp weight

Source: `PondInsightsProtocol.daysTo10g()` and `weightByDensity()`; equivalent SQL functions are listed in section 14.

This is a predefined lookup curve transformed by density and DOC. It does not learn the pond’s growth from feeding, weather or sampling history.

### Step 1: calculate the effective density

```text
density = available PL × 0.95 ÷ area_m²
```

The 95% remains a fixed input to this density calculation even when the separately displayed survival estimate becomes 70%, 80% or another value after DOC 25. Feed-derived survival is not fed back into the density curve.

The current model does not read the pond’s configurable `survival_percent` field to replace this 95% constant. Water depth is also absent from this formula.

### Step 2: find nominal days to approximately 10 g

For density from 1 through 125/m², interpolate between these anchors, then round the result to a whole day:

| Effective density, shrimp/m² | Nominal DOC to approximately 10 g |
| --- | --- |
| 1 | 45 |
| 10 | 52 |
| 25 | 58 |
| 40 | 65 |
| 125 | 75 |

```text
D = round(D0 + (D1 − D0) × (density − density0) ÷ (density1 − density0))
```

For density greater than 125 through 300/m²:

```text
D = 75 + 20 × (density − 125) ÷ 175
```

That extension is not rounded to a whole day. Examples: density 168.75 → D 80; 212.5 → 85; 256.25 → 90; 300 → 95.

These density values are **after** the 95% adjustment. For example, raw stocked density 40 PL/m² becomes effective density 38/m², giving D = 64 rather than the 40/m² anchor’s 65.

### Step 3: transform DOC into a reference-curve position

```text
exponent = 1 − 0.15 × (min(density, 125) − 1) ÷ 124
tau = 70.0790 × (DOC ÷ D) ^ exponent
```

At density 1 the exponent is 1. At density 125 and above it is 0.85.

### Step 4: interpolate the reference weights

The source has **101 reference weights**, indexed 0–100. Some landmarks are:

| Reference index | Weight, g |
| --- | --- |
| 0 | 0.01 |
| 10 | 0.68 |
| 20 | 1.60 |
| 30 | 2.78 |
| 40 | 4.22 |
| 50 | 5.91 |
| 60 | 7.85 |
| 70 | 9.983 |
| 80 | 12.265 |
| 90 | 14.697 |
| 100 | 17.28 |

```text
low = floor(tau)
high = ceil(tau)
weight = reference[low] + (reference[high] − reference[low]) × (tau − low)
```

The reference index is **not the pond’s DOC**; `tau` supplies the index. At DOC 0, the curve starts at 0.01 g for all supported densities. At DOC = D, the result is approximately 10 g because of the `70.0790` scaling constant.

The full reference data is in [pond_insights_protocol.dart](../../apps/mobile_flutter/lib/core/domain/pond_insights_protocol.dart), `referenceWeightG`, starting at line 87.

### Limits

- Effective density must be between **1 and 300/m²**, inclusive.
- Pond area and available stock must be positive, and early modeled weight requires Vannamei.
- DOC must be nonnegative, and `tau` must not exceed 100.
- Unsupported inputs return no model weight; there is no extrapolation.
- Whole-day rounding of D through density 125 creates small steps between neighboring densities.

## 5. How sampling produces weight and growth

### 5.1 Weight from a sampling count

```text
sampled ABW_g = 1,000 ÷ count_per_kg
```

| Sample count/kg | Weight/shrimp |
| --- | --- |
| 200 | 5 g |
| 100 | 10 g |
| 80 | 12.5 g |
| 50 | 20 g |
| 40 | 25 g |

The app accepts positive sampling counts from 0.01 to 99,999,999.99 with up to two decimal places. Consequently, input validation accepts some weights outside the feed chart’s usable range. A valid measured weight above 30 g can remain known while Vannamei feed-based biomass is unavailable because no feed percentage is supplied for that weight.

The backend selects the latest sample by **sample date**, then creation time and ID, within the physical pond’s stocking date through today. Future samples and samples before physical arrival are excluded. Sampling save/edit operations also validate the active crop and record ownership.

The sampled weight is **not projected forward** by adding daily growth. If the last sample says 20 g, its count-derived weight stays 20 g until another sample replaces it, even if its sampling interval previously showed positive daily growth.

### 5.2 Daily and weekly growth

```text
latest weight = 1,000 ÷ latest count
previous weight = 1,000 ÷ previous count
interval = latest sample date − previous distinct sample date
daily growth = (latest weight − previous weight) ÷ interval
weekly growth = daily growth × 7
```

Example:

```text
earlier sample: 100 count/kg = 10 g
latest sample, 10 days later: 80 count/kg = 12.5 g
daily growth = (12.5 − 10) ÷ 10 = 0.25 g/day
weekly growth = 0.25 × 7 = 1.75 g/week
```

Weekly growth is a normalized rate. It is not necessarily a measurement covering exactly the last seven days.

- Fewer than two eligible dates: growth is unavailable, not zero.
- Equal weights on two different dates: growth is zero.
- A smaller later sampled weight: negative growth is allowed; no clamp hides it.
- Sampling dates determine the interval, not the times the records were entered.
- Two early samples can supply the Growth section even while the headline weight still uses the density model through DOC 30.
- Editing or deleting the previous sample changes the growth interval. Editing the latest sample changes both current sampled weight and growth.
- A sample inserted between the two most recent dates changes which previous sample is used. A much older third sample normally does not change the latest two-sample result, although sampling mutations still invalidate cached estimates.

### 5.3 Why both pond pages normally show the same weight

Pond Overview and Pond Insights use `PondWeightReading.fromInsights()`:

- Through DOC 30 it accepts the modeled operational weight and rejects a delayed count-based response as an early-stage substitute.
- During DOC 31–45 it uses the supplied current-crop count where applicable; otherwise the model remains usable.
- From DOC 46 it rejects a density-model response and requires count-based weight.
- Missing, nonfinite or nonpositive weight displays as unavailable.

The former species/DOC benchmark, including expected-versus-actual performance comparisons, is retired. Old benchmark tables remain archived; they are not the current operational growth calculation.

## 6. Blind Feed, including the complete schedule

### 6.1 Formula

```text
base_g = schedule[DOC] for 25,000 shrimp
daily_grams = round(base_g × total_shrimp ÷ 25,000)
daily_kg = daily_grams ÷ 1,000
```

Pond Insights supplies **available PL** as `total_shrimp`. The standalone calculator uses the number entered by the user.

Rounding happens to whole grams first. Positive half-gram values round upward. The result is for the entire day; the code does not divide it into four feeding sessions.

### 6.2 Complete base schedule

| DOC | Base grams/day for 25,000 PL | kg/day for 100,000 PL | Shown in Pond Insights? |
| --- | --- | --- | --- |
| 0 | 500 | 2.000 | Yes |
| 1 | 550 | 2.200 | Yes |
| 2 | 600 | 2.400 | Yes |
| 3 | 650 | 2.600 | Yes |
| 4 | 700 | 2.800 | Yes |
| 5 | 750 | 3.000 | Yes |
| 6 | 800 | 3.200 | Yes |
| 7 | 850 | 3.400 | Yes |
| 8 | 925 | 3.700 | Yes |
| 9 | 1,000 | 4.000 | Yes |
| 10 | 1,075 | 4.300 | Yes |
| 11 | 1,150 | 4.600 | Yes |
| 12 | 1,225 | 4.900 | Yes |
| 13 | 1,300 | 5.200 | Yes |
| 14 | 1,375 | 5.500 | Yes |
| 15 | 1,475 | 5.900 | Yes |
| 16 | 1,575 | 6.300 | Yes |
| 17 | 1,675 | 6.700 | Yes |
| 18 | 1,775 | 7.100 | Yes |
| 19 | 1,875 | 7.500 | Yes |
| 20 | 1,975 | 7.900 | Yes |
| 21 | 2,075 | 8.300 | Yes |
| 22 | 2,200 | 8.800 | Yes |
| 23 | 2,325 | 9.300 | Yes |
| 24 | 2,450 | 9.800 | Yes |
| 25 | 2,575 | 10.300 | Yes |
| 26 | 2,700 | 10.800 | Standalone calculator only |
| 27 | 2,825 | 11.300 | Standalone calculator only |
| 28 | 2,950 | 11.800 | Standalone calculator only |
| 29 | 3,100 | 12.400 | Standalone calculator only |
| 30 | 3,250 | 13.000 | Standalone calculator only |
| 31 | 3,400 | 13.600 | Standalone calculator only |
| 32 | 3,550 | 14.200 | Standalone calculator only |
| 33 | 3,700 | 14.800 | Standalone calculator only |
| 34 | 3,850 | 15.400 | Standalone calculator only |
| 35 | 4,000 | 16.000 | Standalone calculator only |

Pond Insights displays the schedule only through DOC 25. The standalone calculator supports DOC 0–35. There are no Blind Feed schedule entries for DOC 36–45.

Examples:

```text
100,000 available PL at DOC 14:
1,375 × 100,000 ÷ 25,000 = 5,500 g = 5.5 kg/day

80,000 available PL after a nursery shift, DOC 14:
1,375 × 80,000 ÷ 25,000 = 4,400 g = 4.4 kg/day

350,000 available PL at DOC 25:
2,575 × 350,000 ÷ 25,000 = 36,050 g = 36.05 kg/day
```

### 6.3 Inputs that do and do not change Blind Feed

Blind Feed changes when DOC or its supplied shrimp quantity changes. Nursery shifts reduce its quantity in Pond Insights.

Its formula does not use modeled weight, sampled weight, pond area, estimated survival percentage, water results, tray observations, feed brand or the amount already recorded as fed. A fasting entry therefore does not automatically reduce the displayed Blind Feed schedule amount.

The calculator accepts positive whole shrimp quantities. Values below 25,000 or above 500,000 are still scaled, but are marked as outside the schedule’s normal population range. DOC must be a whole number from 0 through 35.

**The schedule is a displayed reference.** It does not automatically save actual feed, deduct Store stock or update the pond’s feed history. Actual feed must be recorded separately.

## 7. Feed-derived biomass, population and survival

These calculations apply from DOC 26 onward, using whichever weight source the DOC stage permits.

### 7.1 Select one daily feed amount

For current estimates:

1. Sum actual feed entries for **today** in the current crop.
2. If there are no entries and no fasting record today, try yesterday.
3. A recorded fasting day counts as zero and stops fallback.
4. Do not average or add the two daily totals.
5. Do not search further back for an ordinary current estimate.

The feed date must be on or after physical stocking/arrival and on or after the latest outward nursery shift. Current-crop record links exclude feed belonging to another crop.

The stored field `average_daily_feed_kg` is misleadingly named for this path: it holds a **single selected day’s total**. `feed_window_days` is 1 when that input exists, otherwise 0. An older three-day-average implementation is superseded.

An opening previous-feed balance, inherited nursery feed allocation, feed price or Store purchase quantity cannot replace this selected daily input.

### 7.2 Look up the feed percentage for weight

Vannamei Pond Insights uses **3,000 supplied rates** at weight increments of 0.01 g, covering 0.01–30.00 g.

```text
position = weight_g × 100 − 1
rate = linear interpolation between the adjacent chart positions
```

Selected values from the actual operational chart:

| Weight, g | Operational feed percentage |
| --- | --- |
| 0.01 | 184.95% |
| 0.05 | 118.09% |
| 0.10 | 34.51% |
| 0.50 | 9.54% |
| 1.00 | 7.02% |
| 2.00 | 5.72% |
| 3.00 | 5.26% |
| 3.50 | 5.00% |
| 3.505 | 5.445%, interpolated |
| 3.51 | 5.89% |
| 5.00 | 5.07% |
| 10.00 | 3.33% |
| 15.00 | 2.62% |
| 20.00 | 2.43% |
| 25.00 | 2.30% |
| 30.00 | 2.00% |
| Above 30.00 | No operational chart rate |

The chart preserves nonmonotonic values, including the jump from 3.50 to 3.51 g. Rates above 100% at very small weights are also preserved. They are present in the chart; they are not automatically applied to early-stage biomass, which uses the separate DOC 0–25 rule.

The complete source chart is [pond-insights-feed-chart-2026-10-17.txt](../reference/pond-insights-feed-chart-2026-10-17.txt). All 3,000 Dart and SQL chart values were compared and match exactly.

### 7.3 Calculate biomass and estimated survivors

```text
biomass_kg = selected_daily_feed_kg ÷ (rate_percent ÷ 100)
population = round(biomass_kg × 1,000 ÷ weight_g)
survival_percent = population × 100 ÷ available_PL
```

The estimated population is rounded before calculating survival percentage. There is **no cap at 100% survival**, and feed-based biomass is not capped by stocked PL.

These formulas invert an assumed daily ration to infer biomass. They do not measure feed actually eaten, account for tray leftovers or model how feed converts into new tissue over time. Recorded feed is not accumulated into an individual weight forecast.

### 7.4 Worked count-based example

Assume DOC 50, a current sample of 50 count/kg, 125,000 available PL and selected daily feed of 48.6 kg:

```text
weight = 1,000 ÷ 50 = 20 g
rate at 20 g = 2.43%
biomass = 48.6 ÷ 0.0243 = 2,000 kg
population = round(2,000 × 1,000 ÷ 20) = 100,000
survival = 100,000 ÷ 125,000 × 100 = 80%
```

### 7.5 Important consequences

| Same 20 g sample, same available stock | Selected feed | Calculated biomass | Calculated population |
| --- | --- | --- | --- |
| Yesterday’s complete total, before today has entries | 48.6 kg | 2,000 kg | 100,000 |
| Only the first 12.15 kg is recorded today | 12.15 kg | 500 kg | 25,000 |
| More entries bring today to 48.6 kg | 48.6 kg | 2,000 kg | 100,000 |
| Today explicitly recorded as fasting | 0 kg | 0 kg | 0 |

Individual weight remains 20 g in all four rows. The changing biomass is an outcome of feed selection, not observed sudden physical loss or gain.

At the chart’s 3.50/3.51 g jump, the same 10 kg daily feed gives about **200 kg** biomass at 3.50 g versus **169.779 kg** at 3.51 g. A slightly larger weight can therefore yield a smaller inferred biomass.

## 8. Cumulative feed and FCR

### 8.1 Operational cumulative feed

For Pond Insights, the backend combines an opening balance with eligible records owned by the current crop:

```text
total feed = opening previous-feed balance, when applicable
           + current-crop daily entries after the opening cutoff
```

With a known cutoff, daily records on or before that cutoff are not added again. A single opening balance cannot establish exact quantities for earlier individual days.

The backend marks feed history complete when an applicable opening balance is present, or the cycle was registered on stocking day/the next day, or it is a nursery destination with its own physical-arrival baseline.

This completeness flag does **not** prove that every subsequent day has been recorded. It mainly tracks whether the initial history is known. A later omitted feeding day can still leave the cumulative total understated while this flag is true.

### 8.2 Operational FCR

```text
Pond Insights FCR = cumulative feed kg ÷ estimated standing biomass kg
```

It requires complete opening history and positive biomass. Feed prices, product cost and Store sourcing do not enter the formula.

Using the earlier example with a 1,000 kg opening balance and 48.6 kg subsequent feed:

```text
total feed = 1,048.6 kg
biomass = 2,000 kg
FCR = 1,048.6 ÷ 2,000 = 0.5243
displayed FCR = 0.52
```

This formula does not subtract initial biomass or add harvested biomass to its denominator. Because biomass itself is feed-derived after DOC 25, changing selected daily feed can change FCR sharply without a new weight measurement.

During DOC 0–25, FCR can also be calculated when history is complete: its denominator is the early assumed biomass. It is not restricted to sampled stages.

### 8.3 Completed-cycle FCR is a different calculation

`CycleOverviewSummary` calculates FCR for a **closed** cycle as:

```text
completed-cycle FCR = archived cycle feed used ÷ total recorded harvest kg
```

It does not substitute today’s estimated pond biomass. Cycle feed totals can include nursery feed allocations. The cycle overview leaves this harvest-based FCR unavailable while a cycle is still running.

Completed-cycle “Total survival” is reconstructed as `round(sum(harvest kg × harvest count/kg))`, provided harvest data reconciles with the authoritative total. This is a harvested shrimp count, distinct from running Pond Insights survival.

## 9. Old counts and retained estimates

### 9.1 Exact freshness boundary

```text
sample age = current farm date − sample date
age 0–5 days: current
age 6 days or more: stale
```

The active biology implementation uses a five-day threshold. Changing an old general-purpose freshness helper or a platform setting alone does not update every path; the current SQL and mobile biology contain explicit five-day rules.

The pond-list count schedule still regards DOC 31–45 as optional. However, Pond Insights can request an update when a voluntarily supplied sample is stale.

### 9.2 When a matching saved estimate exists

A count-based snapshot can be retained only when it matches the applicable crop, count sample identity, count value, sample date/revision and available-stock/transfer state. Invalidated sampling snapshots are excluded.

Once that sample is older than five days:

- Keep its last matching biomass and survival with their saved basis date.
- Keep its saved FCR and FCR basis date.
- Do not use increasing current feed totals to refresh that frozen FCR.
- Continue displaying current total feed separately.

While a sample is current, missing eligible feed can also preserve a matching existing calculation rather than erase it. In that case the biological estimate keeps its saved date; current operational FCR can still use the current cumulative feed total because the stale-count freeze has not started.

### 9.3 If there is no usable saved estimate

For a stale sample, the backend attempts a dated reconstruction:

```text
basis date = latest of:
  sample date
  physical stocking date + 1 day
  latest outward nursery-shift date + 1 day, when present

feed date = basis date − 1 day
```

It needs actual feed recorded on that historical feed date. This reconstruction does not search today/yesterday as if the sample were current. Unlike the current feed selector, the historical branch does not synthesize a zero from a fasting-only day.

FCR uses cumulative feed known at the historical basis date. An opening balance whose cutoff is later than that date cannot establish the earlier total, so historical FCR remains unavailable.

### 9.4 Edits and invalidation

- Sampling insert/update/delete invalidates prior cached biological/growth results, preserving old snapshots for audit.
- A genuine sample revision invalidates the former result, even when the count number remains the same.
- An identical retry through the newer save RPC may be returned as an idempotent no-op; it is not always a fresh revision.
- Nursery stock-state changes prevent reuse of a snapshot for the former population.
- A stale retained snapshot does not automatically re-evaluate because someone edits feed history; it is intentionally retained until the count/state rules allow replacement. Sampling edits invalidate it and can force reconstruction from corrected feed.
- A changed opening-feed balance is likewise not guaranteed to rewrite a frozen historical FCR. That historical correction policy deserves an explicit product decision.

The app distinguishes `count_sample_date`, biological `basis_date`, selected `feed_date`, `fcr_basis_date`, and snapshot `calculated_at`. They can be different dates and should not be presented as interchangeable evidence of freshness.

## 10. How other events affect the results

| Event | Direct effect in the reviewed implementation | Practical implication |
| --- | --- | --- |
| Another culture day passes | Advances model weight while the stage permits modeling; advances Blind Feed schedule; can cross a DOC boundary | Estimate changes after recalculation/read. A visible screen is not evidence that a refresh happened exactly at midnight. |
| Save more actual feed today | From DOC 26, changes the selected daily quantity and therefore biomass/population/survival, when current-input rules permit | Today’s partial total replaces yesterday’s entire total. |
| Edit/delete today’s feed | Changes selected feed; deleting all today’s entries can expose yesterday’s fallback | A known fasting record keeps today at zero. A valid matching count estimate may be retained when inputs disappear. |
| Add an old backdated feed entry | Usually changes cumulative feed/FCR; changes biomass only if that date is the selected current or reconstructed historical feed date | It does not change modeled or sampled individual weight. Frozen estimates follow retention rules. |
| Record fasting | Current feed selector recognizes zero | Feed-based biomass/population/survival become zero if the remaining inputs are valid; FCR is unavailable at zero biomass. Early assumed biomass and Blind Feed are independent. |
| Change feed brand, code, price or supplier | No direct change if feed kilograms are unchanged | The biological formulas sum kilograms without protein/energy/brand coefficients. |
| Add feed to Store without recording pond use | No selected daily feed is created by a purchase alone | Inventory stock and pond feed consumption are separate records. |
| Change a bag’s stored weight | No bag-weight variable appears directly in biology | Biology changes only if the actual saved pond-use kilograms change. |
| Add a sampling count | Supplies sampled weight when DOC permits it; supplies growth when two dates exist | Before DOC 31, headline modeled weight still takes precedence. |
| Edit/delete a sample | Invalidates caches and recomputes from remaining eligible samples | Deleting all samples restores modeling only through DOC 45; at DOC 46+ count-dependent values remain unavailable. |
| Change purchased/bonus PL in an allowed cycle edit | Changes available stock and density; changes early assumed biomass and Blind Feed | In count-based feed inversion, the biomass numerator is still selected feed; PL mainly changes the survival denominator and snapshot eligibility. |
| Change stocking date in an allowed edit | Changes DOC, permitted stage and record-date eligibility | It can change model weight and which feed/sample dates are eligible. Backend restrictions prevent moving the date past existing observations. |
| Change pond area | Changes density-derived weight, early biomass, and modeled-stage feed inversion | Sample-derived individual weight and Blind Feed do not use area. |
| Change water depth | No direct effect on operational density-weight formula | That model uses shrimp/m². The separate Vannamei density calculator uses shrimp/m³. |
| Outward nursery shift | Reduces source available PL, changes source modeled density/weight, reduces Blind Feed; invalidates former stock-state snapshots | Feeding before the latest shift is ineligible for the remaining population’s daily inference. |
| Arrival in a nursery destination | Preserves biological DOC but uses destination PL, destination area and its own post-arrival feed/samples | The destination does not automatically inherit the source’s sampled weight as a new count sample. |
| Enter shrimp size and transferred biomass for a nursery shift | Calculates/validates shifted shrimp quantity, then changes stock balance | The recorded shift size is not an independent weight anchor in Pond Insights. |
| Partial harvest | Records harvested weight/count/revenue; current biological formulas do not subtract the harvest | No automatic reduction of available PL, modeled density or standing biomass. Future feeding can indirectly change inferred biomass. |
| Full harvest record | Records a harvest observation | Recording it is separate from closing the cycle; the observation itself is not a sampling entry or automatic stock subtraction. |
| Close cycle | Marks the crop closed; active biology refresh stops for that pond | Completed reports use archived facts and harvest-based FCR. |
| Start a new cycle | Establishes new stock, dates and feed baseline | Prior crop feed/snapshots should not supply current biology. Same-date legacy records need careful ownership handling. |
| Mortality, disease or moulting | No explicit mortality/disease/moult variable is consumed by these formulas | A note or water advisory is not a numerical stock adjustment. Actual changed feed or a new sample can affect later estimates. |
| Water report: DO, pH, salinity, temperature, ammonia, etc. | Separate water-report/advisory logic | No direct temperature-growth, oxygen-feed or water-survival correction factor is applied here. |
| Feeding-tray observations or tray count | Stores observations and links them to actual feed sections | Leftovers, observation times and number of trays do not automatically correct biomass, weight or growth. |
| Probiotics, minerals, chemicals, supplements | Treatment/history/cost records | No direct growth multiplier or survival adjustment. |
| Other expenses or market prices | Financial calculations/valuation | No direct biological change. |

### Nursery measurements in detail

```text
if shrimp size is entered as grams:
  shifted PL = round(shifted_weight_kg × 1,000 ÷ size_g)

if size is entered as count/kg:
  shifted PL = round(shifted_weight_kg × count_per_kg)
```

The measurement helper preserves decimal rounding to agree with PostgreSQL. The wrapper saves these measurements on the transfer record; it does not insert a new `count_samples` observation. Therefore, the source’s and destination’s modeled weight can change because their densities differ, even though the shrimp were physically moved rather than grown instantly.

## 11. Day-by-day example through DOC 45

These are **illustrative outputs from the actual Dart calculation functions**, not measurements from one of your live ponds.

Assumptions:

- Vannamei; original and available PL both 100,000.
- Pond area 2,500 m²; no nursery shifts, seed edits or area changes.
- Effective density = `100,000 × 0.95 ÷ 2,500 = 38/m²`.
- No sampling count exists, so modeling remains permitted through DOC 45.
- D = 64; exponent = approximately 0.955242.

The biomass column is populated only for the early 95%-assumed stage. From DOC 26, actual selected feed is needed; the table does not invent that feed. The Blind Feed column is shown only for the dates when Pond Insights displays it.

| DOC | Modeled weight, g | Approx. count/kg | Early assumed biomass, kg | Blind Feed shown, kg/day |
| --- | --- | --- | --- | --- |
| 0 | 0.0100 | 100,000 | 0.950 | 2.000 |
| 1 | 0.0791 | 12,636 | 7.518 | 2.200 |
| 2 | 0.1534 | 6,517 | 14.577 | 2.400 |
| 3 | 0.2260 | 4,424 | 21.473 | 2.600 |
| 4 | 0.3071 | 3,256 | 29.175 | 2.800 |
| 5 | 0.3896 | 2,567 | 37.009 | 3.000 |
| 6 | 0.4713 | 2,122 | 44.773 | 3.200 |
| 7 | 0.5570 | 1,795 | 52.918 | 3.400 |
| 8 | 0.6491 | 1,540 | 61.669 | 3.700 |
| 9 | 0.7407 | 1,350 | 70.370 | 4.000 |
| 10 | 0.8319 | 1,202 | 79.028 | 4.300 |
| 11 | 0.9329 | 1,072 | 88.629 | 4.600 |
| 12 | 1.0346 | 967 | 98.286 | 4.900 |
| 13 | 1.1359 | 880 | 107.908 | 5.200 |
| 14 | 1.2409 | 806 | 117.884 | 5.500 |
| 15 | 1.3527 | 739 | 128.504 | 5.900 |
| 16 | 1.4641 | 683 | 139.092 | 6.300 |
| 17 | 1.5753 | 635 | 149.650 | 6.700 |
| 18 | 1.6947 | 590 | 160.999 | 7.100 |
| 19 | 1.8164 | 551 | 172.554 | 7.500 |
| 20 | 1.9377 | 516 | 184.081 | 7.900 |
| 21 | 2.0605 | 485 | 195.745 | 8.300 |
| 22 | 2.1923 | 456 | 208.266 | 8.800 |
| 23 | 2.3238 | 430 | 220.762 | 9.300 |
| 24 | 2.4597 | 407 | 233.669 | 9.800 |
| 25 | 2.5961 | 385 | 246.630 | 10.300 |
| 26 | 2.7333 | 366 | Needs actual daily feed | — |
| 27 | 2.8821 | 347 | Needs actual daily feed | — |
| 28 | 3.0260 | 330 | Needs actual daily feed | — |
| 29 | 3.1760 | 315 | Needs actual daily feed | — |
| 30 | 3.3276 | 301 | Needs actual daily feed | — |
| 31 | 3.4796 | 287 | Needs actual daily feed | — |
| 32 | 3.6401 | 275 | Needs actual daily feed | — |
| 33 | 3.7933 | 264 | Needs actual daily feed | — |
| 34 | 3.9548 | 253 | Needs actual daily feed | — |
| 35 | 4.1198 | 243 | Needs actual daily feed | — |
| 36 | 4.2916 | 233 | Needs actual daily feed | — |
| 37 | 4.4633 | 224 | Needs actual daily feed | — |
| 38 | 4.6347 | 216 | Needs actual daily feed | — |
| 39 | 4.8125 | 208 | Needs actual daily feed | — |
| 40 | 4.9869 | 201 | Needs actual daily feed | — |
| 41 | 5.1657 | 194 | Needs actual daily feed | — |
| 42 | 5.3556 | 187 | Needs actual daily feed | — |
| 43 | 5.5381 | 181 | Needs actual daily feed | — |
| 44 | 5.7289 | 175 | Needs actual daily feed | — |
| 45 | 5.9203 | 169 | Needs actual daily feed | — |

For example, at DOC 26 the unrounded modeled weight is about 2.733313 g and the chart rate is about 5.356687%:

```text
if selected feed is 10 kg:
  biomass = 10 ÷ 0.05356687124 ≈ 186.683 kg
  population ≈ round(186.6825478 × 1,000 ÷ 2.733312876) = 68,299
  survival ≈ 68.30%
```

At DOC 25, the preceding early formula gave about 246.630 kg and assumed 95,000 survivors. The method change, rather than a measured population loss, explains this example’s jump.

If a count is supplied on DOC 31, rows 31–45 no longer describe the headline weight: the applicable sample overrides those modeled values. At DOC 46, these assumptions cannot supply a headline weight without a sample.

## 12. Differences between calculation paths and screens

### 12.1 Standalone feeding calculator versus Pond Insights

The standalone feeding/survival/biomass calculator uses the owner’s **20 September feeding chart**, covering approximately 3–50 g. Pond Insights uses the separate **17 October 3,000-row chart**, covering 0.01–30 g.

For a 50 count/kg sample, which is exactly 20 g:

| Calculation path | Vannamei rate | Biomass inferred from 48.6 kg/day | Population |
| --- | --- | --- | --- |
| Pond Insights | 2.43% | 2,000 kg | 100,000 |
| Standalone calculator | 2.70% | 1,800 kg | 90,000 |

The arithmetic is consistent with each chart, but the chart choice causes different answers. Editing one chart does not automatically update the other.

The standalone chart also preserves exact printed count rows. For instance, 41.7 count/kg maps to its supplied 24 g row rather than recomputing precisely `1,000 ÷ 41.7` for that row. Between rows it interpolates rates by weight. Operational sampled weight uses `1,000 ÷ count` directly.

Standalone calculators are manual tools; their calculated results are not automatically saved as operational pond estimates.

### 12.2 Pond Overview feed total versus Pond Insights feed total

The current Pond Overview reads `PondCropFeedBreakdown.totalKg`:

```text
Overview total = actual feed entries
               + inherited nursery feed
               − outward allocated nursery feed
```

Its `actualFeedKg` query sums rows since the physical stocking date. That query does not add `previous_feed_kg`, apply its cutoff, or join current-crop record links.

Pond Insights normally displays the operational total from section 8:

```text
Insights total = applicable previous-feed opening balance
               + eligible current-crop feed after the cutoff
```

It does not apply nursery feed allocations to this operational total. Only when that authoritative total is absent does the Insights UI fall back to the auxiliary breakdown’s `actualFeedKg`.

**Concrete consequence:** with a 1,000 kg opening balance, 48.6 kg recorded after its cutoff and no transfers, Insights can show 1,048.6 kg while Overview shows 48.6 kg. Nursery allocations can create another difference. Overlapping backdated feed through an opening cutoff is also treated differently by these paths.

This is a confirmed source-level inconsistency to resolve before interpreting two screens’ “Total Feed” as the same metric. Cycle history and running farm overview introduce a further legitimate concept: feed allocated with the crop, including nursery transfers.

### 12.3 Density calculator units differ

The standalone Vannamei density calculator divides entered population by **water volume**, producing shrimp/m³. The operational weight model divides 95%-adjusted available PL by **surface area**, producing shrimp/m². The two numeric densities should not be substituted for one another.

### 12.4 Admin and shared helper rules are not the active Vannamei chart

The current Vannamei operational path calls the hard-coded `pond_insights_feed_percent()` SQL function. It does not select its percentage from the admin `feed_rules` rows. The Tiger fallback does select active database rows.

The admin Feeding Rates screen’s statement that mobile consumes published rules is therefore too broad for current Vannamei Pond Insights. `ShrimpFeedRules`, older migrations and `packages/domain_rules` are also not a complete specification of the current operational stages.

Examples of differing older assumptions include the generic package’s default eight-day freshness and its maximum 100% feed-rate validation. The active operational code uses five days and preserves early chart percentages above 100%.

The protocol version is still `20261018` even after later stage/feed-selection revisions. Snapshot metadata includes `protocol_revision`, but a single version number alone does not describe every later behavior.

### 12.5 Demo and shared-pond calculations

- Demo storage implements equivalent main stages, today's-first selection, fixed 95% early biomass and five-day stale-count handling in Dart.
- An authorized server snapshot takes precedence for a shared pond. If absent, the shared viewer reconstructs results from authorized crop records.
- The shared fallback follows the density/count boundaries and current feed selection, but it cannot retrieve an absent old retained snapshot. Stale reconstruction can therefore differ from an owner view that still has a valid historical snapshot.
- Tiger’s active feed rule is not included in the shared record response, so the fallback preserves measured weight/growth without guessing a Tiger feed rate.
- Small decimal differences can arise because production snapshots store rounded numeric fields and demo calculations use Dart doubles.

### 12.6 Pending refresh can still show the preceding weight

An existing widget test expects Overview to hide a previous 6.33 g weight while replacement data loads. In this workspace it continues showing **6.33 g**, and the test fails. The current UI code allows an existing async value during refresh and changes its detail to “Updating cycle summary…”.

The failure reproduced when run alone. This establishes a mismatch between the existing test expectation and current UI behavior. It does not establish a new arithmetic error. Decide whether retaining a visibly refreshing value or hiding it is the intended product behavior, especially after crop/input changes.

### 12.7 Date-only sample lookup deserves attention for same-day restarts

Current daily-feed selection uses crop record links, but the operational latest/previous sample queries primarily filter by pond and physical stocking date. If an earlier crop has samples on the same date a new crop starts, date boundaries alone do not establish crop ownership.

This is a source-level edge case to verify with a dedicated database scenario before changing cycle ownership or supporting more same-day restarts. It was not reproduced against a running database in this review.

## 13. Decisions to settle before implementation changes

These are review recommendations, not changes already made.

| Priority | Decision | Why it matters |
| --- | --- | --- |
| High | Decide whether a daily total must be marked complete before biomass inversion | Today’s first feeding can currently replace yesterday’s full-day input. |
| High | Define fasting behavior separately from zero animal biomass | An explicit zero ration currently gives zero biomass/population/survival. |
| High | Define one source of truth for operational and standalone feeding rates, or label their purposes clearly | At the same 20 g weight, current charts produce 2.43% versus 2.70%. |
| High | Reconcile Overview, Insights and cycle feed totals, including opening balances and nursery allocations | Current labels can present materially different totals. |
| High | Define partial-harvest and mortality stock accounting | Operational available PL does not currently subtract either event. |
| High | Define whether measured nursery shrimp size should anchor destination weight | It currently determines transferred quantity but does not become a sampling observation. |
| Medium | Review the DOC 25/26 and 30/31 handoffs | Method changes can create abrupt changes without a new physical event. |
| Medium | Specify when optional sampling should activate count mode | An old early sample can take precedence as soon as DOC 31 begins. |
| Medium | Decide whether frozen snapshots must be recalculated after corrected historical feed/opening balances | Current retention can preserve historical results until a sample/state change. |
| Medium | Review the 3.50/3.51 g feed-chart jump and the post-30 g limit | Small weight changes can reduce inferred biomass; larger measured shrimp can lack a rate. |
| Medium | Decide how to handle estimates above 100% survival | Current code exposes uncapped outputs rather than enforcing stock consistency. |
| Medium | Separate individual weight, sampled growth rate and feed-derived biomass in labels | “Estimated Growth” currently means weight, not daily gain. |
| Medium | Choose refresh behavior and align UI tests/documentation | A previous estimate currently remains visible during a pending refresh. |
| Medium | Give every biological rule revision an explicit reproducible version | Current rules span SQL, Dart, shared fallbacks and several historical versions. |
| Medium | Strengthen crop ownership and feed-history completeness definitions | Date-only sample selection and missing subsequent daily entries are different from known complete history. |

A useful review order is: define weight sources and DOC transitions; define which daily feed is eligible; settle fasting and stock-removal events; reconcile chart/total differences; then define snapshot correction and display behavior. These choices determine which existing tests should remain and which should change.

## 14. Verification and source map

### 14.1 Checks performed

| Check | Result |
| --- | --- |
| Focused calculation, count-stage, sampling, transfer and shared-fallback tests across eight existing files | **108 passed** |
| Additional standalone-chart, weight-consistency, Insights UI, nursery-measurement and cycle-summary tests across five existing files | **80 passed, 1 failed** |
| Failed refresh test run by itself | Same failure reproduced: expected `—`, actual `6.33 g` while loading |
| Dart versus SQL reference growth values | All **101** values match exactly |
| Dart versus SQL operational feed-chart values | All **3,000** values match exactly |
| Day-by-day example and rate landmarks | Generated by directly executing the actual Dart protocol/Blind Feed functions |

Across the 13 test files, **188 tests passed and one failed**; the isolated reproduction is the same failed case, not a second distinct failure. No new tests or changes to production calculations were introduced. Backend SQL was traced statically; backend smoke suites and live pond data were not executed for this report.

The failure is in [pond_growth_consistency_test.dart](../../apps/mobile_flutter/test/pond_growth_consistency_test.dart), line 356: `refresh hides the earlier estimate until new protocol data arrives`.

### 14.2 Main implementation sources

| Topic | Source and entry point |
| --- | --- |
| DOC, registration and quantity helpers | [quick_input.dart](../../apps/mobile_flutter/lib/core/domain/quick_input.dart), `daysOfCulture`, line 3 |
| Density curve, anchors and rate interpolation | [pond_insights_protocol.dart](../../apps/mobile_flutter/lib/core/domain/pond_insights_protocol.dart), lines 10, 38, 60, 74, 87 and 193 |
| Blind Feed schedule and scaling | [blind_feed.dart](../../apps/mobile_flutter/lib/core/domain/blind_feed.dart), `BlindFeedCalculator`, line 25; calculation line 77 |
| Sampling schedule and validation | [count_protocol.dart](../../apps/mobile_flutter/lib/core/domain/count_protocol.dart), `PondCountProtocol` |
| Shared weight selection for both pond pages | [pond_weight.dart](../../apps/mobile_flutter/lib/core/domain/pond_weight.dart), `PondWeightReading.fromInsights`, line 24 |
| Simple sampled-growth helper | [sampling_growth.dart](../../apps/mobile_flutter/lib/core/domain/sampling_growth.dart), `averageDailyGain` |
| Live and demo repository wiring | [app_repository.dart](../../apps/mobile_flutter/lib/core/data/app_repository.dart), live `pondInsights` line 1602; `_demoWeight` line 2439; `_demoEstimate` line 2470; demo `pondInsights` line 2981 |
| Stage selection, feed inversion, growth, stale retention and snapshot selection | [202610280001_sampling_observation_controls.sql](../../supabase/migrations/202610280001_sampling_observation_controls.sql), `refresh_feed_derived_biomass` line 122; `pond_insights_selected_snapshot` line 291 |
| Current cumulative operational feed and crop ownership | [202610270003_today_first_pond_insights.sql](../../supabase/migrations/202610270003_today_first_pond_insights.sql), `pond_insights_total_feed`, line 16 |
| Stock balance and operational read/FCR retention | [202610180002_pond_insights_refinement.sql](../../supabase/migrations/202610180002_pond_insights_refinement.sql), `pond_insights_stock` line 8; `get_pond_operational_metrics` line 267 |
| SQL reference weight and feed percentage data | [202610180001_pond_insights_protocol.sql](../../supabase/migrations/202610180001_pond_insights_protocol.sql), `pond_insights_weight` line 49; `pond_insights_feed_percent` line 70 |
| Insights cards, growth display and refresh | [farmer_screens.dart](../../apps/mobile_flutter/lib/features/farmer/farmer_screens.dart), provider line 67; Overview weight wiring around 2487; Insights data/cards around 2635–2930 |
| Overview allocated feed total and refresh display | [pond_overview_content.dart](../../apps/mobile_flutter/lib/features/farmer/pond_overview_content.dart), metric block around line 403 |
| Overview feed breakdown | [pond_overview_repository.dart](../../apps/mobile_flutter/lib/core/data/pond_overview_repository.dart), `PondCropFeedBreakdown` line 95; `cropFeedBreakdown` line 302 |
| Standalone calculator chart and formulas | [feeding_chart.dart](../../apps/mobile_flutter/lib/core/domain/feeding_chart.dart), `FeedingChart` and `ChartCalculations` |
| Standalone screen behavior and volume-based density | [chart_calculator_screen.dart](../../apps/mobile_flutter/lib/features/farmer/chart_calculator_screen.dart), `calculate`, around line 751 |
| Nursery quantity from weight/size | [nursery_shift_measurements.dart](../../apps/mobile_flutter/lib/core/domain/nursery_shift_measurements.dart), `calculateShrimp` |
| Saved nursery measurements without sample creation | [202610260001_nursery_shift_measurements.sql](../../supabase/migrations/202610260001_nursery_shift_measurements.sql), `shift_nursery_crop_with_measurements`, line 31 |
| Harvest observation writes | [202610280002_harvest_observation_controls.sql](../../supabase/migrations/202610280002_harvest_observation_controls.sql), `save_harvest_observation`, line 46 |
| Separate harvest/close-cycle actions | [quick_input_repository.dart](../../apps/mobile_flutter/lib/core/data/quick_input_repository.dart), `saveHarvest` line 1352; `closeCycle` line 1670 |
| Completed-cycle FCR and harvested population | [cycle_overview_summary.dart](../../apps/mobile_flutter/lib/core/domain/cycle_overview_summary.dart), constructor and `_harvestCount` |
| Archive feed/harvest totals | [pond_cycle_history_repository.dart](../../apps/mobile_flutter/lib/core/data/pond_cycle_history_repository.dart), `PondCycleArchive`, line 32 |
| Shared viewer reconstruction | [shared_pond_insights.dart](../../apps/mobile_flutter/lib/core/domain/shared_pond_insights.dart), `sharedPondInsightsFromRecords` |
| Retired benchmark | [202610220002_retire_growth_benchmark.sql](../../supabase/migrations/202610220002_retire_growth_benchmark.sql) |
| Species availability and result fields | [models.dart](../../apps/mobile_flutter/lib/core/models/models.dart), `SpeciesPolicy`, `PondSummary`, `PondInsightsData` |

### 14.3 Precision and missing values

- Blind Feed rounds whole grams before converting to kg; the calculator displays three decimal places.
- Feed quantities support three decimal places in kg. Population rounds to a whole shrimp.
- The snapshot schema stores biomass to three decimals, survival to two, and growth/FCR to four. UI formatting further rounds weight/growth/FCR for display.
- Formatted display values should not be reused as the full-precision formula inputs.
- Missing feed and explicit zero feed are different states. Missing sample/weight is not zero weight.
- Numeric survival is not capped at 100%, although database numeric-column limits still bound what can be stored.

Existing documentation provides useful background, particularly [Pond Insights protocol](../POND_INSIGHTS_PROTOCOL.md). Some older text, including parts of [Count sampling protocol](../COUNT_SAMPLING_PROTOCOL.md), still describes yesterday-only feed. The latest function definitions and actual call sites were used to resolve those differences in this report.
