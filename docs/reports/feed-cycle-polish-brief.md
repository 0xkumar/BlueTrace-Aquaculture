# Feed and Cycles report refinement — 1.7.17

Mode: Operate / Read. The user requests removal of the Overview Data notes disclosure, the exact caption **Based on Recorded Costs**, polished Feed/Cycles designs, and an updated APK. Implement within the selected Single statement visual system. The later design request extends the APK task; it does not cancel the copy/removal changes.

THESIS: Make feed quantities comparable and every cycle readable as a connected production-to-result statement.

OWN-WORLD: Preserve AquaTheme, Noto Sans, lagoon controls, cool white background, 14px white bordered report surfaces, tabular numbers and native Material navigation. This is a scoped recomposition inside the incumbent visual system; preserve DESIGN.md.

STORY: Overview → combined feed product quantities → the same breakdown per included cycle → expand a cycle → production facts and costs → chronological harvests → revenue → result. Preserve selection, regeneration, saving and PDF export.

FIRST VIEWPORT: Feed shows Feed Overview, clearly aligned product quantities with proportional product bars and a distinct total band; cycle breakdowns use the same product colors and row rhythm. Cycles opens the first cycle statement; other included cycles have compact expandable headers. Each cycle has a status, readable operational summary, compact production facts, colored cost rows, a harvest timeline, revenue rows and the same full-width result band as Overview. Internal rules group sections without nested cards. Large text stacks rows and facts, never clips figures. Native expansion is the signature interaction and retains state between tabs.

FORM: seed: none (pinned). Extend the user-approved Single statement and current AquaTheme. No new identity, imagery, dependency or accounting system. Preserve every requested cost, date, PL, DOC, FCR, partial/full harvest, count, quantity and revenue. A feed share is shown only for nonnegative reconciled quantities. Nursery allocations remain signed. Unsupported FCR remains unavailable; incomplete financial results remain Pending. Only the visible cost caption is shortened; semantic descriptions retain the recorded-only denominator. Remove Data notes from the app page, retaining PDF calculation disclosure.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance.

## Quality bar

The local UI/UX search verified Flutter constraint-based layout and stable-key guidance. The progressive-disclosure UX search returned no verified native match; expansion uses general native Material guidance and the installed Flutter component, with direct interaction tests.

First-cycle details are open by default; every subsequent cycle can be opened using a visible native chevron and accessible header. Verify collapse/reopen and tab state, 100-cycle selection, long product/pond names, empty feed/harvest records, signed quantities, restricted finances and large currency amounts. Capture actual Flutter widgets at phone 390×844, tablet 800×1100, landscape 844×390, and 320×568 at 2× text. This native scoped extension needs no web detector or new raster assets. Device/OS behavior is certified only if an Android device is available.
