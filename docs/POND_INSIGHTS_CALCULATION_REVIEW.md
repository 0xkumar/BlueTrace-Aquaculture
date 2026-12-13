# Pond insights calculation rules — review draft

Prepared: 17 October 2026  
Status: **Original review draft — superseded by the decisions confirmed on 18 October 2026**

Read the [confirmed Pond insights protocol](POND_INSIGHTS_PROTOCOL.md) for the final stage boundaries, DOC 0, registration classification, previous feed, FCR and blind-feed rules. The alternatives and questions below are retained as the original review record.

This report records my understanding of your requested calculations and the additional Start Cycle input. Statements marked **Proposed** or **Needs your answer** are not agreed rules. This turn changes documentation only; it does not implement calculations, change Start Cycle, or update the database.

## 1. What you want

- Keep the current Pond insights page and its compact, aligned cards.
- Calculate insights differently for a crop registered near stocking and a running crop added later.
- Apply rules by crop age, with density-based estimates early and count-based calculations later.
- Show the message: **“Please Update the Count to get the Acurate Values”**.
- Add **Previous total feed used (kg)** to Start Cycle so an existing running crop can include feed used before it was entered into the app.
- Use your supplied vannamei growth model and attached feed chart, subject to the questions below.

**Needs your answer:** Should that count message always appear, or appear only when count is missing/outdated? For early crops, count is not mandatory under your stated rules.

## 2. Two cycle types

| Type | My understanding |
| --- | --- |
| Case 1 — Registered near stocking | The farmer registers the crop when the stocking date is no more than two days before registration. |
| Case 2 — Existing running crop | The farmer registers the crop more than two days after stocking. Historical feed may already have been used. |

### Classify once, when the cycle is registered

**Proposed interpretation:**

```text
registration_delay = cycle registration date − stocking date

0, 1 or 2 calendar days → Case 1
3 or more calendar days → Case 2
```

Use dates in the farm's timezone. Do not use a rolling comparison against the date the farmer opens insights: a Case 1 crop must remain Case 1 as it grows older.

Example: a crop stocked on 15 October and registered on 17 October is Case 1. A crop stocked on 14 October and registered on 17 October is Case 2. The crop's classification remains the same afterward.

**Needs your answer:** You also mention “immediately after pond creation.” Should classification depend on **cycle registration**, as above, or on the permanent pond's creation date? Cycle registration supports subsequent crops in an existing pond. Confirm whether “two days” means calendar days or exactly 48 hours.

Changing a saved stocking date later, and classifying older cycles already in the app, need an explicit policy; no category should be silently invented where registration history is unavailable.

## 3. DOC stages: one conflict to resolve

Your request contains these two descriptions:

| Description | Stages stated |
| --- | --- |
| Initial overview | 0–30 DOC, 30–45 DOC, 45 DOC onward |
| Detailed rules | 0–30 DOC, 30–35 DOC, 45 DOC onward |

The detailed version leaves DOC 36–44 undefined, and the endpoints overlap at DOC 30 and DOC 45.

**Proposed non-overlapping version, pending your answer:**

| Stage | DOC | Case 1 calculation source |
| --- | --- | --- |
| Early | 0–29 | Density + DOC growth model |
| Transition | 30–44 | Same early rules, unless the farmer supplies count; then use count |
| Count required | 45 onward | Latest count required for count-dependent calculations |

This proposal follows your initial three stages. If you want DOC 30 included in the early stage, use **0–30 / 31–44 / 45+** instead. If DOC 35 is intentional, please provide DOC 36–44 rules and the blind-feed stopping day.

### Stocking-day numbering

Your growth model defines **day 0 = stocking day**. The current app generally calls stocking day **DOC 1**, while its existing blind-feed calculator uses DOC 0.

**Needs your answer:** Should displayed DOC change to day 0, or should the app retain displayed DOC 1 and translate to zero-based growth-model days internally? The same date must not select different stages unintentionally.

