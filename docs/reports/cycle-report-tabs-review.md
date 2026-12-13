Initial disposition: fix. Superseded by the bounded verdict at the end of this report.

## persistence

Pass. `docs/reports/PRODUCT.md`, `DESIGN.md`, and `cycle-report-tabs-brief.md` exist and describe this as a scoped, code-led extension. The implemented Noto Sans/AquaTheme system agrees with the incumbent documents; preserve those files and tokens. No approved generated comp, comp-led build state, or shipping raster is required for this extension. No HTML/CSS detector ran because the implementation is native Dart.

Evidence: opened all 15 required individual captures under `.impeccable/review/`: Overview, Feed, and Cycles at phone, tablet, 2× text, and landscape; plus the phone Overview results, harvest details, and revenue/result states. Each is valid Flutter widget-renderer output showing its named state. Reviewed the supplied composite boards, report tab/screen/domain/format/PDF source, focused widget-test source, and the sample PDF's first-page raster and four-page text extraction. Builder-reported validation is 119 report/navigation checks, the final 21 focused report/capture checks, and whole-app analysis without issues; this review did not rerun them.

## fidelity

| Element or promise | Assessment | Evidence |
| --- | --- | --- |
| TYPE | match | Incumbent Noto Sans scale, clear section weights, restrained numeric emphasis, and tabular figures. |
| MATERIAL | match | Flat native surfaces, 14px borders/radii, Material icons and controls; no imitation physical material. |
| GROUND | match | Cool white app background and white report surfaces retain the lagoon action color. |
| Three-tab navigation and fixed actions | match | Overview / Feed / Cycles stay near the top; Save selection and Download PDF remain fixed and reachable. Screen source retains existing save/export handlers. |
| Overview composition and content | match | Four-part “Where costs went” box, four production categories, biomass/FCR/revenue, and Profit / Loss; neither excluded label nor expense-detail link is present. |
| Feed and cycle breakdowns | match | Combined product kilograms and total, every cycle's product quantities and total; numbered cycle sections include stocking/harvest dates, PL, DOC, FCR, distinct harvest biomass/count, per-harvest sales, totals, and results. |
| Accessibility reflow | adaptation | Brief explicitly permits scrolling tabs at large text and stacked metrics/actions. The 320×568, 2× captures retain readable content and reachable actions without visible overlap; landscape uses the remaining scroll area. |
| Financial availability in cost distribution | contradicted | `cycle_report_tabs.dart:400–424` sums null categories as zero, permits a chart whenever the remaining sum is positive, and announces unavailable categories as “0.0 percent.” Aggregate category sums at `cycle_report.dart:389–403` can also conceal missing contributors from the chart. |
| FCR and provisional results | match | Completed ratios use recorded feed / total harvested biomass, combined FCR is weighted and withheld when any cycle lacks a completed ratio, partial/running values remain unavailable, and incomplete/running results carry provisional copy. |
| PDF coverage | match | Source and sampled four-page output include production, feed, every harvest, revenue/results, selection IDs, and data notes; source marks incomplete/running results provisional. |

## ceiling

Reached for the inherited native report system within the reviewed scope; no unused ornamental or motion device is required for this reading task. Native certification remains outside the evidence: no connected device/emulator was available, so these are widget captures, not Android/iOS device screenshots. System bars/insets, Back/edge-swipe gestures, OS text/appearance behavior, performance, and the native PDF/share sheet were not certified. The absent Back button in the root test harness is explained by the missing route below it; screen source retains `pageBackButton`.

## material_fixes

1. **Financial truth / accessibility — `apps/mobile_flutter/lib/features/farmer/reports/cycle_report_tabs.dart:70` and `:400–424`:** pass `report.incompleteCosts` into `_CostDistribution`; withhold the normalized bar and percentage semantics whenever costs are incomplete or any category is unavailable, show the available recorded amounts with a concise explanation that distribution is unavailable until missing costs are recorded, and never announce a null cost as zero. Keep the complete-data chart and the user's excluded label/link absent. Verify a positive-known-plus-null category and a mixed known/restricted selection, including semantics, then recapture the affected incomplete state at phone and 2× text for scoring.

## keep

Preserve AquaTheme and DESIGN.md, the three-tab hierarchy, complete harvest/feed coverage, unavailable FCR handling, provisional result disclosure, and the functional fixed save/export actions.

---

## verdict

1. **Resolved — incomplete cost distribution and percentage semantics.** `cycle_report_tabs.dart:70–73` now passes `report.incompleteCosts`; `:408–410` requires complete, available, positive, unsigned costs before rendering the bar and its percentage semantics. The affected phone captures visibly replace percentages with recorded currency amounts or “Not recorded” and explain why distribution is unavailable. The 2× text captures and additional amount views show the same treatment with wrapping labels and reachable fixed actions. The complete-data chart remains present in the refreshed captures.

Evidence: reopened all 15 original captures and all nine new required affected-state captures in `.impeccable/review/`; each is valid and shows its named state. Read the corrected source and the regression test covering missing-category, mixed complete/incomplete, and mixed complete/restricted selections at phone and 2× text with semantics enabled. Builder-reported validation is 120 report/PDF/navigation checks passing and clean whole-app analysis; this verdict pass did not rerun them. No regression attributable to this correction was observed in the supplied evidence.

## remaining

Clear for the single scored finding. This is a bounded verdict on that correction, not a new whole-surface review. The original widget-renderer scope and native limitations remain: device/OS gestures, system insets and appearance, performance, and native PDF/share behavior are not certified. DESIGN.md and existing tokens remain authoritative.

disposition: ship
