# Shrimp Farm Platform — Premium UI/UX & Colour System

## 1. Visual direction

The app should feel like a **premium operational product for modern aquaculture**, not like an agricultural government portal, generic fintech app, or colorful consumer dashboard.

The visual character should be:

**Clean + calm + trustworthy + data-focused + outdoor-friendly + modern.**

The strongest design direction is a **Deep Lagoon** identity: deep teal-blue as the core brand color, slightly cool neutral backgrounds, crisp dark typography, white cards, and semantic colors reserved for actual meaning.

Do not make green the main brand color. Green should continue to mean healthy, available, confirmed, or successful. Blue/teal is a much better brand anchor because it represents water and aquaculture while leaving green free for status communication.

The UI should get its premium quality from typography, spacing, alignment, hierarchy, and surface treatment. It should **not** depend on glassmorphism, neon effects, large shadows, excessive gradients, or decorative illustrations.

---

# 2. Final primary colour palette

| Design token                | Hex       | Purpose                                                             |
| --------------------------- | --------- | ------------------------------------------------------------------- |
| **Brand Primary**           | `#075E73` | Main buttons, active navigation, important links, selected states   |
| **Brand Primary Pressed**   | `#064C5C` | Button pressed state                                                |
| **Brand Highlight**         | `#0A7A86` | Gradient endpoint, selected visual accents                          |
| **Primary Container**       | `#D8EEF2` | Tonal buttons, selected cards, soft brand backgrounds               |
| **On Primary Container**    | `#12343C` | Text/icons over Primary Container                                   |
| **App Background**          | `#F7FAFA` | Main scaffold background                                            |
| **Card / Elevated Surface** | `#FFFFFF` | Pond cards, dialogs, sheets                                         |
| **Surface Low**             | `#F0F5F4` | Grouped sections and secondary panels                               |
| **Surface High**            | `#E6EEEC` | Stronger separation without shadows                                 |
| **Text Primary**            | `#102427` | Headings, key values, body text                                     |
| **Text Secondary**          | `#526568` | Supporting descriptions                                             |
| **Text Tertiary**           | `#637578` | Dates, metadata, low-emphasis text                                  |
| **Outline**                 | `#809293` | Input/control borders where the boundary communicates functionality |
| **Divider**                 | `#D6E0DF` | Decorative dividers and separators                                  |
| **Success**                 | `#0B6B45` | Healthy, available, matched, confirmed                              |
| **Success Container**       | `#D9F2E6` | Success chips/cards                                                 |
| **Warning**                 | `#8A4B00` | Stale count, attention required, unusual value                      |
| **Warning Container**       | `#FFF1CF` | Warning chips/cards                                                 |
| **Error / Destructive**     | `#B42318` | Delete, mismatch, failed validation                                 |
| **Error Container**         | `#FDE3DF` | Error message background                                            |
| **Information**             | `#1D5FBF` | Neutral informational messages                                      |
| **Information Container**   | `#E6F0FF` | Informational banners                                               |

This should be the app's permanent color foundation.

---

# 3. The brand gradient

Use exactly one branded gradient:

**Deep Lagoon Gradient**

`#075E73 → #0A7A86`

Direction: approximately **135°**, darker at the upper-left and lighter toward the lower-right.

Use it only on high-level brand moments such as onboarding, an optional farm-summary header, or carefully selected promotional/empty-state illustrations.

Do **not** put this gradient on normal buttons, input fields, pond cards, warning banners, marketplace cards, or every page header.

The interface should be approximately **90% neutral surfaces and 10% meaningful colour**.

That restraint is what will make the teal feel premium.

White text over both gradient endpoints remains above roughly 5:1 contrast, so it can safely support normal white text when implemented without introducing a lighter midpoint.

---

# 4. Contrast verification

I checked the main proposed combinations mathematically.