## 4. Inputs and units

| Symbol | Meaning | Unit |
| --- | --- | --- |
| N₀ | Total PL stocked in this cycle | Shrimp / whole number |
| A | Pond area | m² |
| x | Stocking density = N₀ ÷ A | Shrimp/m² |
| t | Days since stocking in the growth model | Days, starting at 0 |
| C | Farmer's recorded count | Shrimp/kg |
| W | Mean / average shrimp body weight | g/shrimp |
| R(W) | Feed chart value for weight W; interpreted as a daily feed percentage, pending confirmation | % of biomass/day |
| F_day | Actual total feed recorded for a specific day | kg/day |
| F_total(d) | Cumulative feed used through date d, including applicable previous feed | kg |
| B | Biomass | kg; divide by 1,000 to display tonnes |

Use the current cycle's data. PL, feed and counts from a previous completed crop must not enter the new crop's calculations. Pond area is required for the density model; do not guess it when missing.

**Needs your answer:** Does “total PL stocked” include purchased PL plus bonus PL? For nursery transfers, should the population be original stocking or the net population allocated to that pond? The app already tracks transferred PL and feed separately.

## 5. Case 1: early stage

### 5.1 Total PL stocked

Display the actual total PL recorded for this cycle. This is a stocking record, not a survival estimate.

### 5.2 Total feed

Sum all actual feed used in the pond during this cycle through the relevant date. Add daily/session feed quantities once; do not count both a daily summary and the sessions contributing to that summary. Feed recommendations are not actual consumption.

The Start Cycle historical-feed field is described in section 10. Feed carried through nursery transfers needs the separate decision in section 4.

### 5.3 Average shrimp weight

Calculate weight from your supplied density + day model:

```text
x = total PL stocked ÷ pond area in m²
W = MBW(x, t)
```

Label this as **Estimated average shrimp weight**, with a detail such as **Based on density and DOC**, so the farmer can distinguish it from a measured count.

### 5.4 Biomass

```text
Estimated biomass (kg) = N₀ × W ÷ 1,000
```

This uses all stocked PL, exactly as you requested. It assumes that population remains N₀ for this early estimate; it does not measure survival. Do not invent an early survival percentage.

### 5.5 FCR

You specified FCR based on used feed and average weight, but the denominator still needs confirmation. Weight alone is not biomass: the calculation also needs a shrimp population.

| Option | Formula |
| --- | --- |
| Simple standing-biomass ratio | F_total ÷ estimated standing biomass |
| Biomass-gain ratio | F_total ÷ (current biomass − stocking biomass), with harvested/transferred biomass accounted for if relevant |

For the second option, the supplied model's day-0 weight is 0.01 g, so proposed stocking biomass is `N₀ × 0.01 ÷ 1,000` kg. At day 0 there is no biomass gain, so that FCR is unavailable.

**Needs your answer:** Which formula do you want? Until confirmed, the report does not treat either as the final FCR rule. Any FCR using estimated biomass is itself an estimate. An unavailable or zero denominator displays **—**.

### 5.6 Today Blind Feed

**Proposed interpretation of the attached chart:**

```text
Today blind feed (kg/day) = estimated biomass × R(W) ÷ 100
```

Use density-derived W in the early stage. This is the day's recommended total, not the amount for each feeding session. Do not save it as feed used automatically.

**Needs your answer:** Is this the intended chart and formula for Today Blind Feed, or should that card use the app's existing DOC schedule scaled from 25,000 PL? The existing schedule only covers DOC 0–35; it is different from the attached weight-to-rate chart.

## 6. Case 1: transition stage

Confirmed intent: continue the early rules **unless the farmer explicitly supplies count**. After count is supplied:

```text
Average shrimp weight (g) = 1,000 ÷ count per kg
Feed percentage = R(average shrimp weight)
```

