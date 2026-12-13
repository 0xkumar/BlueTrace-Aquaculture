# Cycle Report tabs

Mode: Operate / Read. This is a scoped extension of the existing farmer report and AquaTheme.

## User requirements

Use three top tabs: Overview, Feed, Cycles. Overview includes a segmented “Where costs went” chart without a “Known costs” label or expense-detail action. Numbered sections show Production Details (Total Feed cost, PL & Transport, Treatment & Medicine, Other Expenses), Revenue Details (harvested biomass, FCR, harvest revenue), and Profit / Loss.

Feed Overview aggregates every feed product and total kilograms across the selected cycles. Each included cycle has the same product/quantity breakdown and its own total.

Every cycle has Production Details, Revenue Details with every distinct partial and full harvest, Revenue with per-harvest sale amounts and a total, and Profit / Loss. Production includes costs, stocking and all harvest dates, stocked PL, DOC, and FCR. Harvest details include biomass, count/kg, and FCR availability.

## Direction contract

Preserve the established Noto Sans type scale, lagoon action color, cool white background, 14px bordered report surfaces, Material controls, and fixed Save selection / Download PDF actions. Use restrained numeric emphasis, aligned figures, a four-part cost bar, and consistent numbered sections. Keep the three tab labels visible near the top; permit horizontal tab scrolling at large accessibility text sizes. Stack metrics and footer buttons where available width requires it. Cap the report width at 960 logical pixels.

The user provided the report overview reference and explicitly requested these tab contents. This is a code-led extension of that pinned composition, with no new visual identity or generated raster assets.

## Data and calculation contract

Reuse authorized saved cycle archives, financial grants, distinct-harvest reconciliation, and signed nursery allocations. Missing costs and inaccessible finances remain unavailable. Zero is displayed only when the saved ledger supports it. Results from incomplete/running cycles are labelled provisional. The cost bar and percentage semantics are shown only with complete costs and no unknown categories. Incomplete/restricted cases retain available currency amounts and an explanation instead of implying a complete distribution.

Completed-cycle FCR follows the existing `CycleOverviewSummary` convention: recorded feed / total harvested biomass, including every partial harvest. Combined FCR uses summed feed / summed harvested biomass only when every cycle has an available completed-cycle ratio. It is not an arithmetic mean. The final harvest row may show that completed-cycle FCR with an explanatory note. Partial-harvest and running FCR remain unavailable because the archives do not establish standing biomass. DOC uses the report timestamp for running cycles and the existing culture-origin/harvest-date rules for completed cycles.

PDF export includes the same production, feed, harvest, revenue, and result breakdowns, along with selection IDs and data notes. No schema change is required.

## Verification scope

Flutter widget-renderer captures cover 390×844 phone, 800×1100 tablet, 844×390 landscape, and 320×568 at 2× text. These are not device screenshots: `adb devices` found no connected device/emulator. Native OS PDF/share behavior remains outside this visual check. Native Dart UI does not use Impeccable's HTML/CSS detector. Existing design-system documents and tokens remain authoritative and unchanged.