| Combination                               | Approx. contrast |
| ----------------------------------------- | ---------------: |
| `#075E73` on white                        |       **7.35:1** |
| `#102427` on `#F7FAFA`                    |      **15.35:1** |
| `#526568` on `#F7FAFA`                    |       **5.85:1** |
| `#637578` on `#F7FAFA`                    |       **4.60:1** |
| Success text on Success Container         |       **5.55:1** |
| Warning text on Warning Container         |       **6.07:1** |
| Error text on Error Container             |       **5.39:1** |
| Information text on Information Container |       **5.31:1** |
| Functional outline against white          |       **3.09:1** |

WCAG AA calls for at least 4.5:1 for normal text and 3:1 for meaningful UI graphics/components. It also explicitly requires that colour not be the only method used to communicate meaning.

This means statuses must appear as combinations such as:

**✓ Confirmed**, **⚠ Count outdated**, **! Weight mismatch**, **☁ Not synced**

rather than as green, amber, or red dots alone.

---

# 5. Typography

Use the **Noto Sans family** as the primary type system.

This is preferable to a purely fashionable Latin typeface because your product already anticipates English, Telugu, Tamil, Hindi, Bengali, Odia, and Malayalam. A Noto-family strategy lets the localized interfaces retain a consistent visual character.

Use corresponding Noto script families where required.

| Style           | Size / line height | Weight | Typical use                                   |
| --------------- | ------------------ | -----: | --------------------------------------------- |
| Hero KPI        | `32 / 38`          |    700 | Biomass, today's feed, major financial figure |
| Screen heading  | `24 / 30`          |    700 | Pond A, Daily Records                         |
| Section heading | `20 / 26`          |    700 | Today's Feed, Pond Applications               |
| Card title      | `17 / 24`          |    600 | Pond cards, buyer name                        |
| Body            | `16 / 24`          |    400 | Standard interface copy                       |
| Label           | `14 / 20`          |    600 | Form labels, buttons, tabs                    |
| Supporting text | `14 / 20`          |    400 | Descriptions and secondary metrics            |
| Metadata        | `12 / 16`          |    500 | Dates and timestamps only                     |
| Numeric input   | `28 / 34`          |    700 | Feed quantity, weight, price                  |

Do not build the app around 12–13 px text. This app will frequently be used outside and sometimes on inexpensive displays.

For financial, count, feed, biomass, and other operational numbers, enable **tabular figures** so digits stay aligned when values change.

---

# 6. Spacing system

Keep the blueprint's 8-point rhythm while allowing a 4-point micro-unit.

| Token | Size |
| ----- | ---: |
| Micro |    4 |
| XS    |    8 |
| S     |   12 |
| M     |   16 |
| L     |   24 |
| XL    |   32 |
| XXL   |   40 |

Use approximately **20 px horizontal screen padding** on normal modern phones and reduce to 16 px on particularly narrow devices.

Cards should normally have 16 px internal padding.

Leave 24 px between major page sections.

Leave 12 px between related controls.

This amount of breathing room is one of the biggest differences between an amateur-looking interface and a professional one.

---

# 7. Shape language

Use a consistent family rather than randomly rounding everything.

| Component             |         Radius |
| --------------------- | -------------: |
| Main cards            |             16 |
| Buttons               |             12 |
| Input fields          |             12 |
| Bottom sheets         | 24 top corners |
| Dialogs               |             20 |
| Status chips          |      Full pill |
| Small icon containers |          10–12 |

Do not use huge 24–32 px radii everywhere. It makes operational software look toy-like.

---

# 8. Shadows and elevation

Normal cards should **not** rely on shadows.

Use a white or tonal surface with either subtle surface contrast or a thin divider/border.

Reserve shadows for genuinely floating objects such as a bottom sheet, modal dialog, floating action element, or temporary overlay.

When a shadow is necessary, it should be soft and low opacity. The user should perceive separation without consciously noticing a shadow.

Flutter's modern Material 3 color model also supports tone-based surface containers rather than depending on tint overlays for elevation.

---

# 9. Buttons

The primary CTA should be a solid `#075E73` filled button with white text.

Normal primary buttons should be **52–56 px tall**.

Secondary actions should use either a tonal Primary Container background or an outlined style.

Text-only buttons are for tertiary actions such as Cancel, Learn more, or How calculated?

Destructive actions should become red only where the action is genuinely destructive.

Examples:

`Save Feed` → filled teal
`View Details` → tonal or outlined
`Call Buyer` → outlined
`Withdraw Request` → red text or red tonal treatment
`Delete Pond` → destructive red

Never place two equally dominant filled buttons beside each other.

Android guidance recommends a minimum 48×48 dp interactive area. Apple recommends 44×44 pt. For this farm environment, using **48 as the absolute minimum and 52–56 for common actions** is the better choice.

---

# 10. Form fields

Standard form fields should be approximately 56 px high.

Numeric operational fields can be 60–64 px because quantity is the main interaction.

Use persistent labels above or within the field structure. Do not rely entirely on disappearing placeholders.

For example:

**Feed quantity**

`[       15.4        ] kg`

The value should visually dominate the unit.

Errors should appear directly below the affected field with an error icon and descriptive text.

An unusual-but-valid value should use amber and say something such as:

**⚠ This quantity is higher than usual. Save anyway?**

That must look different from a validation error that prevents saving.

---

# 11. Icons

Use one icon family across the entire product.

For Flutter, use **Material Symbols Rounded** or one equivalent coherent icon set.

Use approximately 20 px icons inside controls and 24 px for navigation.

Prefer outline icons in normal states and filled icons for selected navigation items.

Do not mix cartoon icons, thin line icons, filled icons, emoji, and illustrations in operational pages.

---

# 12. Farmer home screen

The farmer Home screen should be built around the pond rather than generic dashboard widgets, exactly as your product architecture intends.

The visual order should be:

| Area              | Design                                         |
| ----------------- | ---------------------------------------------- |
| Top               | Greeting + farm selector + notification icon   |
| Attention         | Only appear when action is required            |
| Farm summary      | Compact totals, not a huge analytics dashboard |
| Ponds             | Primary content                                |
| Quick tools       | Add Pond, Calculator, Buyers, Hatcheries       |
| Bottom navigation | Home, Market, Calculator, Activity, Profile    |

The attention area should disappear entirely when everything is normal.

Example:

**2 ponds need attention**
Count update required for Pond C and Pond F
`Review`

Do not permanently display empty warning areas.

---

# 13. Pond cards

Pond cards will define the visual personality of the product.

Recommended composition:

**Pond A**
Vannamei · DOC 42

**86.4 kg**
Today feed

Latest count **56** · 3 days ago
Estimated biomass **2.7 t**

`+ Add Feed`     `Open Pond →`

Use a white background, 16 px radius, no strong shadow, and a thin separator or tonal boundary.

The pond name and Today Feed number should be the strongest elements.

Do not turn every statistic into a separate coloured tile.

A stale pond should gain a warning row:

**⚠ Count update needed · 9 days old**

Do not recolor the entire card yellow.

---

# 14. Pond detail

The Pond Detail screen should remain extremely simple.

Top:

**Pond A**
Vannamei · DOC 42

Latest count 56 · 3 days ago
Today feed 86.4 kg

Then present large, clean navigation cards for:

**Daily Records**
Feed and pond applications

**Pond Insights**
Biomass, growth, FCR, cost and value

**Harvest**
Only when relevant

Avoid turning this screen into another analytics dashboard.

---

# 15. Daily Records — most important UI

This deserves the highest design priority because it is your highest-frequency operational screen. Your blueprint also identifies Daily Records as the most important farmer page.

The screen should look calm even if a farmer makes several entries.

Use this hierarchy:

**Pond A**                                      **DOC 42**
Thu, 10 Sep

### Today's Feed

**Feed 1**
15.4 kg
Cumulative 15.4 kg

**Feed 2**
20.6 kg
Cumulative 36.0 kg

**Feed 3**
`+ Add feed`

`+ Add another feeding`

**Today's total                           36.0 kg**

### Pond Applications

Probiotic
2 kg · ₹1,250

Minerals
10 kg · ₹800

`+ Add application`

### Latest Count

**56 count**
Sampled 3 days ago

`Update Count`

Feed, applications, and count must feel like separate visual groups even though they share one page.

The cumulative feed figure should update immediately after entry instead of waiting for a network response.

---

# 16. Feed-entry interaction

