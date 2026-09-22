# Shrimp Farm Management Platform — Complete Product & Engineering Blueprint

**Document purpose:** Start-to-finish blueprint for designing, building, testing, launching, and scaling the shrimp farm management application described by the product owner.

**Document version:** 1.0  
**Prepared:** September 2026  
**Primary platforms:** Android first, iOS supported, web-based Admin Console  
**Primary users:** Farmers/Owners, Farm Managers/Workers, Buyers, Hatcheries, Platform Admin

---

# 1. Product Vision

Build a clean, easy-to-use shrimp farm management platform that helps a farmer manage one pond or many ponds without needing to personally inspect every pond every day.

The app must make it easy to:

- Record daily feed by pond.
- Record minerals, probiotics, BKC, salt, and other pond applications.
- Track shrimp count/size sampling.
- Estimate biomass, feed requirements, growth rate, FCR, expenditure, shrimp value, and revenue.
- Track farm activity performed by managers/workers.
- Discover buyers and their current count-wise shrimp prices.
- Confirm farmer-buyer deals inside the app.
- Reconcile harvest quantity/count/price between farmer and buyer.
- Discover hatcheries and current seed availability.
- Record hatchery purchases and connect stocked seed directly to a pond.
- Review buyers and hatcheries.
- Give the platform owner an Admin Console to manage market prices, feed master data, default pond applications, users, reports, moderation, and business rules.

The product should work equally well for:

1. A single farmer with one pond.
2. A farm owner with many ponds.
3. A farm with workers and one or more managers.
4. A buyer purchasing Vannamei, Tiger shrimp, or both.
5. A hatchery selling Vannamei, Tiger shrimp, or both.

---

# 2. Core Product Principles

## 2.1 Pond-first navigation

The pond is the central operating unit for farmers.

A farmer should be able to open the app, see all ponds immediately, select a pond, and then perform the most common operations with very few taps.

## 2.2 Fast daily data entry

Daily farm entry must be extremely quick.

A farmer or manager should not have to repeatedly type common data such as:

- Application names.
- Feed brands/products.
- Units.
- Pond names.
- Shrimp species.
- Common feed session labels.

Use defaults, recent selections, searchable pickers, smart suggestions, and remembered user-specific items.

## 2.3 Simple interface, powerful calculations

The app may perform sophisticated calculations in the background, but users should see simple results such as:

- Today's feed.
- Feed so far.
- Average daily feed.
- Latest count.
- Estimated biomass.
- Estimated survival.
- FCR.
- Daily growth.
- Weekly growth.
- Total cost.
- Estimated shrimp value.
- Expected/confirmed revenue.

## 2.4 Calculations must be explainable

Every calculated value should expose a small "How calculated?" link or info icon.

Example:

> Estimated Biomass = Estimated Shrimp Population × Average Shrimp Weight

Do not show unexplained financial or biological estimates.

## 2.5 Historical records should not silently change

If the platform owner changes a feed price tomorrow, yesterday's cost must not change.

Therefore, all transactions must store a **price snapshot at the time of entry**.

The same rule applies to:

- Feed prices.
- Application prices.
- Buyer price agreed during a deal.
- Hatchery seed price.
- Shrimp market/count price used for historical valuation.

## 2.6 Mobile-first and low-friction

Farm workers may use the app outdoors with:

- Bright sunlight.
- Wet hands.
- Weak mobile signal.
- Lower-cost Android devices.

Therefore:

- Use large tap targets.
- Use high contrast.
- Avoid dense forms.
- Support draft/offline-friendly entry where practical.
- Minimize typing.
- Autosave safely.
- Clearly show sync status.

---

# 3. Recommended Technology Stack

This architecture is recommended because it gives the product a strong mobile experience, a relational database suitable for farming/transactional data, secure role-based access, notifications, file storage, and an efficient path to MVP.

## 3.1 Farmer/Buyer/Hatchery Mobile App

### Framework: Flutter

Use **Flutter stable** with Dart.

Why Flutter:

- One mobile codebase for Android and iOS.
- Strong performance.
- Consistent UI across devices.
- Excellent custom UI capability.
- Good support for forms, charts, localization, camera, phone links, push notifications, and offline storage.
- Android can be prioritized without abandoning iOS.

As of September 2026, Flutter documentation reflects the 3.47 stable generation. Pin the exact Flutter SDK version in CI instead of allowing automatic upgrades.

Recommended supporting packages/categories:

- `flutter_riverpod` — state management.
- `go_router` — navigation/routing.
- `freezed` + `json_serializable` — immutable models and JSON mapping.
- `supabase_flutter` — authentication/database/storage client.
- `firebase_messaging` — push notifications.
- `flutter_local_notifications` — foreground/local notification handling.
- `drift` or `isar` — optional local persistence/offline queue.
- `intl` — date/number formatting and localization.
- `fl_chart` — lightweight charts if needed.
- `url_launcher` — call buyer/hatchery.
- `image_picker` — future evidence/images.
- `connectivity_plus` — connectivity awareness.

Do not install packages only because they are popular. Keep the dependency list controlled.

## 3.2 Backend

### Primary backend: Supabase

Use:

- PostgreSQL database.
- Supabase Auth.
- Row Level Security (RLS).
- Supabase Storage.
- Supabase Realtime where needed.
- Supabase Edge Functions for secure server-side business logic.
- Scheduled jobs/cron where needed.

Why PostgreSQL/Supabase fits this app:

The app contains strongly related transactional data:

- Users.
- Farms.
- Ponds.
- Feed sessions.
- Pond applications.
- Count samples.
- Buyers.
- Prices.
- Deals.
- Harvest reconciliation.
- Hatcheries.
- Seed purchases.
- Reviews.
- Expenses.

This data is naturally relational and benefits from constraints, transactions, SQL reporting, and auditability.

## 3.3 Push Notifications

Use **Firebase Cloud Messaging (FCM)**.

Use push notifications for:

- Deal request received.
- Deal accepted.
- Deal withdrawn.
- Harvest submission received.
- Harvest mismatch.
- Harvest reconciliation accepted.
- Hatchery seed agreement request.
- Agreement completion.
- Count older than configured threshold.
- Optional reminders.
- Admin alerts if necessary.

Push notifications must not be the source of truth. Notification events should also exist in the database/in-app notification center.

## 3.4 Admin Console

Use:

- **Next.js**
- TypeScript
- React
- Tailwind CSS
- A controlled component library such as shadcn/ui
- Supabase server/client libraries
- TanStack Table for large admin tables
- React Hook Form + Zod for validated forms

The Admin Console is for the platform team, not farm workers.

Recommended deployment:

- Vercel for Next.js Admin Console.
- Supabase hosted backend initially.

## 3.5 Monitoring and Analytics

Recommended:

- Sentry — crash/error monitoring.
- PostHog or Firebase Analytics — product analytics.
- Supabase logs — backend troubleshooting.

Track behavior, not sensitive farm content unnecessarily.

## 3.6 Source Control and CI/CD

Use:

- GitHub.
- GitHub Actions.
- Separate environments:
  - Development
  - Staging
  - Production

Never develop directly against the production database.

---

# 4. High-Level Architecture

```text
                     ┌───────────────────────────┐
                     │       Admin Console       │
                     │    Next.js + TypeScript   │
                     └─────────────┬─────────────┘
                                   │
                                   │ HTTPS
                                   ▼
┌───────────────────┐        ┌───────────────────────────┐
│   Flutter Mobile  │        │         Supabase          │
│ Farmer / Buyer /  │───────▶│ PostgreSQL + Auth + RLS   │
│ Hatchery / Manager│        │ Storage + Edge Functions  │
└─────────┬─────────┘        └─────────────┬─────────────┘
          │                                │
          │                                │
          │                        secure server events
          ▼                                ▼
┌───────────────────┐            ┌───────────────────────┐
│ Local cache/drafts│            │ Firebase Cloud Msg.   │
│ Offline queue     │            │ Push Notifications    │
└───────────────────┘            └───────────────────────┘
```

---

# 5. User Roles

## 5.1 Farmer/Owner

Can:

- Create/manage farm.
- Create ponds.
- Assign managers/workers.
- View all authorized ponds.
- Enter pond data if managing personally.
- Review manager-entered information.
- View Pond Insights/Condition.
- Use calculators.
- View buyers.
- Start/withdraw buyer deal requests.
- Participate in harvest reconciliation.
- View hatcheries.
- Record seed purchase agreements.
- Connect seed to pond.
- Review buyers/hatcheries.

## 5.2 Manager

Can be granted access to selected or all ponds.

Can:

- Add feed.
- Add applications.
- Add/update count samples.
- View pond operational history.
- Possibly view biological metrics.

Owner decides whether manager can see:

- Costs.
- Revenue.
- Buyer data.
- Farm-level financials.

Default recommendation: manager can see operational data but **not private farm-level financial dashboards** unless owner grants permission.

## 5.3 Worker

Optional role for later or MVP-light.

A worker may:

- Add assigned entries.
- See assigned ponds/tasks.
- Not see sensitive costs/revenue.

For MVP, worker accounts can be postponed if manager entry is sufficient.

## 5.4 Buyer

Can:

- Create company profile.
- Add mobile number/contact.
- Set location.
- Select species purchased.
- Publish daily count-wise prices.
- Set payment type/options.
- Receive farmer deal requests.
- Accept/decline deals.
- Submit harvest reconciliation.
- Review completed transactions/history.
- Receive reviews.

## 5.5 Hatchery

Can:

- Create company profile.
- Add contact/location.
- Show species availability.
- Update seed availability.
- Confirm seed purchase agreement.
- View agreement history.
- Receive reviews.

## 5.6 Platform Admin

Can:

- Manage default applications.
- Manage approved feed products/brands.
- Update feed pricing master.
- Update platform shrimp count price/rules if this is separate from buyer prices.
- Configure biological/feed rules.
- Manage users.
- Manage buyer/hatchery profiles.
- Moderate reviews.
- View system metrics.
- Handle disputes.
- Configure feature flags.
- Audit critical activity.

---

# 6. Naming Recommendations

Use names that are simple for farmers.

Recommended farmer pond menu:

1. **Daily Records**
2. **Pond Insights**
3. **Harvest** — appears when a harvest/deal is active or after first harvest exists
4. **History** — optional separate tab if needed

Instead of "Data Registry", use **Daily Records**.

Instead of "Pond Condition", use **Pond Insights**.

