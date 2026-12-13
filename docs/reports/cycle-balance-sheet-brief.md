# Approved Cycle Balance Sheet

The user chose the “balanced one” after reviewing alternatives A / B / C, meaning **A — Balance Sheet**, and authorized implementation. The choice is announced explicitly in the implementation update. The approved reference is `preview/cycles-redesign-concepts/a-balance-sheet-full.png`; its first viewport is `a-balance-sheet.png`. This is a code-led native implementation within the established AquaTheme, not a new visual identity.

Mode: Operate / Read. Preserve Overview, Feed, report selection, account/farm access and export actions. Replace the Cycles accordion with one native cycle selector and a continuous statement for the selected cycle. Every included cycle must remain reachable, including100-cycle reports; selection and reading position survive tab changes.

THESIS: Read one cycle as a clear financial statement, with production and harvest sales together.
OWN-WORLD: Existing Noto Sans, cool ground, bordered white statement, pale facts band, right-aligned numbers and restrained lagoon totals.
STORY: Select cycle → stock facts → costs → dated harvests with biomass/count/FCR and revenue → totals → result.
FIRST VIEWPORT: Cycle selector, cycle identity/status/date range, four stock facts and the production ledger. Adapt to native available space and dynamic text; all further content scrolls above the existing export footer.
FORM: Follow alternative A's continuous document; no cycle accordions or separate duplicate harvest/revenue lists.
FINISH: Meaningful widget/PDF tests, phone/tablet/landscape/2× text captures, fresh independent finish review, and update-compatible APK artifacts. Preserve existing system documents.

## User's availability rules

- With no partial or full harvest records, show the literal ASCII **`-`** for Harvest, Revenue, Total Harvest and Total Revenue. Do not fabricate zero amounts or display empty-state paragraphs in these sections.
- While the culture is still running, show **`-`** for Profit / Loss, including a cycle with one partial and no full harvest. Retain that partial's real quantity, date, count and revenue. Show no provisional balance or apparent completed profit/loss.
- A cycle without harvests also has no reportable result, even if its closure flag is present.
- Completed cycles with harvests retain Profit / Loss; missing or inaccessible finances remain Pending and unknown costs remain Not recorded.
- Apply the same per-cycle presentation rule to the dated PDF. Do not change archive accounting, nursery allocations, combined Overview calculations or access.

Native widget-renderer screenshots are bounded visual evidence; physical-device / OS appearance, insets, gestures, print/share and performance require a connected device and cannot be certified by those captures.
