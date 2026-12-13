# Native Reports

## Count immediately after Generate Report, arrow restored — 1.7.33

The user clarified that the count belongs directly beside the label, with the original forward arrow retained at the right edge. Generate Report and its number now flow together as inline text with a small proportional gap; large text wraps the count with the label. The arrow is restored. The count keeps its descriptive accessibility label and scales once with surrounding text. This supersedes the right-aligned count placement in 1.7.32. Review selected, Clear, empty-selection disabling and retry behavior are retained. Fresh Flutter captures are in `preview/report-inline-count-implemented/`.

## Selected count inside Generate Report — 1.7.32

The user requested the selected-cycle count beside the Generate Report label. The button now shows `Generate Report` at left and the live numeric selection total at right, replacing its arrow. The separate `N cycles selected` / `No cycles selected` line is removed. At zero, the button shows 0 and remains disabled. Review selected and Clear remain above it when the selection is nonempty; the count's accessibility label still describes cycles. Existing Retry report behavior, hidden selections, saved-report editing and Compact Groups styling remain in place. Phone, tablet, landscape and 2× text Flutter widget renders are preserved in `preview/report-button-count-implemented/`; no Android device installation was performed.

## Compact Groups on Choose Cycles and Purchase History — 1.7.31

The user approved Compact Groups on both pages and requested implementation and an updated APK. Approved browser references are preserved in `preview/compact-groups-implemented/reference/`. This supersedes the earlier oversized grouped-record appearance while retaining the existing app bars, native discovery/filter controls, Reports-home App teal and established workflows.

The two pages share white canvas/rows, #E6EEEC pond/date headers, #D6E0DF frames, #E6EEEC row separators, #075E73 actions, #102427 ink and #526568 supporting text. Group corners are 13px and gaps 16px. Pond/date headings are 15px bold; cycle/product names are 13px bold. Smaller metadata stays subordinate. Choose Cycles retains white year strips, native full-row CheckboxListTile controls with a 48px minimum, pale teal selected rows and white selected-count badges. Large text or narrow space stacks cycle status below its identity; pond names and metadata wrap. Folding and search/filter changes retain their prior selection contract and lazy rows.

Purchase History uses pale date headers, white column headings and rows, and a quiet #F0F5F4 footer for day totals. Product/category text is 13/10.5px, quantity/amount is 11/12px and total amounts are 13px. Column rows keep a 52px minimum and grow with content. Widths continue to be measured from full values; insufficient space uses labelled quantities/amounts rather than clipping or sideways scrolling. Existing Known prefixes, unavailable-price notes, two-decimal INR formatting, detail/edit routes and date/category/search semantics remain in force.

Native captures, the surface brief, provenance and exact palette evidence are in `preview/compact-groups-implemented/`. The focused 244-check suite covers Reports/accounting/PDF, purchase/history/stock and navigation; whole-app analysis is clean. Widget-render evidence does not certify Android OS insets, IME, TalkBack traversal, hardware gestures/performance or native share flows. Packaging and update compatibility against 1.7.30 are recorded in the 1.7.31 release evidence.

The independent finish review returned **ship** for the pinned Compact Groups areas and supplied native-widget matrix, with no material fixes. It checked all 12 source hashes, 20 capture hashes/dimensions and both approved references. Native controls, adaptive stacking and existing sample fixtures were accepted within the recorded scope.

## Current Reports home — App teal, 1.7.30

The user selected App teal from the colour-only alternatives and requested native implementation and an updated APK. The approved reference is preserved at `preview/reports-app-teal-implemented/reference/teal.png`. This supersedes the cobalt palette below and preserves the Workspace composition, Manrope, controls, saved metadata and existing report workflows.

`ReportsHomeStyle` now aliases existing AquaColors: primary #075E73, soft #D8EEF2, canvas #F7FAFA, white surfaces, ink #102427, supporting text #526568, outlines #D6E0DF and input outlines #809293. The wordmark icon, Create, saved-count fill/text, report icons, pond names, search focus/caret/selection, recovery actions and refresh indicator use these scoped roles. The search's enabled outline follows the existing input token and the approved preview. Global AquaTheme is preserved.