Why:

- "Daily Records" immediately explains the task.
- "Pond Insights" communicates calculated status without pretending every number is a direct measurement.

---

# 7. Farmer App Information Architecture

Recommended bottom navigation:

```text
Home | Market | Calculator | Activity | Profile
```

## Home

Shows:

- Farm selector if user owns/manages multiple farms.
- Pond cards.
- Farm summary.
- Alerts/actions requiring attention.

## Market

Tabs:

- Buyers
- Hatcheries

## Calculator

Contains independent calculators.

## Activity

Shows:

- Notifications.
- Deal updates.
- Harvest updates.
- Hatchery agreements.
- Manager entries if relevant.

## Profile

Contains:

- User details.
- Farm settings.
- Team.
- Price/privacy settings.
- Units.
- Language.
- Notification settings.
- Help/support.

---

# 8. Authentication and Onboarding

## 8.1 Mobile-first login

Primary sign-in:

- Mobile number + OTP.

Optional later:

- Email.
- Google/Apple sign-in.

## 8.2 First registration role

Ask:

> What will you use the app for?

Options:

- Farmer / Farm Owner
- Buyer
- Hatchery

Managers/workers should normally be invited by farm owner rather than self-registering as independent farms.

## 8.3 Farmer onboarding

Step 1:
- Name.
- Mobile.
- Preferred language.
- Location.

Step 2:
- Farm name.
- Farm location.

Step 3:
- Add first pond.

Step 4:
- Optional team invitation.

Step 5:
- Enter defaults:
  - Common feed product.
  - Preferred feed sessions.
  - Units.

Do not ask too many details before the user reaches the useful pond screen.

---

# 9. Farm and Pond Creation

## 9.1 Farm entity

A user may have one or more farms.

Fields:

- Farm name.
- Location.
- Owner.
- Timezone.
- Currency.
- Active/inactive.

## 9.2 Pond creation screen

Required:

- Pond name.
- Shrimp species:
  - Vannamei
  - Tiger
- Stocking date OR current DOC.
- Total PL stocked.
- Bonus PL.

Recommended interpretation:

```text
Purchased PL = 180,000
Bonus PL = 20,000
Total Stocked PL = 200,000
```

Do not make the user type "including bonus" into one ambiguous field.

Also include:

- Survival estimate: default 90%.
- Pond area: optional but recommended.
- Unit for pond area.
- Feed product(s) currently used.
- Notes optional.

### DOC

Allow:

- Stocking date, from which DOC is automatically calculated.
- OR "Start from current DOC" for farmers who begin using the app after stocking.

If user enters current DOC 5 today, calculate an implied stocking date and clearly show it.

Store a real stocking date wherever possible because DOC can then update automatically every day.

Formula:

```text
DOC = current local date - stocking date + 1
```

The exact convention (+1 or not) should be finalized with domain users and then kept consistent throughout the app.

## 9.3 Pond card

Recommended pond card:

```text
POND A
Vannamei • DOC 42

Today Feed     86.4 kg
Latest Count   56 • 3 days ago
Biomass        2.7 t estimated

[Add Feed] [Open Pond]
```

Use color sparingly.

---

# 10. Pond Detail Screen

Top:

- Pond name.
- Species.
- DOC.
- Latest count.
- Count age.
- Today feed.

Primary actions/cards:

```text
Daily Records
Record feed and pond applications

Pond Insights
Biomass, growth, FCR, cost and value

Harvest
Visible when relevant
```

Do not overload the pond landing page.

---

# 11. Daily Records Screen

The daily records page is the most important screen in the farmer product.

Recommended layout:

```text
Pond A                            DOC 42
Thu, 10 Sep

TODAY'S FEED
----------------------------------------
Feed 1     15.4 kg
Cumulative 15.4 kg

Feed 2     20.6 kg
Cumulative 36.0 kg

Feed 3     [ Add ]
Feed 4     [ Add ]

+ Add another feeding

Today's total: 36.0 kg
----------------------------------------

POND APPLICATIONS
----------------------------------------
+ Add application

Today:
Probiotic        2 kg        ₹ / amount
Minerals        10 kg        ₹ / amount
----------------------------------------

LATEST COUNT
56 count • sampled Sep 7 • 3 days ago
[Update Count]

Notes / optional observations
```

Feed and applications belong on the same screen, but they should be visually separate sections.

---

# 12. Feed Entry Design

## 12.1 Default feeding sessions

Default to 4 sessions:

- Feed 1
- Feed 2
- Feed 3
- Feed 4

Optionally allow user-defined labels:

- Morning
- Midday
- Evening
- Night

But calculations must not depend on labels.

## 12.2 Skip feeds

No session is mandatory.

If the farmer feeds only three times, Feed 4 remains empty.

Do not save empty feed records as zero unless zero was explicitly meaningful.

## 12.3 Fifth or additional feeding

Show:

`+ Add another feeding`

Create Feed 5, Feed 6, etc.

Avoid arbitrary hard limits unless there is a domain reason.

## 12.4 Cumulative calculation

For feed sessions:

```text
Feed 1 = 15.4 kg
Cumulative = 15.4 kg

Feed 2 = 20.6 kg
Cumulative = 36.0 kg

Feed 3 = 18.0 kg
Cumulative = 54.0 kg
```

Formula after entry `n`:

```text
cumulative_feed_n = SUM(feed_quantity_1 ... feed_quantity_n)
```

The UI should update immediately before network save completes.

## 12.5 Feed product

Every feed entry should reference a feed product.

If the farm changes feed product during culture, historical entries remain tied to the product used that day/session.

Fields:

- Pond.
- Date.
- Feeding session.
- Feed product ID.
- Quantity kg.
- Unit price snapshot.
- Calculated cost.
- Entered by.
- Created timestamp.
- Updated timestamp.

## 12.6 Feed price visibility

Your requirement says feed prices may be maintained by the platform and users may not necessarily see them.

Recommended approach:

- Store platform feed price.
- Use it for cost calculation.
- Let owner see total cost by default.
- Allow product/business decision on whether unit feed price itself is visible.
- Managers/workers can be restricted from seeing feed cost.

Never hide a cost from a farmer if it is presented as an actual farm expenditure unless the business model clearly explains how that cost was obtained.

---

# 13. Pond Application Entry

## 13.1 Default application catalog

Platform Admin creates 20–30 common applications, e.g.:

- Minerals.
- Probiotics.
- BKC.
- Salt.
- Lime.
- Zeolite.
- Molasses.
- Magnesium.
- Potassium.
- Disinfectant.
- Water probiotic.
- Soil probiotic.

Actual list must be validated by aquaculture domain experts.

## 13.2 User-specific custom applications

When user opens application picker:

1. Show recent applications.
2. Show platform defaults.
3. Provide search.
4. Provide "Add new application".

If farmer enters a new application:

- Save it to their farm/user custom catalog.
- It appears in future searches for that user/farm.
- It does **not** become a platform-wide default.

Recommended scope: farm-level custom catalog rather than device-local storage.

Reason:

If owner and manager use different phones, both should see the farm's custom items.

## 13.3 Application transaction

Fields:

- Application name/reference.
- Quantity.
- Unit:
  - kg
  - g
  - L
  - mL
  - packet
  - bag
  - other
- Total amount/cost.
- Optional unit price.
- Application date/time.
- Pond.
- Entered by.
- Notes.

The user requirement says:

1. Application name.
2. Quantity.
3. Amount.

That should be the primary UI.

Example:

```text
Probiotic
Quantity: 2 kg
Amount: ₹1,250
```

## 13.4 Application price behavior

Unlike feed pricing, application cost is entered by the farmer/manager for each application transaction unless a future master catalog is added.

Optionally prefill the latest price paid for that application, but user must be able to change it.

---

# 14. Shrimp Count Sampling — Recommended UX

Do **not** make "count" a permanent input beside every feed session.

Count is usually sampled periodically, while feed is entered multiple times every day.

Showing an empty count input four times a day creates unnecessary cognitive load and could encourage bad data.

Recommended solution:

## 14.1 Latest Count card inside Daily Records

Display:

```text
Latest Count
56 count
Sampled Sep 7
3 days ago

[Update Count]
```

## 14.2 Count sampling screen

When `Update Count` is tapped:

- Pond.
- Sampling date.
- Count.
- Optional sample weight.
- Optional sample quantity.
- Notes.
- Entered by.

## 14.3 Count freshness rule

Your requirement:

> Count should not be older than 8 days for calculations.

Implement:

```text
count_age_days <= 8 => calculations active
count_age_days > 8 => stale
```

When stale:

- Show a warning.
- Stop presenting biomass/growth estimates as current.
- Ask for an updated count.
- Keep historical metrics visible.

Recommended message:

```text
Count update needed

The latest count is 9 days old. Update the count to refresh
biomass, growth and feed estimates.

[Update Count]
```

Do not delete or hide the previous count.

## 14.4 Configurable threshold

Store `max_count_age_days = 8` in platform settings.

This lets you change the rule later without releasing a new mobile app.

---

# 15. Understanding "Count"

The engineering team must define the domain meaning unambiguously.

In shrimp trading/farming, "count" often represents number of shrimp per unit weight, commonly per kilogram.

If your rule uses a count-to-average-body-weight conversion, define and test it centrally.

Example if count = shrimp per kg:

```text
Average Body Weight (grams) = 1000 / count
```

Example:

```text
Count = 50 shrimp/kg
Average body weight = 20 g
```

Never scatter this formula through mobile screens. Implement it in one calculation engine.

If your business uses a different count convention, replace this rule globally.

---

# 16. Feed Rule Engine

You stated that different sizes/counts consume a specific percentage of body weight and that your exact rules must be followed.

Do not hard-code these rules directly into UI code.

Create a database-driven **Feed Rule Engine**.

## 16.1 Feed rule structure

Table example:

```text
species
min_weight_g
max_weight_g
feed_percent_of_biomass
effective_from
effective_to
version
```

Example:

```text
Tiger
20.0
20.0
3.5%
```

Or use ranges:

```text
Tiger
18 g–22 g
3.5%
```

The product owner/admin can manage these rules.

## 16.2 Why this matters

Rules may change after:

- Field validation.
- Species adjustment.
- New farming practice.
- Product strategy change.

A rule update should not require recompiling the mobile app.

## 16.3 Rule versioning

Historical calculations should store:

- Rule version used.
- Inputs used.
- Result.