**Needs your answer:** Does the count override change only W while early biomass remains `N₀ × W ÷ 1,000`, or does it switch biomass and survival to the feed-derived method in section 7? Also confirm whether a count supplied before DOC 30 overrides the density estimate.

Confirm what happens when an optional count becomes old: return to the density model, retain the last measured weight with its date, or leave dependent values blank. The five-day freshness rule was explicitly stated for late-stage survival, not for every transition-stage value.

## 7. Case 1: DOC 45 onward

### 7.1 Count and average shrimp weight

Require count to calculate count-dependent values. A valid count must be positive, belong to this cycle, and have a sample date that is not in the future.

```text
W (g/shrimp) = 1,000 ÷ latest count (shrimp/kg)
R = feed percentage from the chart at W
```

Show the sample date / age with the weight. Missing count must not hide recorded PL or Total Feed.

### 7.2 Estimated biomass

Count supplies body weight, and the chart supplies a feed percentage. A feed quantity is also needed to derive biomass:

```text
Estimated biomass (kg) = daily feed (kg) ÷ (R ÷ 100)
```

**Proposed:** use **yesterday's recorded total feed**, matching your survival rule. Your biomass instruction did not specify yesterday versus another feed window; please confirm. Do not use cumulative Total Feed in this formula.

### 7.3 Total PL stocked

Display the recorded total PL stocked for the current cycle.

### 7.4 “Actual survival”

My understanding of your requested calculation is:

```text
B_yesterday = yesterday's actual feed (kg) ÷ (R ÷ 100)
Estimated surviving shrimp = B_yesterday × 1,000 ÷ W
Survival (%) = estimated surviving shrimp ÷ N₀ × 100
```

- Use the latest count only when it is **no more than five calendar days old**.
- Age 0–5 days: eligible, if the other required inputs exist.
- Age 6+ days: show **—**, as requested.
- Missing yesterday feed, missing count, or an invalid denominator: show **—**. A missing feed record must not silently become a zero-feed record.

**Naming to confirm:** You called this “Actual survival.” The formula derives survival from feeding; it is not a measured headcount. I recommend **Estimated survival**, with **Based on yesterday's feed**, but will follow your confirmed label.

**Needs your answer:** Does the five-day rule apply only to survival, or also to biomass, weight, FCR and growth? What should happen for explicitly recorded zero feed, or when the formula gives survival above 100%? These should not be silently clamped or altered without your rule.

### 7.5 FCR and matching dates

Use your selected FCR formula from section 5.5, with measured-count weight and the approved population / biomass source.

Your words “feed used by that date” suggest feed accumulated **through the latest count's sample date**. The denominator must represent the same date; do not divide feed through today by biomass as of an older sample without labelling that difference.

**Needs your answer:** Should FCR be calculated as of the latest sample date or today? If it is the sample date and biomass is feed-derived, confirm the feed day/window used for biomass on that date. A bulk previous-feed total cannot establish historical daily feed or split feed around an earlier sample date.

### 7.6 Daily growth

Use the two latest eligible counts on different sample dates in the same cycle:

```text
W_previous = 1,000 ÷ previous count
W_latest = 1,000 ÷ latest count
elapsed_days = latest sample date − previous sample date
Daily growth (g/day) = (W_latest − W_previous) ÷ elapsed_days
```

Use the sample dates, not the dates records were entered into the app. Fewer than two samples, or no positive interval, means **—**. If several counts are on the same date, a rule is needed to select that date's accepted count.

### 7.7 Weekly growth

```text
Weekly growth (g/week) = daily growth × 7
```

This normalizes intervals longer or shorter than seven days. It does not claim an actual sample was taken seven days earlier. Negative growth and any maximum permitted sample interval need your policy; do not silently turn them into positive values.

## 8. Case 2: existing running crop

Confirmed understanding: stocking happened more than two days before registration, and the farmer needs to supply previous feed so crop totals include pre-app consumption.