Do not navigate to a large complicated form for a simple feed quantity whenever avoidable.

Tapping `Add Feed` should preferably open a focused bottom sheet:

**Feed 3**

Feed product
GrowMax 2P ▼

Quantity
**[ 18.0 ] kg**

After this entry
**54.0 kg today**

`Save Feed`

The number keypad should open automatically.

After save, dismiss the sheet and update the Daily Records total.

This will make frequent entry feel dramatically faster.

---

# 17. Sync and weak-network UI

This deserves special design treatment because your blueprint explicitly requires offline tolerance.

Use small persistent status indicators:

**✓ Saved**

**↻ Syncing**

**☁ Not synced**

If the network disappears, show a compact banner:

**Offline — new farm records will sync when your connection returns.**

Do not use frightening red error styling simply because connectivity is temporarily unavailable.

Critical buyer deals and final harvest confirmations must visually distinguish local action from server-confirmed action.

---

# 18. Pond Insights

The screen should begin with **one primary metric**, not a wall of equal KPI cards.

Recommended hero:

**Estimated Biomass**
**2.73 t**

Using latest count 56
Sampled 3 days ago

`How calculated?`

Then group supporting numbers into clearly named sections:

| Section    | Metrics                                    |
| ---------- | ------------------------------------------ |
| Growth     | ABW, daily growth, weekly growth           |
| Feed       | Today feed, average feed, total feed       |
| Efficiency | FCR if available                           |
| Financial  | Feed cost, applications, total expenditure |
| Value      | Estimated stock value                      |

Use only two charts initially: Daily Feed Trend and Count/ABW Trend.

Do not create multi-coloured charts. Use primary teal for the main series, a lighter teal for secondary comparison, neutral grid lines, and semantic colors only when the chart itself represents status.

---

# 19. Calculated values

Every estimate must visibly look like an estimate.

Use labels such as:

**Estimated Biomass**

**Estimated Stock Value**

**Estimated surviving shrimp**

Never visually remove the word “estimated” and leave users with an apparently exact number.

`How calculated?` should open a small bottom sheet explaining the input values and formula.

This directly supports the explainability principle in your product design.

---

# 20. Buyer marketplace

Buyer cards should emphasize trust, freshness, and relevant pricing rather than decorative branding.

Recommended layout:

**Kumar Sea Foods**          ✓ Verified
Visakhapatnam

Vannamei · Tiger
Spot + delayed payment

**₹410/kg** for Count 40
Updated today · 10:20 AM

★ 4.6 · 38 completed reviews

`View Prices`       `Call`

Make **price freshness** highly visible.

If stale:

**⚠ Prices last updated 2 days ago**

Do not simply change the timestamp from green to amber without the warning text.

---

# 21. Filters

Marketplace filters should appear as horizontally scrollable filter chips or a filter bottom sheet.

Selected filter chips can use `#D8EEF2` with `#12343C` text.

Avoid making every chip fully teal because a row of saturated buttons becomes visually noisy.

---

# 22. Deals

Deals should use a visibly understandable state system.

For example:

**Buyer request pending**
Waiting for Kumar Sea Foods to respond.

Or:

**✓ Deal confirmed**
Both you and Kumar Sea Foods accepted this deal.

Or:

**Request withdrawn**

Never expose internal state names such as `MUTUAL_PENDING` or `HARVEST_RECONCILIATION`.

If an active deal prevents the farmer from selecting another buyer, disable the conflicting action and explain the reason immediately rather than showing an error only after form completion.

---

# 23. Harvest reconciliation

This is one place where visual comparison matters.

Use rows rather than dense tables:

**Count**
Farmer **40**                    Buyer **40 ✓**

**Weight**
Farmer **3,820 kg**             Buyer **3,780 kg !**

**Price**
Farmer **₹410/kg**              Buyer **₹410/kg ✓**

Then show:

**⚠ Weight does not match**
The two submissions differ by 40 kg.

`Edit my submission`

The mismatching row can use a pale error or warning background, but must also include an icon and explanatory text.

---

# 24. Hatchery marketplace

Use the same visual language as buyers so the app remains one product.

