# Recorded-cost bar correction — 1.7.16

Mode: Operate / Read. The user reported that Where costs went differed from the approved UI and confirmed that the installed APK showed a list of rupee amounts with a missing-costs message. The 1.7.15 fallback hid the segmented bar whenever any selected cycle had incomplete costs. Restore the approved visual for the amounts that are recorded.

This supersedes the earlier chart-hiding rule in `single-statement-brief.md` and the chart portion of the incomplete HTML reference. Preserve the approved complete-data reference at `preview/cycle-report-refinement/statement-overview.png`, the connected Single statement, AquaTheme and existing DESIGN.md. Do not change production accounting, cost completeness flags, archive access, Feed/Cycles or PDF calculations.

## Direction and availability

Keep the regular Where costs went heading, 12px four-color segmented bar, narrow gaps and compact two-column legend at regular phone widths. Whenever nonnegative recorded costs have a positive total, show their bar and percentage shares, including when other costs are missing. Below the legend say: **Based on recorded costs only. Some costs are missing.** The denominator is the sum of available recorded category amounts, not an estimate of final costs. Accessibility must explicitly name this basis. A category with no recorded amount says Not recorded in both the visible legend and accessibility; it is not announced as zero or given an invented segment.

All-unknown costs remain unavailable, known zero costs have no fabricated percentage, and signed transfers retain their signed-amount explanation. Do not normalize negative costs into a positive bar. Incomplete final Profit/Loss stays neutral Pending, with recorded subtotals. No Known costs label or expense-details action is introduced.

## Quality bar and validation

Reproduce the user's reported mixed complete/incomplete selection and a missing-only category and mixed complete/restricted selection. Verify actual painted segment sizes and ratios, explicit recorded-only semantics, unknown labels, pending results, and absence of the obsolete missing-cost chart-unavailable message. Check phone 390×844, tablet 800×1100, landscape 844×390, and 320×568 at 2× text. Include a complete reference control and no-data/zero/signed regression cases.

The implementation is native Dart; no HTML/CSS detector or web comp gate applies. No new raster asset or design-system change is introduced. Widget-renderer captures are visual evidence; connected-device gestures, system insets and OS print/share remain outside the available evidence.
