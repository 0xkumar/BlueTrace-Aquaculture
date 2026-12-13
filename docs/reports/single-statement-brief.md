# Approved Single statement implementation — 1.7.15

Update: the user subsequently rejected the rupee-list fallback for incomplete costs. `recorded-cost-bar-brief.md` supersedes this document's chart-hiding rule for 1.7.16; the connected statement and Pending-result rules remain.

Mode: Operate / Read. The user selected **Single statement** from the Overview proposals and explicitly requested implementation and an update APK. This supersedes the previous separate numbered Overview cards. Feed, Cycles, report selection, save, and PDF actions retain their existing behavior.

The approved critique reference is `preview/cycle-report-refinement/statement-overview.png`; the approved incomplete-cost state is `statement-incomplete.png`. This is a scoped native Flutter extension of AquaTheme, implemented from the existing app and inspectable HTML proposal. No new visual system, generated raster, browser build, or web comp gate is introduced. Existing DESIGN.md and system tokens remain authoritative.

## Direction contract

Preserve Noto Sans, cool white background, lagoon actions, 14px bordered surfaces, Material controls, top Overview / Feed / Cycles tabs, and fixed Save selection / Download PDF actions. Compact summary cards pair an inline icon/label with kilograms. Where costs went has a regular 14px heading, a 12px segmented horizontal bar with narrow gaps, four category colors, and a compact two-column percentage legend. No Known costs label or expense-details link appears.

One connected white statement contains Production Details, four category-colored cost rows and production total; Revenue Details, side-by-side harvested biomass and FCR plus harvest revenue; and a full-width green/red Profit / Loss band with result and formula. Use internal dividers, aligned tabular amounts, and restrained weights. Stack rows, measures, result and actions when text or width requires it. Preserve Android navigation and existing report actions.

## Truth and availability

Use existing saved archives and calculations. Missing or inaccessible cost/revenue records show recorded subtotals and a neutral Pending result without a final profit amount; incomplete costs also suppress the cost chart and percentages. Running cycles show a neutral signed recorded balance to date. Complete results retain Profit, Loss, or Break-even. PDF uses the same result availability rules. Unsupported FCR remains unavailable. Do not change accounting, database, grants, or archive reconciliation.

## Quality bar and evidence

Match the approved statement topology, cost bar, spacing rhythm, paired revenue measures and result band. Check complete profit, loss, missing-only, mixed incomplete, restricted and running states. Validate phone 390×844, tablet 800×1100, landscape 844×390 and 320×568 at 2× text. Additional 390×1200 capture permits a whole-statement comparison, not a new device claim. Native Dart skips the HTML/CSS detector. Widget-renderer captures substitute for an unavailable connected device/emulator; OS gestures/insets and native print/share certification remain outside this evidence.