Availability should look like:

**✓ Vannamei — Available**

**Unavailable — Tiger**

Do not use a green/red dot without text.

Seed agreements should use the same confirmation and status patterns as buyer deals.

---

# 25. Calculator

Avoid making Calculator resemble a spreadsheet.

Use a two-option segmented control:

**Recommended Feed | Estimate Biomass**

Then one vertical form.

The answer appears in a strong result card:

**Recommended daily feed**

**126 kg/day**

Biomass 3,600 kg
ABW 20 g
Feed ratio 3.5%

`How calculated?`

Keep advanced assumptions collapsed unless requested.

---

# 26. Activity screen

Use a chronological timeline.

**Today**

Feed 1 · 15.4 kg
Ravi · 8:12 AM

Feed 2 · 20.6 kg
Ravi · 12:37 PM

Probiotic · 2 kg
Manager · 4:05 PM

Use tiny brand-coloured icons, not coloured backgrounds on every row.

Unread or action-required items can gain a subtle Primary Container background.

---

# 27. Bottom navigation

The farmer navigation should remain:

**Home · Market · Calculator · Activity · Profile**

Use five items maximum.

Active item: filled/strong icon in Primary `#075E73`, with matching label.

Inactive item: `#637578`.

Do not use a large pill background behind every active item. A small tonal indicator is acceptable, but keep the navigation visually quiet.

---

# 28. Alerts and status components

Create one shared status component for the entire product.

| Type        | Icon             | Colour treatment                        |
| ----------- | ---------------- | --------------------------------------- |
| Success     | Check circle     | Green text/icon + pale green background |
| Warning     | Warning triangle | Amber text/icon + pale amber background |
| Error       | Error outline    | Red text/icon + pale red background     |
| Information | Info             | Blue text/icon + pale blue background   |
| Offline     | Cloud off        | Neutral/dark text + neutral container   |
| Syncing     | Sync             | Primary teal                            |

This prevents individual feature developers from inventing new colours and patterns.

---

# 29. Loading states

Use skeletons for full-page loading rather than blocking spinners.

A spinner can still appear inside a Save button while a specific action is submitting.

For safe daily farm entries, optimistically update the visible UI and show `Syncing`.

For financial and contractual operations, wait for authoritative server confirmation before displaying success.

---

# 30. Empty states

Empty states should contain one explanation and one obvious next action.

Example:

**No ponds yet**

Create your first pond to start recording feed, applications, count and growth.

`Add Pond`

Avoid large cartoon illustrations that consume most of the screen.

A small minimal water/pond motif is fine.

---

# 31. Motion

Animation should make the UI feel responsive rather than entertaining.

Use approximately 150–220 ms transitions for controls, sheets, selection changes, and saved-state feedback.

Numbers can subtly transition when totals update.

Bottom sheets may use a slightly longer 250–300 ms entrance.

Avoid bouncing cards, excessive spring animation, animated gradients, floating particles, or dashboard counters constantly moving.

---

# 32. Haptics

Use light haptic feedback for successful high-frequency actions such as adding feed.

Use stronger confirmation feedback sparingly for high-consequence actions such as confirming a harvest.

Never substitute haptics for visible feedback.

---

# 33. Accessibility and outdoor usability

Design above bare-minimum accessibility because farm conditions make ordinary usability harder.

The Android minimum touch target is 48 dp and Apple's common target is 44 pt; your app should generally use 48 dp minimum and larger controls for frequent actions.

Normal text should remain at or above WCAG's 4.5:1 contrast standard, while meaningful control boundaries and icons should maintain at least 3:1.

Layouts should tolerate enlarged text instead of clipping labels or numbers. WCAG guidance expects text enlargement without losing content or functionality.

Therefore avoid pale grey body copy, tiny secondary buttons, colour-only states, fixed-height text containers, thin icon strokes, and small charts.

---

# 34. Flutter / Material 3 implementation

Build this design on **Material 3 architecture**, but do not allow the application to look like untouched default Material widgets.

Flutter currently uses Material 3 by default, and its `ColorScheme` model is designed around primary/secondary/tertiary roles plus tone-based surfaces and containers.