This helps explain previous estimates after rules change.

---

# 17. Feed Calculator

From the main Calculator tab:

## Mode A — Calculate Recommended Feed

Inputs:

- Species.
- Shrimp population.
- Count or body weight.

Derived:

- Average body weight.
- Biomass.
- Feed percentage from rule.
- Recommended total feed/day.

If count = shrimp/kg:

```text
ABW_g = 1000 / count

Biomass_kg =
    shrimp_population × ABW_g / 1000

Recommended Feed kg/day =
    Biomass_kg × feed_percentage
```

Example based on your sample rule:

```text
Species: Tiger
ABW: 20 g
Rule: 3.5%

If population = 180,000:
Biomass = 3,600 kg
Recommended feed = 126 kg/day
```

## Mode B — Estimate Biomass from Feed

Inputs:

- Species.
- Count.
- Average daily feed.

Use the inverse of the configured feed percentage:

```text
Estimated Biomass kg =
    Average Daily Feed kg / feed_percentage
```

Then:

```text
Estimated Shrimp Population =
    Estimated Biomass kg / (ABW_g / 1000)
```

Only use this model where domain rules confirm it is valid.

Show the estimate as an estimate, not as measured biomass.

---

# 18. Pond Insights

Recommended sections:

## 18.1 Overview

- DOC.
- Latest count.
- Count age.
- Estimated ABW.
- Estimated population.
- Estimated biomass.
- Survival estimate.
- Today feed.
- Average feed used in estimate.

## 18.2 Growth

- Daily growth rate.
- Weekly growth rate.
- Last sampling date.
- Previous sampling date.
- Current/previous count or ABW.

## 18.3 Feed efficiency

- Total feed used.
- FCR.
- Feed cost.

## 18.4 Financials

- PL/seed cost.
- Feed cost.
- Application cost.
- Other recorded expenses.
- Total expenditure.
- Estimated shrimp value.
- Confirmed harvest revenue.
- Estimated margin/profit — later if wanted.

---

# 19. Biomass Calculation

There are two useful biomass values.

## 19.1 Sampling-based biomass

If estimated population is known:

```text
Biomass kg =
    estimated_population × average_body_weight_g / 1000
```

## 19.2 Feed-derived biomass estimate

Your requirement states Pond Insights should use recent feed and current count.

Use configurable recent feed averaging:

```text
Average Daily Feed =
    SUM(total_feed for selected previous days) / number_of_valid_days
```

Recommended default:

- 3-day average.

Allow platform configuration:

- 3 days.
- 4 days.

Then:

```text
Feed-derived Biomass =
    Average Daily Feed / feed_ratio
```

where `feed_ratio` is the body-weight feed percentage expressed as decimal.

Example:

```text
Feed ratio = 3.5% = 0.035
Average daily feed = 126 kg
Estimated biomass = 126 / 0.035 = 3,600 kg
```

## 19.3 Which biomass to display?

Recommended:

Display one primary:

**Estimated Biomass**

Then an info sheet says:

- Current count used.
- Count date.
- Average feed window.
- Feed rule.
- Last calculation timestamp.

Optionally expose both methods for advanced users later.

---

# 20. Growth Rate

Growth should be based on two sampling events, not on feed entries.

Let:

```text
previous_abw = 1000 / previous_count
current_abw = 1000 / current_count
days = current_sample_date - previous_sample_date
```

Daily growth:

```text
daily_growth_g =
    (current_abw - previous_abw) / days
```

Weekly normalized growth:

```text
weekly_growth_g =
    daily_growth_g × 7
```

Also optionally show percentage:

```text
growth_percent =
    ((current_abw - previous_abw) / previous_abw) × 100
```

Always guard against:

- Same-day samples.
- Invalid zero count.
- Count decreasing/increasing in biologically unusual ways.
- Incorrect dates.

Do not silently reject unusual results; warn and let authorized user correct sampling data.

---

# 21. Survival Estimate

Initial:

```text
Initial estimated survivors =
    total_stocked_PL × survival_estimate_percent
```

Example:

```text
200,000 × 90% = 180,000
```

This should be labeled:

**Estimated surviving shrimp**

not "actual shrimp".

Over time, the system may produce a derived population using feed/count estimates, but keep the origin of each estimate clear.

When partial harvest occurs, remaining estimated population/biomass must be adjusted.

---

# 22. FCR — Feed Conversion Ratio

Standard structure:

```text
FCR =
    Total Feed Consumed /
    Biomass Gain
```

But exact implementation requires harvest and/or biomass baselines.

For production reporting, recommended:

```text
Biomass Gain =
    harvested_biomass + current_estimated_biomass - initial_biomass
```

For PL stocking, initial biomass may be negligible or available from stocking weight.

If the data is insufficient, show:

`FCR unavailable — harvest/biomass data needed`

Do not invent a confident FCR from incomplete inputs.

A domain expert should approve the exact FCR convention before launch.

---

# 23. Cost Calculation

Each pond should have a ledger.

Cost categories:

- Seed/PL.
- Feed.
- Pond applications.
- Labor — future.
- Electricity — future.
- Aeration/diesel — future.
- Medicine/treatment — future.
- Other.

MVP:

```text
Total Expenditure =
    Seed Cost +
    Feed Cost +
    Application Cost +
    Manual Other Expenses
```

## Feed cost

Per feed transaction:

```text
feed_cost =
    quantity_kg × unit_price_snapshot
```

## Applications

Use user-entered amount.

## Seed cost

Clarify how seed is priced.

If per seed:

```text
seed_cost =
    purchased_seed_quantity × price_per_seed
```

Bonus seed does not add cost unless business rules say otherwise.

---

# 24. Platform Shrimp Valuation

You stated that you will set the price of each count daily and use it to calculate total biomass cost/value.

Create **Platform Reference Shrimp Prices** separate from Buyer Prices.

Key fields:

- Species.
- Count.
- Price per kg.
- Market/location if applicable.
- Effective date.
- Admin.
- Version.

Estimated shrimp value:

```text
Estimated Shrimp Value =
    Estimated Biomass kg × Reference Price per kg
```

Use the count pricing applicable to the pond's latest valid count.

Label:

**Estimated Stock Value**

Do not call it guaranteed revenue.

Buyer-specific prices are separate market offers.

---

# 25. Buyer Marketplace

## 25.1 Buyer registration

Fields:

- Company name.
- Contact name optional.
- Mobile number.
- Location.
- Species purchased:
  - Vannamei.
  - Tiger.
  - Both.
- Payment options:
  - Spot payment.
  - Delayed payment.
  - Both.
- Verification status.
- Profile image/logo optional.

## 25.2 Buyer price board

Buyer publishes daily prices by:

- Species.
- Count.
- Price/kg.
- Date.
- Optional location/grade remarks.

Support counts such as:

- 200.
- 100.
- 90.
- 80.
- ...
- 10.

Do not assume every count is required.

Allow buyer to:

- Copy yesterday's prices.
- Change selected rows only.
- Set unavailable counts.
- Save draft.
- Publish.

Prices must have timestamps.

Farmer UI should clearly show:

`Updated today 10:20 AM`

or:

`Last updated 2 days ago`

Stale prices should be visibly marked.

## 25.3 Buyer list

Each card:

```text
Kumar Sea Foods
Visakhapatnam
Vannamei • Tiger
Spot payment • Delayed payment

Rating 4.6
Prices updated today

[View Prices] [Call]
```

Allow filters:

- Species.
- Location.
- Count.
- Payment type.
- Price.
- Rating.
- Recently updated.

---

# 26. Farmer–Buyer Deal Workflow

The requirement implies a mutual confirmation system and only one active buyer commitment per pond/deal.

Model this as a state machine.

## 26.1 Suggested states

```text
DRAFT
FARMER_REQUESTED
BUYER_REQUESTED
MUTUAL_PENDING
CONFIRMED
WITHDRAWN
DECLINED
HARVEST_IN_PROGRESS
HARVEST_RECONCILIATION
COMPLETED
CANCELLED
DISPUTED
```

A simpler MVP state machine may use:

```text
REQUESTED
CONFIRMED
WITHDRAWN
HARVESTING
COMPLETED
```

with participant confirmation fields.

## 26.2 Deal creation

Deal contains:

- Pond.
- Farmer.
- Buyer.
- Species.
- Expected count.
- Indicative price.
- Payment method.
- Notes.
- Created timestamp.

## 26.3 Mutual acceptance

Farmer and buyer each have:

- `farmer_accepted_at`
- `buyer_accepted_at`

Deal becomes CONFIRMED only when both exist and the deal remains valid.

## 26.4 Single active buyer lock

For each pond:

- Only one active deal that is in a commitment state.

The farmer may still:

- Browse other buyers.
- Call other buyers.
- Compare prices.

But cannot send a second accept/commit request until first is withdrawn/cancelled.

Enforce this in the **database**, not only UI.

Use a transactional server function to prevent race conditions.

## 26.5 Withdrawal

Farmer taps:

`Withdraw request`

Require confirmation:

```text
Withdraw request with Kumar Sea Foods?
They will be notified immediately.

[Keep Request] [Withdraw]
```

Then:

- Mark withdrawn with timestamp.
- Store who withdrew.
- Push notification to buyer.
- Release pond active-deal lock.

Maintain history.

---

# 27. Harvest Workflow

When a pond has a confirmed buyer deal, show:

**Harvest**

in Pond Detail.

Buyer dashboard shows corresponding active purchase.

## 27.1 Harvest entry fields

Both farmer and buyer independently enter:

- Count.
- Total biomass/weight kg.
- Agreed price/kg.
- Optional date/time.
- Notes.

Possibly multiple count grades later.

For MVP, one count/weight/price per harvest submission is acceptable if that matches actual workflow.

## 27.2 Independent submission

Do not let one party modify the other party's values.

Store:

- Farmer submission.
- Buyer submission.

## 27.3 Reconciliation engine

Compare:

```text
farmer_count == buyer_count
farmer_weight == buyer_weight
farmer_price == buyer_price
```

Decimal values should use defined tolerances only if approved.

For money, exact decimal comparison is usually better after normalized precision.

If all match:

```text
MATCHED
```

Show both users:

`Details match. Confirm harvest.`

Each taps Agree.

After both agree:

```text
COMPLETED
```

## 27.4 Mismatch

Example:

```text
Count:
Farmer 40
Buyer 40  ✓

Weight:
Farmer 3,820 kg
Buyer 3,780 kg  !

Price:
Farmer ₹410/kg
Buyer ₹410/kg ✓
```

Show:

`Weight does not match`

Allow each party to revise only their own submission.

Keep revision history.

## 27.5 Harvest revenue

After final agreement:

```text
Revenue =
    final_weight_kg × final_price_per_kg
```

Store as immutable final transaction snapshot.

---

# 28. Partial Harvests

The data model should support multiple harvests from one pond, even if MVP initially focuses on one.

Each harvest:

- Has unique harvest ID.
- Belongs to pond.
- May belong to buyer deal.
- Has weight/count/price/revenue.
- Reduces remaining biomass estimate.

Pond remains active until marked:

- Fully harvested/completed.
- Closed.
- Failed crop/terminated.

Pond Insights:

```text
Harvested biomass to date
Remaining estimated biomass
Total realized revenue
```

---

# 29. Buyer Dashboard

Recommended bottom navigation:

```text
Home | Prices | Deals | Purchases | Profile
```

## Buyer Home

- Today's price status.
- Active deals.
- Harvest actions needed.
- Recent farmer requests.

## Prices

- Vannamei tab.
- Tiger tab.
- Publish/edit today's rates.

## Deals

- Pending requests.
- Confirmed.
- Withdrawn/declined.

## Purchases

- Harvest reconciliation.
- Completed purchase history.

---

# 30. Buyer Reviews

Review should only be allowed after a qualifying completed transaction.

Fields:

- Rating 1–5.
- Tags:
  - Payment reliability.
  - Communication.
  - Price honored.
  - Weighing transparency.
- Text review optional.

Do not allow anonymous uncontrolled reviews.

Prevent duplicate review per transaction unless user edits existing review.

Moderation states:

- Published.
- Hidden.
- Under review.

---

# 31. Hatchery Marketplace

## 31.1 Hatchery profile

Fields:

- Company name.
- Mobile number.
- Location.
- Verification.
- Species availability.
- Last updated.
- Rating.

## 31.2 Availability display

If both:

```text
● Vannamei
● Tiger
```

If only Vannamei:

```text
● Vannamei
```

Do not show an unavailable species as a green item.

For accessibility, do not rely only on green dots. Include text.

Example:

`Available`

## 31.3 Farmer interaction

Farmer can:

- View hatchery.
- Call.
- Ask questions externally.
- Visit hatchery.

No pre-purchase confirmation is required.

---

# 32. Hatchery Seed Agreement

After seed is received, farmer and hatchery record/confirm purchase.

Farmer fields:

- Species.
- Purchased seed quantity.
- Bonus seed quantity.
- Price per seed OR agreed pricing unit.
- Total packets.
- Seed per packet.
- Purchase date.
- Hatchery.
- Optional batch/lot number.
- Optional notes.

Derived:

```text
Total Stocked/Received Seed =
    Purchased Seed + Bonus Seed
```

Validation:

If packet data is intended to reconcile:

```text
Expected seed from packets =
    total_packets × seed_per_packet
```

If this differs from declared quantity, show a warning rather than silently changing values.

## 32.1 Mutual agreement

Both farmer and hatchery see the transaction.

Each accepts.

Once both accept:

- Agreement becomes confirmed.
- Lock critical price/quantity fields, or require amendment workflow.

## 32.2 Connect directly to pond

After agreement:

`Connect to Pond`

Farmer selects:

- Existing pond.
- Or create new pond.

If connecting to a new pond, prefill:

- Species.
- Purchased PL.
- Bonus PL.
- Total PL.
- Seed cost.
- Hatchery source.
- Stocking date.

This eliminates duplicate data entry.

## 32.3 One seed agreement to multiple ponds

Design schema so this can be supported later.

A hatchery purchase could be divided across Pond A and Pond B.

Use allocation records:

```text
Seed Purchase
  ├── Allocation Pond A: 200,000
  └── Allocation Pond B: 150,000
```

Even if MVP only allows one pond, schema should not make future splitting impossible.

---

# 33. Hatchery Reviews

Review should be unlocked after both parties confirm seed agreement.

Suggested review dimensions:

- Seed quality.
- Packing.
- Service.
- Information/communication.

Avoid letting a hatchery review itself or creating reviews without a confirmed purchase.

---

# 34. Hatchery Dashboard

Recommended:

```text
Home | Availability | Agreements | Reviews | Profile
```

Home:

- Availability status.
- New agreements to confirm.
- Recent farmer purchases.
- Rating.

Availability screen:

```text
Vannamei
[Available ON]
Last updated today

Tiger
[Available OFF]
```

Optional future:

- PL stages.
- Quantity available.
- Booking date.
- Batch information.
- Test certificates.

---

# 35. Farmer Home Screen

Recommended structure:

## Top

```text
Good evening
My Farm ▼
```

## Attention strip

Only if needed:

```text
2 ponds need count updates
1 harvest waiting for confirmation
```

## Pond cards

Show key metrics, not all metrics.

## Quick tools

- Add Pond.
- Calculator.
- Buyers.
- Hatcheries.

Avoid adding too many dashboard tiles.

---

# 36. UI / Visual Design System

Goal:

**Clean, modern, trustworthy, agricultural/aquaculture feel without looking old-fashioned.**

## 36.1 Design style

- White/light neutral background.
- Strong typography.
- One primary brand color.
- Green for healthy/available/confirmed.
- Amber for warnings/stale count.
- Red only for destructive/error states.
- Blue can work as the core brand color because the product centers on water/aquaculture.
- Rounded cards, but not excessive.
- Minimal shadows.
- Thin separators.
- Consistent 8-point spacing system.

## 36.2 Tap targets

Minimum recommended touch target:

- Approximately 44–48 logical pixels.

## 36.3 Typography

Use a highly readable font supported by Flutter.

Examples:

- Inter.
- Noto Sans.
- Roboto.

For Indian-language localization later, Noto family can provide broad language support.

## 36.4 Numeric entry

Feed and weights are frequent numeric inputs.

Use:

- Decimal number keypad.
- Unit suffix inside/next to field.
- Large text.
- Immediate cumulative display.

## 36.5 Avoid color-only communication

Never represent status only through:

- Red.
- Green.
- Yellow.

Always add text/icon.

---

# 37. Localization

Plan localization from the beginning.

Potential languages based on target region may include:

- English.
- Telugu.
- Tamil.
- Hindi.
- Bengali.
- Odia.
- Malayalam.

Do not hard-code UI text in widgets.

Use localization resources.

Store application product names carefully; common scientific/brand names may not need translation.

---

# 38. Units and Number Formatting

Store normalized units in backend where possible.

Recommended canonical storage:

- Weight: kilograms.
- Small shrimp body weight: grams.
- Money: minor units or PostgreSQL decimal/numeric.
- Area: acres or square meters with explicit unit.
- Dates: timestamp with timezone + local operational date.

Display locally:

```text
2,00,000
```

for Indian numbering style if locale expects it.

Do not store formatted strings such as `"2,00,000"` in numeric columns.

---

# 39. Database Design

Use UUID primary keys.

Include common audit fields where appropriate:

```text
id
created_at
updated_at
created_by
```

Use soft-delete/archive fields for business records that should not disappear.

## 39.1 Core identity tables

### profiles

```text
id -> auth user id
full_name
mobile
user_type
preferred_language
status
created_at
```

### farms

```text
id
owner_user_id
name
location_text
latitude
longitude
timezone
currency
created_at
archived_at
```

### farm_members

```text
id
farm_id
user_id
role
status
invited_by
joined_at
```

### farm_member_pond_access

```text
farm_member_id
pond_id
permission_level
```

---

# 40. Pond Tables

### ponds

```text
id
farm_id
name
species
area
area_unit
stocking_date
purchased_pl
bonus_pl
total_stocked_pl
initial_survival_percent
initial_estimated_survivors
status
created_by
created_at
closed_at
```

### count_samples

```text
id
pond_id
sample_date
count_value
average_body_weight_g
notes
entered_by
created_at
updated_at
```

Store derived ABW snapshot for reliable historical reporting.

### pond_notes

Optional:

```text
id
pond_id
record_date
note
created_by
```

---

# 41. Feed Tables

### feed_products

Platform catalog:

```text
id
brand
product_name
species_scope
stage
active
```

### feed_prices

```text
id
feed_product_id
price_per_kg
currency
effective_from
effective_to
created_by_admin
```

### pond_feed_entries

```text
id
pond_id
feed_date
session_number
session_label
feed_product_id
quantity_kg
unit_price_snapshot
cost_snapshot
entered_by
created_at
updated_at
```

Constraint recommendation:

```text
unique(pond_id, feed_date, session_number)
```

unless revisions create history separately.

### feed_entry_audit

For sensitive changes:

```text
entry_id
old_value
new_value
changed_by
changed_at
reason
```

---

# 42. Application Tables

### default_applications

```text
id
name
default_unit
active
sort_order
```

### custom_applications

```text
id
farm_id
name
default_unit
created_by
created_at
active
```

Use normalized/searchable name to prevent accidental duplicates.

### pond_application_entries

```text
id
pond_id
application_date
default_application_id nullable
custom_application_id nullable
display_name_snapshot
quantity
unit
amount
currency
entered_by
created_at
updated_at
```

Enforce that one application reference is present, or use a unified catalog model.

A unified `application_catalog_items` table with scope `PLATFORM` or `FARM` may be cleaner.

---

# 43. Calculation and Pricing Tables

### feed_rules

```text
id
species
min_abw_g
max_abw_g
feed_percent
version
effective_from
effective_to
active
```

### reference_shrimp_prices

```text
id
species
count_value
price_per_kg
market/location nullable
price_date
created_by
```

### pond_metric_snapshots

Optional but strongly recommended:

```text
id
pond_id
calculated_at
latest_count_sample_id
feed_window_days
average_daily_feed_kg
estimated_biomass_kg
estimated_population
estimated_survival_percent
daily_growth_g
weekly_growth_g
fcr
total_feed_cost
total_application_cost
seed_cost
total_expenditure
estimated_stock_value
rule_version
calculation_payload_json
```

This helps historical graphs and auditing.

---

# 44. Buyer Tables

### buyer_profiles

```text
id
user_id
company_name
mobile
location
supports_vannamei
supports_tiger
spot_payment
delayed_payment
verification_status
created_at
```