Native widget captures and release evidence live in `preview/reports-app-teal-implemented/` and `release/BlueTrace-1.7.30-*`. Device certification remains outside widget-renderer evidence.

The independent finish review returned **ship** at the approved colour/native-layout scope, with no material fixes. All eight renders and their current source/image hashes were checked. Exact pixel evidence confirms the approved eight-colour palette and absence of the earlier cobalt role colours. All 174 focused Reports/accounting/PDF/navigation checks pass and whole-app Flutter analysis is clean. PNG provenance is embedded and APK verification separately checks update compatibility against 1.7.29.

## Workspace composition — Cobalt original, 1.7.29

The user approved Cobalt Workspace from `preview/reports-fresh-designs-20261119/cobalt.png` and requested native implementation and an updated APK. This supersedes the older Reports home styling below. The approved Choose Cycles, filters, report results and PDF retain their established appearance and behavior.

The home uses bundled Manrope variable typography, cobalt #274DCD, #F5F7FC canvas, white surfaces, #142135 ink, #5B687B supporting text, #DDE3ED outlines and #E8EFFF fills. Tokens and component overrides remain local to the Reports home, including search selection and text-button colors. The native app bar retains Back and a centered BlueTrace wordmark. Reports and a compact Create action share the heading row; narrow large-text layouts stack them. Availability, a divider, Saved reports with a total badge, labeled name search and outlined saved records follow.

Saved records derive cycle and distinct pond scope from saved IDs and the current accessible catalog. Pond names update with the catalog; unavailable IDs are called out explicitly. Names wrap in full, dates expose full-date semantics, and menus retain Edit Report, Rename, Duplicate and Delete. Clearing a query and loading, retry, empty and no-results states remain usable. Saved rows build lazily, remain within a 720 logical-pixel maximum content width and scroll on short windows.

The pinned direction contract is in `cobalt-workspace-brief.md`. Actual Flutter captures, provenance and the bounded finish-review verdict are recorded in `preview/cobalt-workspace-implemented/`. Widget-renderer evidence covers phone, tablet, landscape, 2× text, search, recovery and long names. Android OS insets, IME, TalkBack, gestures and physical-device performance are outside this evidence because no connected device or usable AVD was available.

The independent finish reviewer returned **ship within verified scope**, with no outstanding findings after the local search-color correction. All 174 focused Reports/accounting/PDF/navigation checks pass and whole-app Flutter analysis is clean. Shipping PNGs carry source and rendering provenance. APK packaging and signing are verified separately in the 1.7.29 release evidence.

## Saved rows and selection interaction — 1.7.26

Saved report rows now show only the name and plain cycle count in dark AquaColors.ink text. Names use 14px semibold and counts use 14px regular; rows keep a 60px minimum and expand for wrapped names or system text scaling. Remove coloured count badges, icon tiles, timestamps and decorative chevrons. The options menu remains a separate native control for explicit management actions. This supersedes the compact row decoration described in older revision entries.

Choose Cycles keeps the approved Soft Lagoon appearance. Its page-level bulk action says Select All until every matching cycle is selected, then says Deselect All. The action applies to the current search/filter scope; the footer Clear action remains global. Saved reports open into a viewer whose Back action returns to Reports. Edit Report opens only when requested, with the saved settings restored. Detailed regression and native capture evidence is in `preview/reports-usability-fixes-implemented/`.

## Current Choose Cycles appearance — 1.7.25

The user's approved revised Soft Lagoon design supersedes the dark teal pond colours in the historical contract and revision entries below. Choose Cycles and Edit Report use a neutral #F1F4F5 canvas, #ACD0DB pond headers, #123F4D names/chevrons, #345965 metadata, #84AEBA heading dividers and #B7CDD3 group outlines. Neutral #F0F2F3 year strips separate white cycle rows; selected rows use #EAF6F8. Pond names are 18px bold, selected-count badges use the existing brand colour with white text, and groups have 20px gaps. The Generate action uses a left label and right arrow. These feature-local tokens live in `report_picker_design.dart`; global AquaTheme is preserved.

The approved reference is `preview/soft-lagoon-contrast-review/revised.png`. The native implementation keeps the existing Year Sections topology, native controls, lazy rows, selection semantics, open defaults, independent folds, search/filter restoration and fixed selection footer. Existing Soft Panels filters remain unchanged. An independent finish review returned **ship** within Flutter widget visual, sampled source and recorded regression evidence. Native captures and exact colour evidence are in `preview/choose-cycles-soft-lagoon-implemented/`; review scope and limits are in `soft-lagoon-review.md`.