**Your detailed calculation rules were supplied under Case 1. Case 2's biological rules are still unspecified.**

Please choose or describe Case 2's behavior:

| Possible policy | Behavior |
| --- | --- |
| Same DOC stages | Apply the same early / transition / late rules, and add previous feed to cumulative totals. |
| Count required at registration | Require an initial count for a running crop; use measured-weight calculations once the required feed inputs exist. |
| Another rule | Provide the rule for each DOC stage. |

A historical feed total supports Total Feed and some FCR calculations. It cannot reconstruct yesterday's feed, previous samples, or growth history. For example, a DOC 60 crop imported today with a fresh count and 2,400 kg of previous feed still lacks yesterday's specific feed unless it is entered separately.

## 9. Your density-based growth model

### 9.1 Species and supported density

The supplied model is described for **vannamei**, with density from **1 to 125 shrimp/m²**.

| System | Density |
| --- | --- |
| Extensive | 1–10 shrimp/m² |
| Semi-intensive | More than 10 through 25 shrimp/m² |
| Intensive | More than 25 through 40 shrimp/m² |
| Super-intensive | More than 40 through 125 shrimp/m² |

**Needs your answer:** Keep Tiger shrimp on its current rules, or will you supply a separate Tiger model? What should appear below 1 or above 125 shrimp/m²? No silent density clamping is proposed.

### 9.2 Growth calculation

Interpolate the target day to reach 10 g from these anchors:

| Density (shrimp/m²) | Days to 10 g |
| --- | --- |
| 1 | 45 |
| 10 | 52 |
| 25 | 58 |
| 40 | 65 |
| 125 | 75 |

```text
D = whole-day rounding of the linearly interpolated days-to-10-g value
p(x) = 1 − 0.15 × (x − 1) ÷ 124
τ(t) = 70.0790 × (t ÷ D)^p(x)
MBW(x,t) = linear interpolation in the reference array at index τ(t)
Model daily gain = MBW(x,t) − MBW(x,t−1), for t ≥ 1
```

Use fractional density in the interpolation. **Proposed rounding:** positive half-day values round upward; keep calculation precision until display or a separately agreed chart lookup.

Model daily gain is different from count-based daily growth. Your requested late-stage Growth cards use two actual counts; they should not substitute modeled gain silently.

### 9.3 Reference weights

The array below preserves all 101 values supplied in your message. Array index is the reference day, starting at zero:

```text
0.01, 0.06, 0.12, 0.18, 0.24, 0.31, 0.38, 0.45, 0.52, 0.6,
0.68, 0.76, 0.84, 0.93, 1.02, 1.11, 1.2, 1.3, 1.4, 1.5,
1.6, 1.71, 1.82, 1.93, 2.04, 2.16, 2.28, 2.4, 2.53, 2.65,
2.78, 2.92, 3.05, 3.19, 3.33, 3.47, 3.62, 3.76, 3.91, 4.06,
4.22, 4.38, 4.54, 4.7, 4.87, 5.03, 5.2, 5.38, 5.55, 5.73,
5.91, 6.09, 6.28, 6.47, 6.66, 6.85, 7.05, 7.24, 7.45, 7.65,
7.85, 8.056, 8.264, 8.474, 8.685, 8.898, 9.112, 9.327, 9.544, 9.763,
9.983, 10.204, 10.427, 10.652, 10.878, 11.105, 11.334, 11.565, 11.797, 12.03,
12.265, 12.502, 12.739, 12.979, 13.22, 13.462, 13.706, 13.952, 14.199, 14.447,
14.697, 14.949, 15.202, 15.456, 15.712, 15.97, 16.229, 16.489, 16.752, 17.015,
17.28
```

Reference days 0–60 are described by you as measured; days 61–100 are extrapolated. The stored array contains rounded weights. Preserve its supplied values rather than silently regenerating them from the extrapolation formula.

