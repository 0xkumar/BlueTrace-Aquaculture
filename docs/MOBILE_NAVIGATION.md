# Mobile back navigation

The toolbar arrow and Android Back return to the previous screen when one
exists. When a page is opened directly or selected as a workspace tab, the
fallback destinations below apply. Bottom navigation switches tabs without
building a long history of tab selections.

| Screen | Back destination without previous history |
| --- | --- |
| Login; farmer, buyer or hatchery Home | Android asks “Close BlueTrace?”; Stay dismisses the dialog, Close app exits |
| Choose your role | Login |
| Farmer setup; buyer/hatchery application form | Choose your role |
| Buyer/hatchery application status | Choose your role |
| Join farm | Choose your role |
| Farmer Market, Calculator, Activity, Profile, Team, Add pond, harvest support | Farmer Home |
| Daily feed, survival, biomass, stocking density calculators | Calculator menu, retaining selected species |
| Calculator feeding chart | Close chart or system Back dismisses the chart, keeping calculator inputs |
| Farmer PL purchases | Farmer Home |
| New PL purchase; farmer purchase details | Farmer PL purchases |
| Stock pond | Farmer Home |
| Pond details | Farmer Home |
| Pond daily records, insights, seed provenance | Pond details |
| Hatchery Availability, PL purchases, Reviews, Profile | Hatchery Home |
| Hatchery purchase details | Hatchery PL purchases |

An application status opened from Buyer Home returns to Buyer Home using its
existing history. Going back from a submitted application does not withdraw it
or approve the account. Leaving an unfinished form may discard its unsaved
input. The pond boundary editor retains its existing discard-changes dialog.
Dialogs and selection sheets dismiss before the underlying page is navigated.
iOS and web keep their platform exit behavior; no programmatic exit is used.

Regression coverage: `apps/mobile_flutter/test/page_navigation_test.dart`
walks the registered route table and exercises system Back, toolbar Back,
caller history, onboarding, and explicit exit confirmation. Existing boundary
editor tests cover its separate Navigator route and unsaved changes.