### buyer_prices

```text
id
buyer_id
species
count_value
price_per_kg
price_date
published_at
status
```

Unique:

```text
buyer_id + species + count + price_date
```

### buyer_deals

```text
id
pond_id
farmer_user_id
buyer_id
species
expected_count
indicative_price
payment_type
status
farmer_accepted_at
buyer_accepted_at
withdrawn_at
withdrawn_by
created_at
```

### harvests

```text
id
pond_id
deal_id
harvest_date
status
created_at
completed_at
```

### harvest_submissions

```text
id
harvest_id
party_type
party_user_id
count_value
weight_kg
price_per_kg
revision
submitted_at
```

### harvest_finalizations

```text
harvest_id
final_count
final_weight_kg
final_price_per_kg
revenue
farmer_final_accepted_at
buyer_final_accepted_at
completed_at
```

---

# 45. Hatchery Tables

### hatchery_profiles

```text
id
user_id
company_name
mobile
location
verification_status
created_at
```

### hatchery_species_availability

```text
id
hatchery_id
species
is_available
updated_at
```

### seed_agreements

```text
id
hatchery_id
farmer_user_id
species
purchase_date
purchased_seed
bonus_seed
price_per_seed
total_packets
seed_per_packet
farmer_accepted_at
hatchery_accepted_at
status
created_at
```

### seed_pond_allocations

```text
id
seed_agreement_id
pond_id
quantity_allocated
created_at
```

---

# 46. Review Tables

Use one generic structure or separate tables.

Recommended:

### reviews

```text
id
reviewer_user_id
subject_type  // BUYER or HATCHERY
subject_id
source_transaction_type
source_transaction_id
rating
review_text
status
created_at
updated_at
```

Optional review dimensions in child table or JSON if stable.

Enforce one review per eligible transaction per reviewer.

---

# 47. Notifications Table

### notifications

```text
id
user_id
type
title
body
entity_type
entity_id
read_at
created_at
```

Push delivery log can be separate.

The notification table is the in-app source of truth.

---

# 48. Audit Log

Critical for disputes.

### audit_logs

```text
id
actor_user_id
action
entity_type
entity_id
before_json
after_json
ip_or_device_metadata
created_at
```

Audit critical changes:

- Deal accepts.
- Deal withdrawal.
- Harvest submission revisions.
- Final harvest confirmation.
- Seed agreement confirmation.
- Admin price changes.
- Feed rule changes.
- Role/permission changes.

---

# 49. Permissions and Row Level Security

This app handles private business data.

RLS is mandatory.

Examples:

## Farmer pond access

A user can read a pond if:

- They own the farm, OR
- They are an active farm member with pond permission.

## Feed write

Only authorized farm member can create feed records for that pond.

## Buyer deal

Buyer can read a deal only if their buyer profile is participant.

Farmer can read deal only if they own/are authorized for that pond.

## Harvest

Each party can read both submissions after submission rules permit, but can only update their own current submission.

## Hatchery agreement

Only participating farmer and hatchery plus authorized admin can access it.

## Admin

Do not use a generic "admin=true" client-side check.

Use server-side claims/roles plus restricted endpoints.

---

# 50. Secure Server-Side Functions

Use Edge Functions or database RPC/functions for business-critical operations.

Examples:

- Create buyer commitment.
- Withdraw buyer commitment.
- Accept deal.
- Publish buyer prices.
- Create harvest submission.
- Compare harvest records.
- Finalize harvest.
- Confirm seed agreement.
- Allocate seed to pond.
- Recalculate pond metrics.
- Fetch private pricing if needed.
- Send notifications.

Never trust a mobile-calculated total for final accounting.

The mobile app may calculate for instant UX, but the server recalculates and stores authoritative results.

---

# 51. Calculation Service

Create a single calculation module/service.

Inputs:

```text
species
count
count_date
stocked_PL
survival
feed history
feed rule version
harvest history
cost ledger
reference shrimp prices
```

Outputs:

```text
DOC
ABW
count age
average recent feed
estimated biomass
estimated population
growth/day
growth/week
FCR if available
feed cost
application cost
seed cost
total expenditure
estimated shrimp value
harvested biomass
remaining biomass
revenue
```

Use the same rules for:

- Mobile Pond Insights.
- Admin reporting.
- Scheduled snapshots.
- API responses.

---

# 52. Count Freshness Logic

Pseudocode:

```text
latest_count = latest count sample by date

if latest_count is null:
    status = MISSING
    biomass = unavailable
    growth = unavailable
else:
    age = today - latest_count.sample_date

    if age > 8:
        status = STALE
        current biological estimates = unavailable/stale
        request updated count
    else:
        status = VALID
        run calculations
```

Do not let future-dated samples pass.

---

# 53. Recent Feed Average Logic

Recommended behavior:

If default window = 3 days:

```text
Take the most recent 3 complete daily feed totals
```

Clarify whether "today" is included before day ends.

Recommendation for stable biological estimate:

- Use last 3 completed days.
- If fewer than 3 exist, show limited-data warning.
- Optionally include today only after day is marked complete.

Alternative if your farming rules explicitly require current day: configure it.

Store this as a platform setting.

---

# 54. Edge Cases

Engineering must cover:

- New pond with no feed yet.
- No count sample.
- Only one count sample.
- Count older than 8 days.
- Missing feed day.
- Zero feed day.
- Feed entered late for yesterday.
- Count correction.
- Pond changes feed brand.
- Multiple managers editing same pond.
- Network goes offline.
- Duplicate form submission.
- Buyer publishes no price today.
- Buyer withdraws after farmer request.
- Farmer tries two buyers simultaneously.
- Buyer and farmer submit harvest at same time.
- Harvest mismatch.
- Partial harvest.
- Hatchery agreement quantities mismatch packet totals.
- Bonus seed.
- Farmer begins app at DOC > 1.
- Pond fully harvested.
- Farm owner archives pond.
- Manager leaves farm.
- Price changes after historical transaction.
- Wrong timezone/date boundary.

---

# 55. Offline / Weak Network Strategy

Daily feed entry should tolerate temporary connectivity problems.

MVP minimum:

- Keep unsent form data locally.
- Retry failed submission.
- Show:
  - Saved.
  - Syncing.
  - Not synced.

Better version:

- Local database.
- Offline command queue.
- UUID generated client-side.
- Idempotency keys.
- Conflict handling.

Important:

For buyer deal acceptance/withdrawal and financial finalization, require authoritative server confirmation.

Do not falsely display a deal as confirmed while offline.

---

# 56. Concurrency

Example:

Manager and owner may edit Pond A simultaneously.

Use:

- `updated_at`.
- Optimistic concurrency/version number for sensitive records.
- Transactions for deals.
- Unique constraints.
- Idempotency keys.

For feed sessions, if the same session is changed, show latest saved state.

Keep audit history.

---

# 57. Validation Rules

Examples:

## Feed

- Quantity > 0.
- Sensible maximum configurable.
- Date cannot be unreasonably future.
- Feed product required.

## Count

- Count > 0.
- Valid domain range by species.
- Sampling date <= today.

## PL

- Purchased PL >= 0.
- Bonus >= 0.
- Total = purchased + bonus.

## Survival

- > 0 and <= 100.

## Price

- >= 0.
- Decimal precision controlled.

## Harvest

- Weight > 0.
- Price > 0.
- Count > 0.

Warnings should distinguish:

- Invalid: cannot save.
- Unusual: can save after confirmation.

---

# 58. Data Entry Correction Policy

Farm data will occasionally be entered incorrectly.

Allow correction with:

- Original value.
- Updated value.
- Changed by.
- Timestamp.
- Optional reason.

For finalized transactions:

- Do not simply overwrite.
- Create amendment/correction flow.

Especially:

- Completed harvest.
- Confirmed seed agreement.
- Financial transaction snapshots.

---

# 59. Notifications

Important push events:

### Farmer

- Buyer accepted.
- Buyer declined.
- Buyer submitted harvest.
- Harvest mismatch.
- Harvest matched — confirmation required.
- Hatchery accepted seed agreement.
- Count update required.

### Buyer

- Farmer sent deal request.
- Farmer withdrew.
- Farmer submitted harvest.
- Harvest mismatch.
- Final agreement required.

### Hatchery

- Farmer submitted seed agreement.
- Farmer confirmed agreement.

### Owner

- Manager updated pond.
- Optional daily missing-entry reminders.

Avoid notification spam.

Bundle low-priority informational events.

---

# 60. Activity Timeline

Every pond can have a timeline:

```text
10 Sep
Feed 1: 15.4 kg — Ravi
Feed 2: 20.6 kg — Ravi
Probiotic: 2 kg — Manager

9 Sep
Total feed: 82.0 kg
Minerals: 10 kg

7 Sep
Count updated: 56
```

This is very useful to an owner with 20 ponds.

Use it as an optional History/Activity view rather than crowding the main entry page.

---

# 61. Multi-Pond Owner Dashboard

For 20 ponds, list-only navigation can become slow.

Include:

- Search pond.
- Sort by name.
- Filter:
  - Count stale.
  - Missing feed today.
  - Harvest active.
  - Species.
- Compact/list mode.

Farm summary:

```text
20 Active Ponds
18 updated today
2 need attention

Total feed today: 1,642 kg
Count updates due: 2
Active harvest deals: 1
```

This directly solves the original owner-management problem.

---

# 62. Manager Accountability

Every operational record must capture `entered_by`.

Owner can see:

- Who added Feed 1.
- Who updated count.
- Who added minerals.

Optional future:

- GPS verification.
- Photo proof.
- Task assignment.

Do not make GPS/photo mandatory in MVP unless required, because it increases friction.

---

# 63. Admin Console Modules

Recommended left navigation:

```text
Overview
Users
Farms
Buyers
Hatcheries
Feed Catalog
Feed Prices
Applications
Shrimp Reference Prices
Feed Rules
Reviews
Deals / Harvests
Reports
Notifications
Settings
Audit Log
```

## Feed Catalog

Manage:

- Brand.
- Product.
- Active/inactive.

## Feed Prices

- Effective price.
- Effective date.
- Future scheduled price optional.

## Applications

- Platform default list.
- Sort priority.
- Default unit.

## Reference Prices

- Species.
- Count.
- Price/kg.
- Date/location.

## Feed Rules

- Species.
- ABW/count ranges.
- Feeding %.
- Version.

Critical changes should require confirmation.