Recommended core mapping:

| Flutter ColorScheme role | Value     |
| ------------------------ | --------- |
| `primary`                | `#075E73` |
| `onPrimary`              | `#FFFFFF` |
| `primaryContainer`       | `#D8EEF2` |
| `onPrimaryContainer`     | `#12343C` |
| `secondary`              | `#536C70` |
| `tertiary`               | `#4B61A8` |
| `surface`                | `#F7FAFA` |
| `surfaceContainerLowest` | `#FFFFFF` |
| `surfaceContainerLow`    | `#F0F5F4` |
| `surfaceContainerHigh`   | `#E6EEEC` |
| `onSurface`              | `#102427` |
| `onSurfaceVariant`       | `#526568` |
| `outline`                | `#809293` |
| `outlineVariant`         | `#D6E0DF` |
| `error`                  | `#B42318` |
| `onError`                | `#FFFFFF` |
| `errorContainer`         | `#FDE3DF` |

Lock these approved brand values into your theme rather than letting every screen choose colours independently.

Dynamic device colouring should not overwrite business-semantic colours such as warnings, confirmed transactions, harvest mismatches, stale counts, or brand identity.

---

# 35. Dark mode

Do **not** make dark mode the first redesign priority.

Most farmer use is likely to benefit more from a polished, bright, high-contrast theme outdoors.

A later night-friendly theme can use:

| Role                 | Dark value |
| -------------------- | ---------- |
| Background           | `#071619`  |
| Card                 | `#0C2024`  |
| Primary text         | `#EAF3F3`  |
| Secondary text       | `#B6C9C9`  |
| Primary              | `#76D6E3`  |
| On Primary           | `#00363F`  |
| Primary Container    | `#0D4F5B`  |
| On Primary Container | `#CAF3F6`  |

Do not simply invert the light theme.

---

# 36. Admin Console

The desktop Admin Console should use the same typography and token system but become more information-dense.

Do not use the Lagoon gradient as a large dashboard background.

Use white and neutral surfaces, compact tables, dark text, teal primary controls, semantic chips, and strong alignment.

The mobile app should feel approachable.

The Admin Console should feel precise.

Both should unmistakably belong to the same brand.

---

# 37. What to remove from the existing UI if present

| Remove                                        | Replace with                              |
| --------------------------------------------- | ----------------------------------------- |
| Large colourful dashboard tile grids          | Neutral cards with one clear hierarchy    |
| Strong shadows everywhere                     | Tonal surfaces + thin borders             |
| Several blue/green brand shades used randomly | Central design tokens                     |
| Gradients on every CTA                        | Solid primary buttons                     |
| Tiny grey labels                              | Higher-contrast 14–16 px text             |
| Green as general decoration                   | Green only for meaningful positive states |
| Red for ordinary warnings                     | Amber warning system                      |
| Colour-only status dots                       | Icon + label + colour                     |
| Dense multi-column forms                      | Single-column mobile forms                |
| Constant full-screen loading                  | Skeletons and inline progress             |
| Multiple icon styles                          | One rounded icon family                   |
| Permanent dashboard warnings                  | Conditional attention strip               |
| Charts for every KPI                          | Numbers first, only useful charts         |
| Heavy visual decoration                       | Strong typography and spacing             |

---

# 38. The final visual identity

When a farmer opens this product, the interface should communicate:

**“I immediately know which pond needs attention.”**

When entering feed:

**“This takes seconds.”**

When looking at biomass or costs:

**“I understand what this number represents.”**

When a buyer or harvest state changes:

**“I know exactly what happened and what I need to do.”**

And visually, the application should feel calm enough that the user notices the **farm information before the interface itself**.

That is the correct definition of a premium UI for this product.

The winning formula is:

**Deep Lagoon teal + cool off-white surfaces + strong charcoal typography + large numeric hierarchy + minimal shadows + restrained gradients + spacious cards + semantic status colours + exceptionally simple data entry.**

Do not chase visual trends.

Build a coherent system and apply it relentlessly across Farmer, Manager, Buyer, Hatchery, and Admin experiences.
