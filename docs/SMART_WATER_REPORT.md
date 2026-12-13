# Smart pond water report

## Farmer workflow

Open **Quick Input → Water Report**, select the pond, enter the lab readings,
and tap **Generate Smart Report** beside the existing Save action. The report
runs on the device and works in demo and production modes without a model API.
It uses the current form values every time it is generated. Returning to the
form keeps the draft available for corrections.

A report can be generated from a partial panel. A blank means unmeasured;
zero means a measured zero. A partial report lists the missing evidence and
cannot claim that the pond is safe. Saving still requires the full existing
lab panel, pond area and depth. A complete preview offers **Save water record**.
The original **Save** action remains available. **Copy complete report** includes
findings, input values, reporting bases, sources and the rules version.

The report includes:

- A pond summary and priority level, with urgent oxygen or shrimp distress
  findings ahead of mineral adjustments.
- Each finding's measured evidence, potential shrimp impact, management
  steps, and treatments or actions to avoid.
- A parameter review with operating references and salinity-based mineral
  comparisons. Composition comparisons are not toxicity thresholds.
- Missing measurements, follow-up checks, and links to scientific sources.

## Input meaning

DOC is **days of culture**, starting at 1 on the stocking date. It is not
dissolved organic carbon. The pond species, selected date and mapped area come
from the current pond. An unmapped legacy pond needs its area entered.

Alkalinity and hardness are mg/L as CaCO3; bicarbonates are mg/L as HCO3.
Calcium, magnesium, potassium, sodium and chloride are elemental ion readings,
not calcium hardness or product concentrations. Salinity is ppt.

Ammonia must explicitly choose one of these bases:

- **Not confirmed**: the report requests lab clarification and withholds a
  numerical ammonia safety interpretation.
- **All results as nitrogen**: total ammonia (TAN), ionised NH4-N, and
  un-ionised NH3-N are all mg/L as N.
- **Compounds**: total ammonia is mg/L as NH3 equivalent, ionised ammonia is
  mg/L as NH4+, and un-ionised ammonia is mg/L as NH3. If the lab uses a
  different or mixed convention, leave the basis unconfirmed.

Nitrite has a separate selector for mg/L NO2-N, mg/L NO2, or unconfirmed.
Historical records remain unconfirmed; no old result is reinterpreted.

Optional pond conditions are dissolved oxygen (mg/L), temperature (°C),
chloride (mg/L as Cl), same-day morning/evening pH, and observed shrimp distress.
Use oxygen and temperature from the same sample period as the main pH reading.
The form does not replace missing values with zero or infer chloride from
salinity. Saving ammonia fractions and nitrite accepts up to four decimal
places, matching their database columns; finer readings are rejected instead
of silently rounded. Previews preserve entered precision.

## Interactions and limits

For the example **DOC 5, salinity 2 ppt**, the report checks early-crop
acclimation and mineral composition together. It does not require marine
salinity or claim that age alone determines ideal mineral concentrations.

For **low pH with elevated calcium relative to salinity**, the report flags
calcium additions and rapid pH correction as conflicts. It reviews alkalinity,
ammonia, sodium and oxygen before conditionally discussing calcium-free
buffering with a qualified farm professional. No chemical amount is prescribed.

Other checks cover pH/ammonia, oxygen/nitrite, buffering and nitrification,
major ions, lab consistency, and same-day pH variation. The app does not
calculate ammonia speciation from an unvalidated saline-water formula.

This is a versioned screening tool for vannamei, not a disease diagnosis or a
validated guarantee of pond safety. References vary by system, laboratory
method and acclimation. It does not model all combinations, track weather or
recent treatments, or infer trends from a single sample. Older sample dates are labeled historical
and ask for current measurements before action. Unsupported species
require species-specific review. Complete readings can still require
professional interpretation. Changes to thresholds and recommendations should
receive aquaculture specialist review and field validation before broad use.
The source rationale is in [SMART_WATER_SOURCES_RESEARCH.md](SMART_WATER_SOURCES_RESEARCH.md).

## Deployment

Apply migrations in order, including:

1. `202609270002_quick_input.sql` and `202609270003_quick_record_details.sql` (base water-report table and panel).
2. `202609280001_backdated_feed_and_sodium.sql` (the required `sodium` column).
3. `202610020002_water_report_parameters.sql` (ammonia fractions, nitrite and pond context).
4. `202610020003_smart_water_context.sql` (lab bases and optional conditions).

If saving returns `PGRST204` for `sodium`, the live project is missing the
`202609280001` change or PostgREST has a stale schema cache. Confirm the
migration history in that same Supabase project, apply all pending migrations
in timestamp order, then run `notify pgrst, 'reload schema';`. Do not clear
app storage or reinstall to fix this server-side error. The separately
installed Preview APK uses on-device demo storage and cannot make a PostgREST
water-report request.

On 3 October 2026, zero-row REST checks against the supplied live project
confirmed that these columns are physically absent: `sodium`,
`ionised_ammonia`, `un_ionised_ammonia`, `nitrites`, `days_of_culture`,
`pond_area_acres`, and `water_depth_feet`. The later `ammonia_basis` column is
present, so migration history needs review before any database update. The
live APK can generate a report, but Save will continue to fail until the
missing water migrations are applied. The project dashboard link alone does
not provide authenticated database administration from this workspace.

The new columns inherit the existing water-report row-level security, active
crop validation and ownership checks. Saved measurements keep their original
values and bases. Generating or copying a report does not write to the server.
Save persists the water readings and context; copied report text is the
exportable report artifact. No remote migration is applied by this code change.

The arm64 preview APK uses demo mode and installs as **BlueTrace Preview** with
package ID `com.aqualedger.aqualedger_mobile.preview`, alongside the existing
live app. It can test report generation and local demo records. A live APK
requires the Supabase project URL and publishable key to be supplied as build
configuration; the service-role key must never be compiled into the app. To
rebuild the separate demo preview, set `AQUALEDGER_PREVIEW_APK=1` for the
`flutter build apk --release --split-per-abi --target-platform android-arm64`
command. Omit that flag for the normal live package ID. The four large PNG
assets have lossless WebP counterparts with identical decoded pixels to keep
the arm64 APK below 28 MB.

## Validation

From `apps/mobile_flutter`:

```sh
flutter analyze
flutter test test/smart_water_report_test.dart test/smart_water_report_screen_test.dart test/smart_water_workflow_test.dart test/quick_input_test.dart
```

From the repository root, with local Docker:

```sh
bash scripts/test-pond-database.sh
```

Domain scenarios cover treatment conflicts, unit conversion, missing evidence,
plausibility, and prioritization. Widget tests cover report navigation, current
form values, optional context persistence, copy, and narrow/large-text layouts.
Database tests check defaults, rejected inputs, crop context and ownership.
