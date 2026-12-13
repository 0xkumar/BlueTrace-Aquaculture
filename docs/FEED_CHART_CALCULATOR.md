# Species calculator — owner charts, 20 September 2026

Source: the two images supplied by the product owner. First image: BT/Monodon
(Tiger shrimp). Second image: Vannamei. Both contain 48 rows, from 3 to 50 g,
and daily feed quantities for 100,000 surviving shrimp (one lakh).

The independent mobile calculator now uses these charts in both connected
and demo builds. It does not save farm records or publish backend feed rules.
Existing pond insights and their versioned database rules are a separate flow;
this change does not replace those rules or recalculate historical snapshots.

## Inputs and equations

Let W be average body weight in grams, R the chart feed percentage, N the
surviving shrimp population, F the total daily feed in kilograms, and S the
original number of PL stocked (including any stocked bonus PL).

- Daily feed: F = (N × W / 1000) × R / 100.
- Estimated biomass: B = F / (R / 100), in kilograms.
- Estimated surviving shrimp: N = B × 1000 / W.
- Survival percentage, when original stocking is entered: 100 × N / S.
- Daily feed takes exactly two inputs: count in shrimp/kg and estimated surviving shrimp (not a percentage).
- Area in square metres: A = acres × 4046.8564224.
- Vannamei density: population / (A × average water depth in metres), shrimp/m³.
- Monodon density: population / A, shrimp/m². Water depth is not required.
- Feet are converted to metres using 0.3048.

Density accepts either total PL stocked or estimated surviving shrimp. They
are alternative numerators, not a division of stocked PL by survival. Using
survivors is labelled **estimated current density**, not initial stocking density.

## Chart selection and precision

For a printed count (for example 41.7 shrimp/kg), use its exact chart body
weight (24 g). The chart counts are rounded; dividing 1000 by a printed count
would otherwise introduce small inconsistencies with its published ration.
For other counts, W = 1000 / count and the feed percentage is interpolated
linearly between adjacent whole-gram rows. Interpolated results are labelled.
No extrapolation beyond the printed count range 20–333.3 is performed.

Calculations use full precision until display. The printed kg/day column is
preserved as a reference, rounded to one decimal as in the supplied image.
For example, Vannamei at 41 g computes 71.75 kg per lakh; the chart prints 71.8.
Feed codes and tray g/kg are copied as categorical reference data, not
interpolated. Vannamei retains both Code (V) and Code (T) without assuming a
meaning beyond the supplied labels. No tray count or feeding schedule is inferred.

Feed-based survival and biomass are estimates, not observed headcounts or
weighed biomass. If inferred survival exceeds 100%, the calculator displays
the value and an input-check warning instead of silently clamping it.
Results are cleared on changes to inputs, species, tool, or units.

## Check examples

The current app offers Vannamei only. Legacy Tiger/Monodon calculator links
use Vannamei calculations; the original Monodon chart remains available in
the domain layer for a future release.
Four gradient menu cards open separate feed, survival, biomass and density
pages. Inputs have example placeholders, not prefilled values. Optional
survival percentage inputs and calculation workings are collapsed; the full
chart opens separately. Back returns to the Vannamei calculator menu, including when a detail page
was opened directly.

| Inputs | Result |
| --- | --- |
| Tiger, count 50, 100,000 surviving shrimp | 20 g, 2.9%, 58 kg/day |
| Vannamei, count 50, 100,000 surviving shrimp | 20 g, 2.7%, 54 kg/day |
| Vannamei, count 50, 54 kg/day | 2,000 kg biomass; 100,000 estimated surviving shrimp |
| Above plus 125,000 originally stocked | 80% estimated survival |
| Tiger, one acre, 100,000 shrimp | 24.71 shrimp/m² |
| Vannamei, one acre, 2 m average water depth, 100,000 shrimp | 12.36 shrimp/m³ |

Implementation: `lib/core/domain/feeding_chart.dart` and
`lib/features/farmer/chart_calculator_screen.dart` in the mobile app.
Tests cover every chart row, forward/inverse calculations, interpolation,
species-specific density units, invalid inputs and small-screen interactions.