---

# 64. Admin Reporting

Useful reports:

- Active farms.
- Active ponds.
- Daily feed entries.
- Ponds with stale count.
- Total feed logged.
- Buyers active today.
- Buyer prices published today.
- Deals requested/confirmed.
- Harvest volume.
- Hatchery agreements.
- Review averages.
- Retention.
- Crash/errors.

Admin should not browse private farm data casually. Use role permissions and audit admin access.

---

# 65. Search

Use PostgreSQL search for:

- Buyer company.
- Hatchery company.
- Application.
- Pond.

For locations later:

- PostGIS/geospatial queries.

Example:

`Buyers within 100 km`

can be a later feature.

---

# 66. Phone Calling

Use native phone intent.

Farmer taps:

`Call`

Do not expose user's phone to unrelated parties unless marketplace design requires it.

Consider displaying buyer/hatchery business contact numbers, while protecting farmer numbers until needed.

---

# 67. Privacy

Create clear policies for:

- Farm production data.
- Pond performance.
- Financial data.
- Buyer transaction data.
- Phone numbers.
- Reviews.

A buyer should not see a farmer's full feed/cost history merely because a deal exists.

A hatchery should not see unrelated pond performance.

Apply least privilege.

---

# 68. Security Checklist

- OTP rate limiting.
- RLS on all user-owned tables.
- Server-side authorization.
- No Supabase service role key in mobile app.
- Secure local token storage.
- TLS only.
- Input validation.
- Rate limits for public profile/price endpoints.
- Audit critical transactions.
- Admin MFA.
- Backups.
- Point-in-time recovery where plan supports it.
- Database migration review.
- Secret management in CI/CD.
- Dependency scanning.
- Sentry scrubbed of sensitive data.
- Delete/account closure policy.
- Abuse/report flow for reviews.
- Device/session management later.

---

# 69. API / Service Boundaries

Even when using Supabase SDK directly, define logical service boundaries in Flutter.

```text
AuthRepository
FarmRepository
PondRepository
FeedRepository
ApplicationRepository
CountRepository
PondInsightsRepository
BuyerRepository
DealRepository
HarvestRepository
HatcheryRepository
SeedAgreementRepository
ReviewRepository
NotificationRepository
```

Widgets must not contain raw SQL/business calculations.

---

# 70. Flutter Project Structure

Example:

```text
lib/
  app/
    app.dart
    router.dart
    theme/
    localization/

  core/
    error/
    network/
    storage/
    utils/
    widgets/

  features/
    auth/
      data/
      domain/
      presentation/

    farms/
    ponds/
    daily_records/
    pond_insights/
    calculator/
    buyers/
    deals/
    harvest/
    hatcheries/
    seed_agreements/
    reviews/
    notifications/
    profile/
```

Each feature:

```text
data/
domain/
presentation/
```

Do not over-engineer strict Clean Architecture for tiny features, but preserve separation between UI, data, and business logic.

---

# 71. State Management

Use Riverpod.

Examples:

- Current authenticated profile.
- Selected farm.
- Pond list.
- Daily record state.
- Buyer price filters.
- Active deal state.
- Notification count.

Avoid one giant global state object.

---

# 72. Navigation

Use `go_router`.

Deep links should eventually support:

- Open pond.
- Open buyer.
- Open deal.
- Open harvest.
- Open seed agreement.

Push notification taps should route directly to relevant screen after authentication.

---

# 73. Error Handling

User-facing errors must be understandable.

Bad:

`PostgrestException 23505`

Good:

`Feed 2 was already added for this pond today. Refresh or edit the existing entry.`

Log technical details internally.

Create a common failure model.

---

# 74. Loading States

Do not use a full-screen spinner for every action.

Use:

- Skeletons for page loading.
- Inline save indicator.
- Disabled Save while submitting.
- Optimistic update for safe operations.
- Clear server confirmation for critical deals.

---

# 75. Empty States

Example no ponds:

```text
No ponds yet

Add your first pond to start recording feed, count,
applications and growth.

[Add Pond]
```

Example no buyers:

```text
No buyers match your filters.
Try another location or species.
```

---

# 76. Accessibility

- Large tap targets.
- Text scaling.
- Screen-reader labels.
- Do not use color alone.
- High contrast.
- Logical focus order.
- Numeric fields correctly labeled.
- Avoid tiny chart labels.

---

# 77. Charts

Pond Insights can show:

1. Feed per day.
2. ABW/count trend.
3. Biomass estimate trend.
4. Growth trend.
5. Cost accumulation.

Do not launch with too many charts.

Recommended MVP charts:

- Daily feed trend.
- Count/ABW trend.

Other metrics can use numeric cards first.

---

# 78. Product Analytics Events

Examples:

```text
signup_completed
farm_created
pond_created
feed_entry_added
application_entry_added
count_updated
pond_insights_viewed
calculator_used
buyer_viewed
buyer_called
deal_requested
deal_withdrawn
deal_confirmed
harvest_submitted
harvest_completed
hatchery_called
seed_agreement_completed
seed_connected_to_pond
review_submitted
```

Never include unnecessary personally identifiable values in analytics event names/properties.

---

# 79. MVP Scope

The first production release should solve the most painful daily farm problem before building the complete marketplace.

## MVP Phase 1 — Farm Operations

Build:

- Phone OTP.
- Farmer onboarding.
- Farm creation.
- Pond creation.
- Multi-pond dashboard.
- Daily feed entry.
- 4 default + extra feeding sessions.
- Cumulative feed.
- Feed catalog and prices.
- Pond applications.
- Platform defaults + farm custom applications.
- Count samples.
- 8-day freshness warning.
- Pond Insights:
  - DOC.
  - ABW.
  - Recent average feed.
  - Estimated biomass.
  - Growth.
  - Feed cost.
  - Application cost.
  - Seed cost/manual initial cost.
  - Total expenditure.
  - Estimated stock value.
- Calculator.
- Manager membership/basic access.
- Admin Feed/Application/Rule management.
- Notifications basics.
- Audit basics.

This phase alone delivers major value.

---

# 80. Phase 2 — Buyer Marketplace

Build:

- Buyer onboarding/profile.
- Species support.
- Daily count-wise pricing.
- Payment options.
- Farmer buyer browsing/filtering.
- Call action.
- Buyer ratings.
- Mutual deal acceptance.
- One-active-deal rule.
- Withdrawal notifications.
- Buyer dashboard.
- Harvest workflow.
- Reconciliation.
- Revenue calculation.
- Pond financial update.

---

# 81. Phase 3 — Hatcheries

Build:

- Hatchery onboarding.
- Availability.
- Farmer browsing.
- Call.
- Seed agreement.
- Purchased + bonus PL.
- Packet data.
- Price.
- Mutual acceptance.
- Connect seed to pond.
- Hatchery reviews.

---

# 82. Phase 4 — Advanced Farm Operations

Potential features:

- Worker assignments.
- Daily work tasks.
- Water quality:
  - pH.
  - DO.
  - salinity.
  - temperature.
  - alkalinity.
  - ammonia.
- Mortality.
- Disease/treatment records.
- Weather.
- Photos.
- IoT sensor integration.
- Inventory management.
- Purchase ledger.
- Feed stock.
- Application stock.
- Advanced profit & loss.
- PDF/Excel reports.
- Multi-language rollout.

Do not mix all these into MVP.

---

# 83. Development Roadmap — Start to Finish

## Stage 0 — Domain Validation

Before coding calculations:

Interview:

- 5–10 Vannamei farmers.
- 3–5 Tiger farmers.
- Farm managers.
- 3+ buyers.
- 3+ hatcheries.

Confirm:

- Exact meaning of count.
- Feed percentage rules.
- How feed-derived biomass is used.
- Count sampling frequency.
- FCR convention.
- Seed pricing unit.
- Harvest grading process.
- Whether multiple counts exist in one harvest.
- Payment workflow.
- Typical application units.

Deliverable:

**Domain Rules v1**

No developer should invent biological rules.

---

# 84. Stage 1 — UX Wireframes

Create low-fidelity wireframes before coding.

Must wireframe:

- Login.
- Farmer onboarding.
- Home ponds.
- Create pond.
- Pond detail.
- Daily Records.
- Add feed.
- Add application.
- Count update.
- Pond Insights.
- Calculator.
- Buyer list.
- Buyer detail/prices.
- Deal state.
- Harvest reconciliation.
- Hatchery list.
- Seed agreement.
- Admin core screens.

Test with real farmers.

Measure:

- Can user add Feed 1 without explanation?
- Can user understand cumulative feed?
- Can user find Count Update?
- Can owner identify ponds missing today's data?

---

# 85. Stage 2 — Visual Design

Build design system in Figma:

- Colors.
- Type scale.
- Spacing.
- Buttons.
- Form fields.
- Cards.
- Bottom nav.
- Dialogs.
- Status chips.
- Tables.
- Charts.
- Empty/loading/error states.

Create high-fidelity screens.

Prototype most important flow:

```text
Home
→ Pond A
→ Daily Records
→ Add Feed
→ Saved
→ cumulative updated
```

---

# 86. Stage 3 — Backend Foundation

Set up:

- Supabase organizations/projects.
- Dev/staging/prod.
- Database migrations.
- Auth.
- Profiles.
- Farms.
- Members.
- Ponds.
- RLS.
- Audit.
- Seed data.
- Edge Function baseline.
- CI checks.

Write RLS tests before exposing production data.

---

# 87. Stage 4 — Flutter Foundation

Set up:

- Flutter pinned stable version.
- Flavors:
  - dev.
  - staging.
  - prod.
- Riverpod.
- Router.
- Theme.
- Localization.
- API client.
- Auth session handling.
- Error reporting.
- Analytics.
- Secure configuration.
- Linting.
- Unit test baseline.

---

# 88. Stage 5 — Farm Operations Build

Order:

1. Auth.
2. Farmer profile.
3. Farm.
4. Pond.
5. Home pond dashboard.
6. Daily feed.
7. Application catalog.
8. Application entry.
9. Count.
10. Calculation engine.
11. Pond Insights.
12. Calculator.
13. Manager access.
14. Activity log.
15. Notifications.

Do not start buyer marketplace until the farm core feels reliable.

---

# 89. Stage 6 — Admin Console

Can be built in parallel after schema stabilizes.

Build first:

- Login/admin authorization.
- Feed products.
- Feed prices.
- Application defaults.
- Feed rules.
- Reference shrimp prices.
- Users basic view.
- Audit log.

This is necessary because the mobile calculation engine depends on your managed rules/prices.

---

# 90. Stage 7 — Buyer Module

Build:

1. Buyer onboarding.
2. Price board.
3. Farmer marketplace.
4. Call.
5. Deal state machine.
6. Notifications.
7. Single active commitment.
8. Harvest submissions.
9. Matching.
10. Finalization.
11. Revenue.
12. Reviews.

State machine tests are essential.

---

# 91. Stage 8 — Hatchery Module

Build:

1. Hatchery onboarding.
2. Availability.
3. Farmer discovery.
4. Seed transaction.
5. Mutual confirmation.
6. Pond allocation.
7. Review.

---

# 92. Stage 9 — QA

Test on:

- Low-cost Android phone.
- Modern Android.
- iPhone.
- Slow network.
- Offline/online transition.
- Small screen.
- Large text.

Test farm configurations:

- 1 pond.
- 20 ponds.
- 100 ponds later.

Test users:

- Owner only.
- Owner + manager.
- Multiple managers.

---

# 93. Automated Testing Strategy

## Unit tests

Calculation engine:

- DOC.
- ABW.
- Feed cumulative.
- Feed average.
- Biomass.
- Growth.
- Cost.
- Revenue.
- FCR.
- Count stale logic.

## Widget tests

- Feed entry.
- Application picker.
- Count warning.
- Buyer prices.
- Harvest mismatch.

## Integration tests

- Farmer onboarding → pond → feed.
- Manager access.
- Deal mutual acceptance.
- Withdrawal.
- Harvest completion.
- Seed agreement → pond.

## Backend tests

- RLS.
- Unique active deal.
- Idempotency.
- Unauthorized access.
- Transactions.

---

# 94. Calculation Test Examples

## Cumulative feed

Input:

```text
15.4
20.6
```

Expected:

```text
36.0 kg
```

## ABW

If:

```text
count = 50 shrimp/kg
```

Expected:

```text
ABW = 20 g
```

## Biomass

```text
population = 180,000
ABW = 20 g
```

Expected:

```text
3,600 kg
```

## Feed at 3.5%

```text
biomass = 3,600 kg
ratio = 0.035
```

Expected:

```text
126 kg/day
```

Add tests for decimal rounding.

---

# 95. Financial Precision

Never use floating-point binary types for money.

PostgreSQL:

- `numeric(14,2)` or suitable precision.

Dart:

- Prefer integer minor units for currency or decimal package.

Weights can use decimal precision appropriate for field data.

Define one rounding policy.

Example:

- Display feed: 1 decimal or 2 decimals.
- Money: 2 decimals.
- Biomass: kg or tonnes depending size.

---

# 96. Date/Timezone Design

Farm operations are day-based.

Store:

- UTC timestamp for event history.
- Local `record_date` for daily operational grouping.

Farm has timezone.

For example:

Feed added at 11:50 PM local belongs to local farm date, not accidentally next UTC date.

---

# 97. Performance

For 20 ponds:

Home query should not execute 20 separate network calls.

Create server/database view/RPC returning pond cards with:

- Today feed total.
- Latest count.
- Count age.
- Estimated biomass.
- Alerts.

Paginate histories.

Index:

- `pond_feed_entries(pond_id, feed_date)`
- `count_samples(pond_id, sample_date desc)`
- `buyer_prices(buyer_id, price_date, species)`
- `buyer_deals(pond_id, status)`
- `notifications(user_id, created_at desc)`

---

# 98. Database Constraints

Use database constraints for facts that must never be violated.

Examples:

```text
feed quantity > 0
survival > 0 and <= 100
count > 0
weight > 0
rating between 1 and 5
```

Foreign keys.

Unique constraints.

For one active buyer commitment per pond, consider a partial unique index such as:

```sql
UNIQUE (pond_id)
WHERE status IN ('REQUESTED', 'CONFIRMED', 'HARVESTING')
```

Exact states depend on final model.

---

# 99. Idempotency

Mobile networks may retry.

Critical write operations should accept an idempotency key:

- Deal request.
- Deal acceptance.
- Withdrawal.
- Harvest submission.
- Seed agreement confirmation.

If same request arrives twice, it must not create duplicate transactions.

---

# 100. Backups and Disaster Recovery

Before launch:

- Automatic database backups.
- Restore procedure documented.
- Storage backup policy.
- Production migration rollback plan.
- Test restoration before relying on backups.

Define RPO/RTO targets as product grows.

---

# 101. Environments

## Development

Developer data only.

## Staging

Realistic sample farms.

Can be used for field QA.

## Production

Real users.

Never copy production phone numbers/financial data into development without anonymization.

---

# 102. CI/CD

On pull request:

- Dart formatting.
- Flutter analyze.
- Unit tests.
- Backend tests.
- SQL migration lint/review.
- Next.js lint/typecheck/test.

On merge:

- Deploy staging.
- Run integration smoke tests.

Production:

- Manual approval initially.
- Database migration first with backward-compatible strategy.
- Deploy backend.
- Deploy Admin.
- Release mobile.

---

# 103. App Store Release

Android first is recommended because farm users are likely to have broad Android usage, but validate target audience.

Prepare:

- App icon.
- Screenshots.
- Privacy policy.
- Terms.
- Account deletion process.
- Data safety declaration.
- Support contact.
- Versioning.
- Release notes.
- Internal testing.
- Closed beta.
- Production rollout.

For iOS:

- App Store privacy declarations.
- OTP behavior testing.
- Push notification setup/APNs.
- Review account if needed.

---

# 104. Beta Program

Recruit:

- 10–20 farmers.
- Mix one-pond and multi-pond.
- At least 2 managers.
- A few buyers later.
- Hatcheries later.

Run real daily farm use.

Watch:

- Missing data.
- Drop-offs.
- Incorrect units.
- Count misunderstanding.
- Feed session behavior.
- Calculation disputes.
- Network failures.

Do not scale marketplace until daily farm records are trustworthy.

---

# 105. Product Metrics

Farm core:

- Weekly active farms.
- % active ponds with daily feed entry.
- Average days/month recorded.
- Count update compliance.
- Time to add feed.
- Farm retention after 4/8/12 weeks.

Marketplace:

- Active buyers posting daily rates.
- Buyer profile views → calls.
- Calls → deal requests.
- Deal completion rate.
- Harvest reconciliation mismatch rate.

Hatchery:

- Availability updates.
- Calls.
- Seed agreements.
- Pond connections.

---

# 106. Recommended MVP Acceptance Criteria

## Pond creation

Given farmer enters:

- Pond A.
- Vannamei.
- Purchased PL 180,000.
- Bonus PL 20,000.
- Survival 90%.

System stores:

```text
Total PL = 200,000
Initial estimated survivors = 180,000
```

## Feed

Given:

```text
Feed 1 = 15.4
Feed 2 = 20.6
```

UI shows cumulative:

```text
15.4
36.0
```

## Custom application

When farmer creates `Custom Mineral X`:

- It is available next time for same farm.
- It is not visible as default to unrelated farms.

## Count stale

If latest count is 9 days old:

- Pond card shows warning.
- Pond Insights requests count update.
- Current estimate clearly marked unavailable/stale.

## Deal

If Pond A has active buyer commitment:

- Second commitment request is blocked server-side.
- After withdrawal, it becomes possible.
- Original buyer is notified.

## Harvest

Completed only when:

- Both submissions match.
- Farmer final accepts.
- Buyer final accepts.

---

# 107. Screens to Design

## Farmer

1. Splash/session restore.
2. Phone login.
3. OTP.
4. Role selection.
5. Farmer profile.
6. Create farm.
7. Home/pond list.
8. Add pond.
9. Pond detail.
10. Daily Records.
11. Feed edit sheet.
12. Application picker.
13. Add custom application.
14. Count sample.
15. Pond Insights.
16. Feed history.
17. Application history.
18. Count history.
19. Calculator home.
20. Calculator result.
21. Buyers list.
22. Buyer detail.
23. Buyer prices.
24. Deal request.
25. Deal active.
26. Harvest submission.
27. Harvest comparison.
28. Harvest completion.
29. Hatchery list.
30. Hatchery detail.
31. Seed agreement.
32. Connect seed to pond.
33. Review.
34. Activity/notifications.
35. Team.
36. Profile/settings.

## Buyer

1. Buyer onboarding.
2. Dashboard.
3. Price board.
4. Farmer deal request.
5. Active deal.
6. Harvest.
7. Purchase history.
8. Reviews.
9. Profile.

## Hatchery

1. Hatchery onboarding.
2. Dashboard.
3. Availability.
4. Seed agreements.
5. Agreement detail.
6. Reviews.
7. Profile.

## Admin

1. Dashboard.
2. Users.
3. Feed catalog.
4. Feed price editor.
5. Applications.
6. Shrimp prices.
7. Feed rules.
8. Buyers.
9. Hatcheries.
10. Reviews.
11. Transactions.
12. Audit.

---

# 108. UX Detail — Feed Bottom Sheet

Recommended interaction:

User taps Feed 1.

```text
Add Feed

Feed product
[CP Feed 3 ▼]

Quantity
[          15.4 ] kg

Current cumulative after this feed
15.4 kg

[Save Feed]
```

When Feed 2:

```text
Quantity 20.6 kg

Previous cumulative 15.4 kg
New cumulative      36.0 kg
```

This makes the calculation very obvious.

---

# 109. UX Detail — Application Picker

```text
Add Pond Application

Search applications...
[_____________________]

Recently used
Probiotic
Minerals
Salt

Common applications
BKC
Lime
Zeolite
...

Can't find it?
[+ Add new application]
```

After selection:

```text
Probiotic

Quantity
[2] [kg ▼]

Amount
[1250]

[Save]
```

---

# 110. UX Detail — Pond Insights

Example:

```text
Pond A
Vannamei • DOC 42

Latest count
56
3 days old

Estimated biomass
2,740 kg
Based on last 3 days avg feed + latest count
[How calculated?]

Growth
Daily      +0.24 g/day
Weekly     +1.68 g/week

Feed
Today      86.4 kg
Total      2,920 kg

Costs
Seed       ₹...
Feed       ₹...
Applications ₹...
Total      ₹...

Estimated stock value
₹...
```

Use a stale banner if count > 8 days.

---

# 111. UX Detail — Deal Lock