The reference array ends at index 100. If a future permitted calculation produces τ above 100, there is no supplied interpolation segment. No extrapolation beyond the array is agreed.

### 9.4 Checked example

Using your exact model at density 8 shrimp/m² gives:

| Days since stocking | Rounded weight |
| --- | --- |
| 30 | 4.58 g |
| 50 | 10.00 g |
| 60 | 13.21 g |

These match your example to two decimal places. `70.0790` gives approximately 10.000459 g at the 10-g anchor, so “10 g by construction” is accurate at displayed precision; this small rounding difference does not require changing your constant.

## 10. Start Cycle: previous feed input

### Requested field

**Previous total feed used (kg)**

Proposed helper text: **“Feed already used for this cycle before you started recording it in the app.”**

Proposed behavior, for your review:

- Show the input when registering an existing running crop. Confirm whether Case 1 also needs it for the first one or two days before registration.
- Accept a non-negative quantity in kg, including decimals. Confirm the allowed decimal precision.
- Distinguish **unknown / not entered** from an explicitly entered **0 kg**. Unknown historical feed must not look like a complete lifetime total.
- Save the quantity against this cycle, with a clear included-through date. Proposed default: through the day before registration, excluding the current day.
- Display historical feed separately from new daily records, while adding it once to the crop's Total Feed.
- Do not fabricate a daily breakdown, yesterday's feed, feed price, expense or warehouse stock deduction from that one historical quantity.
- Preserve it after restart and refresh. Retrying Start Cycle must not add it twice. A subsequent crop starts with its own historical-feed input.

```text
Total feed used = previous feed total
                + actual feed recorded after the historical cutoff
```

This formula assumes the historical total covers the period through the agreed cutoff. Backdated feed within that period must have an explicit reconciliation rule: otherwise entering historical daily records later would count the same feed twice.

Example: previous feed is 1,200 kg through yesterday. New records total 50 kg today. Total Feed is **1,250 kg**, not 50 kg or 2,450 kg.

**Needs your answer:** Is previous feed required for Case 2, or can it remain unknown? Should its cutoff always be yesterday, or be selectable? Can it be corrected later? If it remains unknown, proposed behavior is to show the recorded subtotal as incomplete and leave cumulative FCR unavailable.

The current Start Cycle form has no previous-feed field. This report includes the field in the intended implementation scope; the form has not been changed yet.

## 11. Attached feed chart: what I checked

Source: your attached `Pasted text.txt`, preserved unchanged as [the reference chart](reference/pond-insights-feed-chart-2026-10-17.txt).

| Check | Result |
| --- | --- |
| Parsed weight/value pairs | 3,000 |
| Weight range | 0.01–30.00 |
| Spacing | Every 0.01, no missing weights |
| Duplicate weight keys | None |
| Nonempty lines that could not be parsed | None |

**Interpretation requiring confirmation:** left side = body weight in grams; right side = percentage of biomass fed per day.

Some supplied values:

| Weight (g) | Chart value, presumed %/day |
| --- | --- |
| 0.01 | 184.95 |
| 0.10 | 34.51 |
| 1.00 | 7.02 |
| 3.50 | 5.00 |
| 3.51 | 5.89 |
| 10.00 | 3.33 |
| 16.67 | 2.58 |
| 20.00 | 2.43 |
| 30.00 | 2.00 |

Please verify the jump from **5.00 at 3.50 g to 5.89 at 3.51 g**. There are also smaller increases around 1.27–1.36 g. I have not smoothed or corrected your data.

The chart's first values exceed 100. If these are percentages, preserve that intentionally once confirmed; current shared calculation helpers reject percentages above 100 and would need a scoped change.

**Needs your answer:** For a weight such as 16.6667 g, should lookup interpolate between 16.66 and 16.67 g, or round to the nearest 0.01 g? What happens above 30 g or below 0.01 g? Does this chart apply only to vannamei and only to Pond insights, or should it also replace the separate Calculator reference chart? The current reference chart has different rates and covers 3–50 g.