## Direction contract

THESIS: Bring farmer-selected cycles together without changing pond records. Reproduce the reviewed Reports preview in Flutter, with search and Filters only on Choose Cycles.

OWN-WORLD: Use the existing AquaTheme, Noto Sans, lagoon action color, cool white surfaces, simple outlined icons and large touch targets. This extends the farmer app's existing visual system.

STORY: Reports beside Pond History → create or reopen a fixed selection → find/select cycles → generate dated results → optionally save, export or share. Status remains information on cycle rows, not a picker tab or sort.

FIRST VIEWPORT: The approved Year Sections direction places search and Filters together, then pond/cycle counts at the left and page-level Select All at the right. Pond bars use the exact original Option 1 Teal Bar colour (AquaColors.brand, #075E73), white pond names and chevrons, #D5E8ED block/count metadata, and #064C5C selected-count badges with white text. These values match the original reviewed Teal Bar preview. They contain no checkbox or bulk action. All ponds open initially; each can be collapsed independently. Search and applied filters reveal matching ponds. Other selection rebuilds preserve manual folds. Folding never changes selected cycle IDs. Open ponds show quiet year strips in descending stocking-year order, then individually selectable cycles with short cycle names, stocking day/month and plain status dots/labels. The full pond/cycle/year identity remains in checkbox accessibility labels. Keep the fixed selection/Generate footer; its count opens Review. Year strips and cycles build as individual lazy rows, including a single pond with a long history. Narrow or large-text layouts stack discovery controls and selected-count badges. Short viewports let discovery controls scroll with the cycle list. Filter Cycles uses the approved Soft Panels design: a pale app-background surface, white rounded stocking and scope panels, tinted date fields, a centered result summary and a full-width pill action showing the matching cycle count. The modal is fixed at 65% of the screen height; internal scrolling never drags the sheet or background. Its outer height includes the navigation safe area. The keyboard moves the sheet above itself, capping height only when less than 65% of a screen remains. Selection pages confirm with OK. From/To use a three-row wheel dialog centered in the app window with Cancel/OK. Select Ponds has no search: the date range sits on the left and matching pond count on the right in one line, without a Stocking Date label. Both use AquaColors.ink at regular weight. A small Select All action remains below. Block search remains available.

FORM: seed: none (pinned). User: “implement these features in my app” after reviewing the working preview at preview/reports-farmer-100; “just keep the Filters option”. Preserve that hierarchy and the native app's platform behavior.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance.

## Data contract

Scope all catalog, saved selections, generation and export to the farm selected by the existing dashboard identity rule. Generate from authorized saved cycle archives; retain signed nursery allocations, exclude reconciled duplicate harvest receipts, preserve unknown values, and withhold unsupported FCR/survival. Saved selections contain IDs, not copied totals. Existing Crop assignments and recording flows remain intact.

## Finish evidence

The independent native finish reviewer returned `ship` for the supplied widget visual/interaction and sampled code scope, with no material fixes. Phone, tablet and 2× text captures match the pinned topology. Android device certification is excluded: widget-renderer screenshots substitute for unavailable emulator captures, and native OS print/share, gestures and system insets still need device verification. Full app analysis, regression tests, isolated database checks and Android compilation are recorded in IMPLEMENTATION.md. Existing root design-system files are preserved.

At 2× text, the date wheel abbreviates month names and gives the four-digit year more width. Day/month/year still show only three rows; the selected full date stays above the wheels.

The reviewer rechecked the refreshed normal and 2× September date wheels and confirmed that abbreviated months, all four year digits, Cancel and OK are visible without overlap. Final bounded disposition remains `ship`.

## Choose Cycles refinement — 1.7.9

The updated phone capture shows the shorter search field, count between search and controls, wider/thinner Filters outline, and Select All at the row's right edge. The sheet remains at half the screen on phones, tablet and landscape. Large-text and landscape layouts use compact headers/footers and internal scrolling; local Material surfaces keep selected-choice backgrounds inside that viewport. Refreshed widget captures were visually inspected, and 103 Reports/PDF/navigation checks plus whole-app analysis pass. This review is limited to the Flutter widget renderer; physical-device certification remains outstanding.

## Filter hierarchy refinement — 1.7.10

The later refinement removes Clear filters from Choose Cycles and keeps Reset inside the popup. Filter Cycles remains the top title, separated from Stocked Between with a larger gap. Stocked Between uses AquaColors.ink at regular weight. Date fields are shorter, capped at a combined width of 320 logical pixels and stack at large text sizes. Neutral surfaces, quieter dates and the removal of repeated helper text make the section less crowded. Dark block/pond navigation labels and consistent outlined icons clarify Select Ponds. The fixed half-height modal and existing interactions remain in place. Refreshed widget-renderer captures were visually inspected; 104 Reports/PDF/navigation checks and whole-app analysis pass. Physical-device verification remains outstanding.

## Filter Cycles height and design exploration — 16 November 2026

The user's latest requirement supersedes the earlier half-height sizing: Filter Cycles opens at **65% of the screen height**, with its top edge around 35% down the screen. Preserve this height on the Blocks and Ponds subpages. Keep the bottom action visible while content scrolls, and cap the height to available space when the keyboard is open. Five interactive alternatives live in `preview/filter-cycles-concepts/`; no alternative visual style has been selected for the Flutter app yet. The Flutter height setting is updated independently of that choice. No APK was built for this exploration.

## Approved Soft Panels implementation — 1.7.11

The user chose Soft Panels and requested an APK update. The Flutter sheet now matches the selected preview's pale background, two white rounded groups, tinted From/To controls, block/pond navigation and full-width rounded lagoon action. The footer centers cycle/pond counts and the action says Show N cycles (singular for one). Blocks and Ponds retain staged selections, search, Back cancellation and OK confirmation; date controls retain the native floating wheel dialog. Large text stacks date fields and selection summaries; compact layouts keep the action pinned while content scrolls. The 65% height contract remains in force on every subpage.

All 104 focused Reports/PDF/navigation checks pass, including height, safe-area, keyboard, 2× text, landscape, filtering, Reset and dynamic action labels. Whole-app analysis reports no issues. Actual Flutter widget-renderer captures in `screenshots/` were reviewed against the chosen Soft Panels preview; this is widget evidence, not physical-device certification. APK update compatibility is recorded in the 1.7.11 release verification report.

## Centered dates and pond selection — 1.7.12

The user requested centered From/To date popups and removal of search from Select Ponds. Date popups now center horizontally and vertically in the app window, respecting safe areas and available keyboard space rather than following the tapped field. Pond selection shows the current matching pond count at the left and Stocking Date plus the range at the right. Both use larger, medium-tone text; the date label/range occupies two short lines for legibility. Cross-year ranges include both years. The small Select All action below selects every eligible pond, including offscreen items, and becomes Clear selection when all are selected. It follows the existing dates/block scope and retains staged OK confirmation and Back cancellation.

The 65% height and Soft Panels main page remain. On compact or large-text layouts, the pond summary and bulk action scroll with the choices so OK stays reachable. Tests cover both date endpoints at phone, tablet, landscape and 2× text sizes; bulk selection of 100 ponds; cancellation, confirmation and clearing; narrowed 50-pond scope; and empty results. All 107 Reports/PDF/navigation checks and whole-app analysis pass. Actual widget captures, including normal and 2× pond views and centered date wheels, were visually reviewed. Physical-device testing remains unavailable.

## Single-line pond summary — 1.7.13

The user's latest change reverses the summary: show only the date range at the left and the matching pond count at the right. Remove the Stocking Date label. Both values use dark AquaColors.ink and regular weight (w400). Each value stays on one line; scale-down fitting preserves full values within the row at narrow widths or larger system text sizes. Select All, centered date dialogs and the 65% sheet height remain. Updated normal and 2× text captures were visually reviewed; all 107 focused checks and whole-app analysis pass.


## Minimal Reports home and Edit Report — 1.7.19

The user chose Minimal from the three designs shown on 18 November 2026. The native Reports home now uses a white surface, compact outlined creation row, dated saved-selection list and a small latest-figures note. A menu on each row preserves rename, duplicate and delete; the edit action is now Edit Report. Narrow layouts with large text place the row date above its name to preserve readable words. The established AquaTheme, Noto Sans, native back behavior and the approved filter-sheet design remain authoritative.

Edit Report restores the saved cycle IDs plus stocking dates, block/pond selections and search text. A save callback preserves the report ID in the retained editor, including a report saved for the first time. The additive filter RPC supports cloud settings; servers without it use account/farm/report-scoped device metadata with server timestamp and cycle-list validation. Older reports restore IDs and begin retaining filters on their next save.

143 focused Reports/PDF/navigation checks, whole-app analysis and four isolated database suites pass. Native widget captures for phone, tablet, 2x text and restored filters were visually inspected; physical-device installation and OS PDF/share remain outside this validation. See `preview/reports-minimal-implemented/README.md` and the 1.7.19 release verification.

## Minimal withdrawn; compact Clarity review — 18 November 2026

The user rejected the implemented Minimal home and requested a return to Clarity with a shorter creation panel and shorter saved rows, plus alternative recommendations for review before implementation. The native source restores the preceding Reports home while retaining Edit Report and filter/search persistence. Three browser concepts live in `preview/reports-compact-clarity/`: Compact Clarity, Quick Create and Soft Clarity. These are unselected review alternatives. No compact Clarity style or replacement APK is shipped in this step. The 1.7.19 Minimal APK remains an archived build, separate from the reverted source.

## Approved Compact Clarity and smaller saved reports — 1.7.20

The user selected Compact Clarity, option 1, then requested a further reduction in saved-report size while making the entries easier to distinguish. The native home now uses the approved short teal creation panel, white action and compact availability line. Saved reports have a 60px minimum height at standard text size, 8px gaps, thin neutral outlines, strong names, small lagoon cycle-count badges and quieter saved/viewed dates. Cards expand with content and system text scaling. Narrow large-text layouts omit decorative icons to preserve readable names. Existing row menus and native navigation remain.

Edit Report and saved filter/search restoration are retained. Source and widget capture evidence are documented in `preview/reports-compact-clarity-implemented/README.md`. The earlier Minimal APK is superseded by the Compact Clarity release.

## Saved Reports heading and Choose Cycles exploration — 18 November 2026

The user approved the compact saved-report appearance and requested the heading **Saved Reports**. That exact label now appears in the native source; all five existing Reports home/edit widget tests pass. Choose Cycles has three interactive design candidates in `preview/choose-cycles-designs/`: Compact Cards, Pond Groups and Cycle Ledger. Compact Cards is recommended for continuity with Compact Clarity. These are unselected browser previews using fictional data. The native picker, approved filter sheet and existing release APK are unchanged by the design exploration. Browser interaction and responsive evidence, along with rendering provenance, are recorded in that directory's README and checks.json.

## Approved Pond Groups — 1.7.21

The user selected Pond Groups, option 2. The Flutter picker now implements the grouped panels, pond-level partial/all selection, year-aware cycle labels, compact status and stocking dates. Group selection affects only matching cycle IDs while retaining other selected cycles. Search/filter changes return results to the top. Standard layouts keep discovery controls above the list; large text and short windows let them scroll. Header and cycle rows build lazily even within long pond histories. Compact Clarity and Saved Reports remain on the Reports home, and Edit Report/filter restoration remains intact.

All 150 focused Reports/domain/PDF/navigation tests and whole-app analysis pass. Native widget-renderer captures at phone, tablet, landscape and 2x text sizes are recorded in `preview/choose-cycles-pond-groups-implemented/`, with phone and landscape visuals reviewed after the final changes. Physical-device verification remains outside this evidence. The 1.7.21 release includes the heading rename and selected picker design.

## Further Pond Groups alternatives — 18 November 2026

The user requested more designs within Pond Groups after the initial implementation. `preview/pond-groups-variations/` compares Compact Groups, Collapsible Groups and Cycle Tiles. These are unselected browser alternatives using the same search/filter/selection contract and fictional catalog. They explore shorter rows, independently collapsible ponds and a responsive selection grid. The shipped 1.7.21 Flutter source and APK remain the current approved implementation until a new choice is made. Preview evidence and provenance are recorded beside the comparison.

The user subsequently chose Collapsible Groups and requested a different visual style for the pond name. `preview/pond-name-styles/` compares Bold Title, Soft Label and Pond Icon within that chosen layout. Actual pond names stay unchanged. The name treatment is still under review; native source and APK remain at 1.7.21 during this refinement.

The user then redirected the refinement to the checkbox beside each pond name and requested alternatives to that control, rather than more name designs. `preview/pond-selection-controls/` compares Inside Pond, Header Button and Pond Menu within Collapsible Groups. Plain pond names and the top-level Select All action remain. Each proposed pond action affects only its matching cycles and preserves other selections. These are unselected browser previews; the native source and APK remain unchanged.

The next request removes the proposed per-pond Select all cycles actions and asks for a clear, visually appealing distinction between the pond bar and cycle rows. `preview/pond-header-hierarchy/` compares Teal Bar, Inset Cycles and Year Sections. All retain Collapsible Groups and individual cycle checkboxes, with no selection control on the pond bar. Page-level Select All remains under the earlier clarified scope. Header contrast, responsive layout and selection/filter interactions are checked in the browser. These are unselected review options; native source and APK remain at 1.7.21.


## Approved Year Sections implementation — 1.7.22

The user selected Year Sections and requested an update APK. This supersedes the previous per-pond bulk checkbox. Pond bars now only open or close independently, with a first-pond-open default. Dark pond headers, pale stocking-year strips and white/pale selected cycle rows reproduce the chosen hierarchy. Individual rows omit repeated years visually while retaining full accessible identities. Search and applied filters open matching groups; hidden and folded selected cycles remain selected. Page-level Select All, Review, Clear, Generate, Edit Report and saved filters retain their existing contracts.

All 150 focused Reports/domain/PDF/navigation tests pass, and whole-app Flutter analysis reports no issues. New interaction coverage verifies year ordering, absence of pond checkboxes, preserved folds across selection changes, hidden selections, restored filters and lazy rendering through a 100-year single-pond history. Phone, tablet, landscape and 2x-text captures come from the real Flutter widgets in `preview/choose-cycles-year-sections-implemented/`. The rendered views were visually reviewed against the approved Year Sections preview. No design exceptions were introduced. This evidence does not include physical-device installation or OS print/share certification. Release signing, package, version, live configuration and immutable build-input checks are recorded with the 1.7.22 APKs.


## Lighter pond bars and open defaults — 1.7.23

The user requested a lighter bar aligned with the app, plus all ponds open by default. Year Sections now uses the existing brandSoft fill, onBrandSoft names, brandStrong metadata/chevrons and white count badges. The year/cycle hierarchy and absence of pond-level selection controls remain. Every pond starts expanded, including offscreen groups; individual headers still collapse or reopen their own cycles without changing selections. Selection rebuilds preserve manual folds. Search and applied filters continue to reveal matching cycles.

All 150 focused Reports/domain/PDF/navigation checks and whole-app analysis pass. Updated interaction coverage reaches the last pond without opening its header, proving offscreen ponds also default open, and retains manual-fold and selection persistence checks. Native widget captures in `preview/choose-cycles-year-sections-soft-teal/` cover phone, tablet, landscape and 2x text. Phone and 2x-text visuals were reviewed; the updated palette retains high text contrast. APK verification records signing/update compatibility and immutable build inputs. Physical-device installation was not performed.


## Exact Option 1 colour correction — 1.7.24

The user clarified that the exact original Option 1 Teal Bar colour was required. The lighter #D8EEF2 substitution in 1.7.23 was incorrect for that request. The native header now uses #075E73, with the original white names/chevrons, #D5E8ED supporting text and #064C5C badges. Year Sections and all ponds open by default remain in place; collapse, selection and report behavior are unchanged.

The original Teal Bar preview source and PNG were checked against the corrected native Flutter capture. Both header-fill pixel samples are exactly #075E73; evidence is in `preview/choose-cycles-option-one-teal/colour-match.json`. The phone capture was visually reviewed. All 150 focused Reports/domain/PDF/navigation checks pass, and whole-app analysis reports no issues. This bounded colour correction introduces no design exceptions. The APK release checks signing and update compatibility against 1.7.23. Physical-device installation was not performed.