If a farmer already has active commitment:

On another buyer page:

```text
You already have an active request with Kumar Sea Foods
for Pond A.

You can still call this buyer, but to send a request you
must withdraw the existing request first.

[Call Buyer]
[View Active Request]
```

Do not make the farmer discover the restriction only after filling a form.

---

# 112. UX Detail — Harvest Match

```text
Harvest Confirmation

                 You       Buyer
Count            40        40        ✓
Weight           3820 kg   3820 kg   ✓
Price            ₹410      ₹410      ✓

Revenue
₹1,566,200

Everything matches.

[Agree & Confirm]
```

For mismatch, highlight only differing row.

---

# 113. UX Detail — Seed Purchase

```text
Seed Agreement

Hatchery
ABC Hatcheries

Species
Vannamei

Purchased seed
180,000

Bonus seed
20,000

Total received
200,000

Packets
20

Seed per packet
10,000

Price per seed
...

[Submit for Confirmation]
```

After both agree:

```text
Seed agreement confirmed

[Connect to Pond]
[Review Hatchery]
```

---

# 114. Open Questions That Must Be Finalized Before Calculation Development

These are business/domain decisions, not missing software capability.

1. What exactly does "count" mean in your farming/trading workflow: shrimp/kg?
2. Provide the complete Vannamei feed percentage table.
3. Provide the complete Tiger feed percentage table.
4. Are feed rules based on ABW ranges, count ranges, DOC, or a combination?
5. Is Pond Insights feed averaging exactly 3 days or 4 days?
6. Should today be part of that average?
7. Exact FCR convention to use before/after partial harvest.
8. Is platform shrimp reference price location-specific?
9. Are buyer prices always per kg?
10. Can a harvest contain multiple count grades?
11. Can one pond harvest to multiple buyers in the same cycle?
12. What is hatchery price unit: per PL, per 1,000 PL, packet, or flexible?
13. Can feed prices differ by region/dealer/farm?
14. Should a farm owner override platform feed price with their actual purchase price?
15. Which financial fields are hidden from managers/workers?

The architecture above supports these choices without redesigning the entire application.

---

# 115. Strong Recommendation on Feed Pricing

Your original idea is to maintain feed prices centrally.

For accurate farm profitability, eventually support two prices:

1. **Reference feed price** — platform-maintained.
2. **Actual farm purchase price** — optional owner-specific override.

Why:

A farmer may receive dealer discounts or pay transport charges.

If the app uses only one platform price, the expenditure is an estimate.

UI can show:

```text
Feed cost: ₹45,000 estimated
```

until actual farm pricing is provided.

This distinction makes financial reports trustworthy.

---

# 116. Strong Recommendation on "Estimated" vs "Actual"

Use explicit labels.

### Actual/recorded

- Feed entered.
- Application entered.
- Seed purchased.
- Harvested kg after agreement.
- Agreed sale price.
- Revenue after agreement.

### Estimated/derived

- Survival.
- Current shrimp population.
- Biomass before final harvest.
- Stock value.
- Feed-derived biomass.

Never mix these without labels.

---

# 117. Future Inventory Module

After MVP:

Feed inventory:

- Purchase feed.
- Bags/weight.
- Cost.
- Stock.
- Consumption from pond entries.
- Low-stock warning.

Application inventory similar.

This can connect manager entries to actual farm stock and help prevent leakage/waste.

Do not block MVP on inventory.

---

# 118. Future Water Quality Module

Likely high-value extension:

Daily/periodic:

- DO.
- pH morning/evening.
- Temperature.
- Salinity.
- Alkalinity.
- Ammonia.
- Nitrite.

Could correlate with:

- Feed.
- Growth.
- Mortality.
- Treatments.

Keep schema modular so it can be added later.

---

# 119. Future AI/Recommendations

Do not start with AI recommendations before reliable structured data exists.

Later, possible:

- Detect abnormal feed increase.
- Identify stale sampling.
- Predict harvest window.
- Compare pond performance.
- Flag unusual FCR.
- Summarize farm daily.
- Ask natural-language questions:
  - "Which pond has lowest growth this week?"
  - "Which manager did not update feed today?"

Recommendations must not be presented as veterinary/aquaculture guarantees.

---

# 120. Suggested Project Repository

```text
shrimp-platform/
  apps/
    mobile_flutter/
    admin_nextjs/

  supabase/
    migrations/
    functions/
    seed.sql/
    tests/

  packages/
    calculation_spec/
    shared_docs/

  docs/
    product/
    architecture/
    database/
    api/
    security/
    runbooks/
```

Flutter and TypeScript cannot literally share the same runtime models, but the business calculation specification can be centrally documented and tested across implementations.

---

# 121. Documentation Required During Development

Maintain:

- Product Requirements Document.
- Domain Rules.
- Calculation Specification.
- Database schema.
- RLS policy matrix.
- API/function contracts.
- Notification matrix.
- State machine diagrams.
- Design system.
- Test plan.
- Release checklist.
- Incident response runbook.
- Data deletion process.

This file can serve as the first master blueprint.

---

# 122. Recommended Team

Lean MVP:

- 1 Product Owner/domain expert.
- 1 UI/UX designer.
- 1–2 Flutter developers.
- 1 backend/full-stack developer familiar with PostgreSQL/Supabase.
- 1 QA engineer, possibly part-time initially.
- 1 Next.js developer or backend/full-stack person for Admin.
- Aquaculture expert/consultant for calculation validation.

One strong full-stack engineer can cover multiple roles early, but domain validation and QA should not be skipped.

---

# 123. Definition of Done for a Feature

A feature is not complete merely when the screen works.

Definition of Done:

- UX approved.
- Happy path implemented.
- Validation.
- Loading state.
- Empty state.
- Error state.
- Offline behavior decided.
- Authorization/RLS tested.
- Analytics event.
- Audit if required.
- Unit/widget/integration test.
- Accessibility check.
- Localization-ready.
- Staging QA.
- Product acceptance.

---

# 124. Production Launch Checklist

Before public launch:

- Domain calculations signed off.
- RLS penetration/access tests passed.
- Admin MFA enabled.
- Backup restore tested.
- Crash reporting active.
- Analytics active.
- Privacy policy.
- Terms.
- Account deletion.
- Support process.
- App Store/Play Store disclosures.
- Phone OTP abuse limits.
- Notification delivery tested.
- Historical pricing snapshot tested.
- Deal race-condition tested.
- Harvest reconciliation tested.
- Stale count tested.
- Offline feed drafts tested.
- Beta feedback resolved.
- Production monitoring dashboard.
- Incident contacts/runbook.

---

# 125. Suggested First 10 Development Tickets

1. Initialize Flutter app with flavors, Riverpod, routing, theme and Supabase.
2. Create database migrations for profile/farm/member/pond.
3. Implement phone OTP and role onboarding.
4. Build farm + pond creation.
5. Build farmer Home with multi-pond cards.
6. Implement feed product catalog + daily feed sessions.
7. Implement cumulative feed UX and history.
8. Implement default/custom pond application picker.
9. Implement count sample and 8-day freshness.
10. Implement calculation engine v1 with unit tests.

After these, build Pond Insights.

---

# 126. Suggested Engineering Milestones

## Milestone A — "I can run my farm records"

A farmer can:

- Sign in.
- Create Pond A.
- Add feed.
- Add applications.
- Update count.
- See history.

## Milestone B — "The app understands my pond"

App calculates:

- DOC.
- ABW.
- Biomass estimate.
- Growth.
- Costs.
- Stock value.

## Milestone C — "My manager can operate the farm"

- Team invitation.
- Permissions.
- Entry attribution.
- Owner overview.

## Milestone D — "I can find and commit to a buyer"

- Buyer prices.
- Deal.
- Withdrawal.
- Notifications.

## Milestone E — "Harvest becomes a verified transaction"

- Dual submissions.
- Matching.
- Agreement.
- Revenue.

## Milestone F — "Seed purchase connects directly to production"

- Hatcheries.
- Seed agreements.
- Pond connection.

---

# 127. Architecture Decisions Summary

Use:

- **Flutter** for farmer/buyer/hatchery mobile app.
- **Dart**.
- **Riverpod** for state management.
- **go_router** for routing.
- **Supabase/PostgreSQL** for core backend.
- **Supabase Auth** for identity.
- **RLS** for data authorization.
- **Supabase Edge Functions** for critical server business logic.
- **FCM** for push notifications.
- **Next.js + TypeScript** for admin console.
- **Sentry** for monitoring.
- **GitHub Actions** for CI/CD.
- Local cache/offline queue for farm data entry.
- Database-configured versioned biological/feed rules.
- Historical transaction price snapshots.

---

# 128. Final Product Shape

The application should feel simple to a farmer:

```text
Open app
→ See ponds
→ Tap Pond A
→ Add today's feed/applications
→ View current pond insight
```

while the backend safely handles:

```text
Permissions
Calculations
Rule versions
Price history
Financial totals
Marketplace state
Mutual confirmations
Notifications
Auditing
```

That separation is the key to making the product both **easy to use** and **strong enough to scale**.

---

# 129. Official Framework References Checked for This Blueprint

The stack recommendation was checked against current official documentation in September 2026.

- Flutter documentation / stable release notes:
  https://docs.flutter.dev/release/release-notes

- Flutter installation/documentation:
  https://docs.flutter.dev/install

- Supabase Database:
  https://supabase.com/docs/guides/database/overview

- Supabase Auth:
  https://supabase.com/docs/guides/auth

- Supabase Edge Functions:
  https://supabase.com/docs/guides/functions

- Firebase Cloud Messaging for Flutter:
  https://firebase.google.com/docs/cloud-messaging/flutter/get-started

- Next.js:
  https://nextjs.org/

---

# 130. Immediate Next Step

Before implementation begins, create two follow-up specifications from this blueprint:

1. **Domain Calculation Specification**
   - The complete Vannamei and Tiger count/weight/feed-percentage rules.
   - Biomass formulas.
   - 3-day/4-day feed averaging policy.
   - FCR definition.
   - survival logic.
   - partial harvest rules.
   - rounding and units.

2. **UI/UX Screen Specification**
   - Every screen.
   - Every field.
   - Navigation.
   - Empty/loading/error states.
   - Permissions by role.
   - Wireframes.

Once those are approved, freeze MVP scope and begin the database schema + Flutter foundation.

---

## End of Blueprint