Source SHA-256: `a58824f4d47282aa63a12e8549fe5baa14b7cb36fc1da705ee7ec75deaa19f19`.

## 12. Worked count-based example

Illustrative example of the proposed late-stage feed-derived method, assuming its inputs and dates are eligible:

| Input | Value |
| --- | --- |
| Total PL stocked | 1,25,000 |
| Latest count | 50 shrimp/kg |
| Count age | 2 days |
| Yesterday's actual feed | 48.6 kg |
| Body weight | 1,000 ÷ 50 = 20 g |
| Your attached chart at 20 g | 2.43% |

```text
Estimated biomass = 48.6 ÷ 0.0243 = 2,000 kg = 2.00 t
Estimated surviving shrimp = 2,000 × 1,000 ÷ 20 = 1,00,000
Survival = 1,00,000 ÷ 1,25,000 × 100 = 80%
```

If matched-date cumulative feed is 2,400 kg, the simple standing-biomass FCR option is `2,400 ÷ 2,000 = 1.20`. The biomass-gain option produces a different answer and remains subject to your selection.

For two samples ten days apart, count 62.5 means 16 g and count 50 means 20 g:

```text
Daily growth = (20 − 16) ÷ 10 = 0.40 g/day
Weekly growth = 0.40 × 7 = 2.80 g/week
```

If that latest count becomes six days old, survival changes to **—** under your stated rule. Freshness behavior for the other metrics remains to be confirmed.

## 13. Decisions needed before implementation

You can answer using these numbers; the first eight determine the main calculation paths.

1. **Stages:** 0–29 / 30–44 / 45+, 0–30 / 31–44 / 45+, or a different rule for DOC 36–44?
2. **Case classification:** compare stocking to cycle registration or pond creation? Calendar-day delay or 48 hours? Confirm the type stays fixed afterward.
3. **Case 2:** same DOC rules as Case 1, count required immediately, or separate rules?
4. **Chart meaning and blind feed:** is the attachment grams → daily feed percentage, and should Today Blind Feed use `biomass × percentage`, replacing the existing 25,000-PL schedule on this page? Confirm the 3.50/3.51 g jump.
5. **Transition count override:** replace only weight, or switch all biological calculations to the feed-derived method? May a pre-DOC-30 count override the model?
6. **Late biomass feed source:** yesterday's actual feed, as proposed, or another window?
7. **FCR:** standing-biomass ratio or biomass-gain ratio? As of today or the latest sample date?
8. **Five-day limit:** survival only, or all count-dependent metrics? Should the label be “Actual survival” or “Estimated survival”?
9. **DOC origin:** display stocking day as DOC 0, or keep DOC 1 and translate model days internally?
10. **Historical feed:** required or optional; cutoff date; whether Case 1 can enter it; allowed precision; correction/backfill behavior?
11. **Other boundaries:** Tiger shrimp, density outside 1–125, chart lookup rounding/interpolation, weights outside the chart, zero feed, survival above 100%, and duplicate/negative-growth samples?
12. **Population and presentation:** include bonus PL and nursery transfers? Always show the requested count message, or only when needed? Should Today Blind Feed disappear, be renamed, or continue after a count is supplied / after the early stage?

## 14. Implementation scope after your verification

The implementation would need to align the mobile screen, demo data path, server-side metrics and cycle registration so they produce the same results. In particular, the existing DOC-15 insights gate must be revised for your early-stage insights; the existing count freshness default is eight days; and the current server can return early when no count exists. Your approved rules must replace those assumptions consistently.

The intended work includes the previous-feed field and persistence, current-cycle totals, the approved growth and feed data, count freshness, sample-based growth, and explanatory labels. Existing financial costs and stock-price rules were not redefined in your request; any downstream use of the new biomass will need to remain consistent with the approved result. No additional calculation or form changes are implemented by this report.
