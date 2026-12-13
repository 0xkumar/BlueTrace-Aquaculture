# Native farmer Reports

The user explicitly authorized Flutter integration on 15 November 2026 after reviewing the Reports prototype. This supersedes the prototype's earlier preview-only delivery scope. This is an extension of the existing farmer app and AquaTheme, not a new visual identity.

Farmers choose a fixed set of accessible cycles in the dashboard's current farm, review combined recorded feed, expenses, harvest sales and balance, and optionally save that selection or export a dated PDF. The feature must remain usable with 100 ponds/cycles. Search, stocking dates, populated blocks and dependent pond choices reduce selection work.

The home shortcut belongs immediately after Pond History. Choose Cycles has search and Filters; no status tabs or sorting menu. The approved compact filter uses date cards, plain arrow navigation rows, staged in-sheet block/pond selection with OK, and a floating scrolling date dialog. See DESIGN.md for the pinned interaction contract.

Reports reuse authorized cycle history. Missing prices stay unknown. Nursery allocations remain signed and internal allocations cancel. Unsupported FCR/survival remain unavailable. Existing Crop assignments and all recording, inventory, history and sharing workflows are preserved.

Version 1 saves cycle IDs; it does not automatically add future matching cycles. Exporting and regenerating operate on these selected cycles' complete records. Cross-farm comparison and advanced charts/CSV are outside this integration.

As of 1.7.19, the approved Minimal home replaces the original introductory card. Saved selections also retain editor settings: stocking dates, block IDs, pond IDs and search text. These settings assist discovery; the selected cycle IDs still define the report. Edit Report restores both. Cloud persistence uses the additive saved-filter migration; until available, live mode retains settings on the current device under the existing account/farm identity. Historical filters cannot be recovered for reports saved before this metadata existed.

The user subsequently withdrew approval of the Minimal home on 18 November 2026. The native home has reverted in source while compact Clarity alternatives await selection. Edit Report and saved editor settings remain authorized and implemented.

The user approved Compact Clarity (option 1) on 18 November 2026, with a further request for smaller and more distinct saved-report rows. The native Reports home now follows that direction in 1.7.20. Edit Report and the fixed-selection/filter persistence contract remain unchanged.

The user then selected Pond Groups for Choose Cycles. Version 1.7.21 groups cycles by pond, with newest cycles first, years visible, and a pond checkbox that affects only currently matching cycles. Hidden selections remain part of the fixed selection until explicitly removed. The Reports heading is Saved Reports. Existing filters, report editing, generation and persistence contracts remain in force.

The user approved Year Sections for Choose Cycles and requested an APK update. Version 1.7.22 uses independently collapsible dark pond bars with cycles grouped by stocking year. It removes every pond-level bulk selection control; the page-level Select All and individual cycle checkboxes remain. Collapsing a pond changes visibility only. Hidden selections, Edit Report restoration of cycle IDs and filters, Compact Clarity, Saved Reports, generation and PDF behavior remain supported.

Version 1.7.23 responds to the user's lighter-colour and open-default request. Pond bars use the app's soft teal palette instead of dark ink. All ponds start expanded and can be collapsed independently. Selecting cycles preserves manually collapsed groups; collapsing never changes report membership. The existing Year Sections layout, saved settings and report workflows remain supported.

Version 1.7.24 corrects the pond bar to the exact original Option 1 Teal Bar colour, #075E73. This supersedes the lighter substitute introduced in 1.7.23. The existing Year Sections layout and all ponds open by default remain approved; collapsing a pond changes visibility only.

The user approved the revised Soft Lagoon preview on 19 November 2026 and requested implementation and an update APK. Version 1.7.25 supersedes the previous pond bar colours with stronger light lagoon headings, neutral year strips and lighter selection fills. It retains Year Sections, open defaults, independent collapse, fixed selected cycle IDs, saved filter restoration and the established Reports/PDF workflow. This is scoped to Choose Cycles and Edit Report; the rest of AquaTheme and existing Soft Panels filters are preserved.

Version 1.7.26 implements the user's Reports usability corrections. Saved rows display only the name and a plain cycle count, with management actions in the options menu. Select All toggles to Deselect All for the currently matching cycles while retaining selections outside the view; footer Clear remains global. Opening a saved report and pressing Back returns directly to Reports. Editing is an explicit action that restores the latest saved name, cycle IDs and discovery settings; generation from deliberate creation/editing still returns to its editor. Loading and retry states for opening saved reports do not expose an unintended editor.

The user selected Cobalt Workspace on 20 November 2026 and requested implementation with an updated APK. Version 1.7.29 replaces the Reports home with that approved direction: compact Create, accessible pond/cycle availability, a saved total, name search and outlined report cards. Each card shows its saved name, selected cycle count, distinct available ponds, current pond names and update date. Missing catalog cycles are identified as unavailable. Search filters saved names locally and is retained when returning from a report. This supersedes the earlier name-and-count-only home; the selection editor, saved filters, calculations, PDF and existing navigation remain supported.

The user subsequently chose App teal from the colour previews and requested an updated APK. Version 1.7.30 applies the existing app's teal and neutral tokens to the Reports home while retaining the Workspace layout and Manrope typography. The approved palette uses #075E73 actions, #D8EEF2 soft fills, #F7FAFA canvas, #102427 ink, #526568 supporting text, #D6E0DF card outlines and #809293 search outlines. This supersedes the cobalt palette only; existing Reports behavior remains in place.

The user approved Compact Groups for both Choose Cycles and Purchase History and requested an updated APK. Version 1.7.31 uses smaller 13px cycle/product names, pale pond/date headers, white rows, 13px corners and 16px gaps. Cycle controls retain a 48px minimum row and full native checkbox semantics; purchase rows retain a 52px minimum in column mode and expand into labelled values when needed. Pond/year ownership, independent folding, fixed cycle IDs, hidden selections, Select All scope, saved filters, report generation/PDF, purchase details/editing, complete quantities, two-decimal INR amounts and unknown-price handling retain their established behavior. The Reports home remains App teal.

Version 1.7.32 moves the live selected-cycle count into the Generate Report button, as requested. The separate count line is removed. Review selected, Clear, the disabled empty-selection state and existing report workflows remain available.

Version 1.7.33 corrects the count position after the user's clarification: the number sits immediately after Generate Report, and the original forward arrow is restored at the button's right edge.
