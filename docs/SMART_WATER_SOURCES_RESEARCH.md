# Smart pond water report: evidence and limits

Research checked on 2026-10-02 for Pacific white shrimp (Penaeus/Litopenaeus vannamei). This note records the scientific rationale for implementation and review. Operating references, review triggers, and demonstrated toxicity are different things; the report must label them accordingly.

## General operating references

[ICAR-CIBA, Shrimp Crop Insurance Farm Record Book (2024), final PDF page](https://ciba.res.in/wp-content/uploads/2024/11/Shrimp-crop-insurance-Farm-Record-Book.pdf) provides pH 7.5–8.5, temperature 28–32 °C, dissolved oxygen above 4 mg/L, TAN below 1 mg/L, and nitrite nitrogen below 0.25 mg/L. Its alkalinity entry reads “> 120-200 mg/L as CaCO3”; 120–200 can be presented as an operating reference, with no implication that every outside value causes injury. Its ammonia entry includes NH3 below 0.1 mg/L but does not make the nitrogen versus molecular basis sufficiently explicit for that number to become an NH3-N cutoff. The listed marine salinity and fixed mineral values should not be imposed on inland water at 2 ppt. The same publication emphasizes measurement, aeration, feed observation, clean pond bottoms, and expert review when disease occurs.

## Salinity, minerals, and early crop context

[Auburn/Alabama Cooperative Extension, Pacific White Shrimp Farming in Alabama: Use of Low-Cost Salt Mixtures (2021)](https://www.aces.edu/blog/topics/aquaculture/pacific-white-shrimp-farming-in-alabama-use-of-low-cost-salt-mixtures/) reports successful low-salinity culture and explains why salinity alone cannot establish adequate ionic composition. The article explicitly states that individual ion requirements and useful ratios are incompletely understood and depend on the rest of the water chemistry. It supports checking sodium, potassium, calcium, and magnesium together, particularly in inland water.

[Claude Boyd, Revisiting ionic imbalance in low-salinity shrimp aquaculture (2018)](https://www.globalseafood.org/advocate/revisiting-ionic-imbalance-in-low-salinity-shrimp-aquaculture/) gives diluted-seawater comparison factors, in mg/L per ppt: sodium 304.35, potassium 11.01, calcium 11.59, magnesium 39.13. At 2 ppt these give approximately 609, 22, 23, and 78 mg/L respectively. These are composition references, not minimum requirements or upper toxicity limits. Mineral profiles vary with source geology; potassium and magnesium can decline through soil interactions and dilution. The source also explains the distinction between elemental calcium and calcium hardness. Some article text has apparent transcription errors; do not copy the stated charge sign or unverified molar-ratio numbers into software.

Implementation inference: DOC means days of culture here. Five days of culture should prompt review of acclimation, recent changes, feeding, and shrimp behavior. No reviewed source supports a universal DOC-based formula for mineral targets. A calcium result above the diluted-seawater reference should be described as an imbalance requiring context, not calcium poisoning. Never recommend raising all other minerals simply to match an isolated calcium result.

## Low pH with high calcium

[Claude Boyd, The importance of liming materials in aquaculture (2016)](https://www.globalseafood.org/advocate/the-importance-of-liming-materials-in-aquaculture/) distinguishes calcium carbonate, dolomite, hydroxides, and sodium bicarbonate. Calcium-containing treatments add calcium; rapid lime reactions can cause large pH increases. Bicarbonate is soluble and can restore alkalinity consumed by nitrification without adding calcium. Limestone dissolution depends on water chemistry and may be limited in already buffered saline water.

Implementation inference: low pH must be interpreted with alkalinity, current oxygen, sampling time, and possible excess carbon dioxide. For low pH plus relatively high calcium, suppress routine hydrated lime, quicklime, limestone, dolomite, calcium chloride, and gypsum recommendations. If alkalinity is adequate, investigate respiration, carbon dioxide, source water, and measurement quality first. If alkalinity is confirmed low, a qualified farm professional can assess a calcium-free bicarbonate correction after reviewing sodium, ammonia risk, and oxygen. The app should not prescribe a dose, promise that bicarbonate is automatically safe, or suggest caustic soda/acid to chase a single pH reading.

## Ammonia identity and pH interaction

[US EPA, Ammonia](https://www.epa.gov/caddis/ammonia) explains that ammonia speciation requires total ammonia, pH, temperature, and ionic strength. The [EPA 2013 freshwater ammonia criteria document](https://nepis.epa.gov/Exe/ZyPURL.cgi?Dockey=P100VT5L.TXT) describes the freshwater Emerson relation: pKa = 0.09018 + 2729.92/(273.2 + temperature in °C), with NH3 fraction = 1/(1 + 10^(pKa − pH)). This is a freshwater chemical-equilibrium estimate, not a shrimp toxicity standard. If used for saline water, label it as a freshwater screening estimate without salinity correction; do not present it as measured NH3.

[Claude Boyd, Ammonia toxicity degrades animal health, growth (2013)](https://www.globalseafood.org/advocate/ammonia-toxicity-degrades-animal-health-growth/) describes the increase in un-ionized ammonia fraction with pH and temperature, and adverse effects of prolonged exposure. Its warmwater NH3-N guidance spans 0.05–0.15 mg/L and is explicitly approximate. Product review triggers within this range must not be described as lethal concentrations. It supports managing feed loading and aeration; zeolite and bacterial additions are not guaranteed remedies.

Implementation requirements: distinguish TAN as N, NH3-N, NH3 as molecule, and an unknown basis. Never silently reinterpret legacy “ammonia” values. Only calculate from confirmed TAN as N and compatible pH/temperature measurements. NH3-N multiplied by approximately 17/14 yields molecular NH3. Raising pH while ammonia is present can worsen exposure; surface this conflict before suggesting alkalinity correction. Missing ammonia data prevents a claim that correction is safe.

## Nitrite and oxygen

[Claude Boyd, Nitrite toxicity affected by species susceptibility, environmental conditions (2014)](https://www.globalseafood.org/advocate/nitrite-toxicity-affected-by-species-susceptibility-environmental-conditions/) describes chloride competition and stronger nitrite concerns in low-salinity water. Low oxygen compounds respiratory stress. Published acute lethal concentrations vary markedly with conditions and should not be converted into universal pond safety cutoffs. The cited 20:1 chloride:nitrite-N treatment rule is for channel catfish and must not become a vannamei salt prescription. The article contains an apparent “below” versus “above” oxygen typo in its controls section; do not reproduce it.

[Claude Boyd, Dissolved oxygen dynamics (2018)](https://www.globalseafood.org/advocate/dissolved-oxygen-dynamics/) identifies below 3 mg/L as stressful for shrimp and explains the risk from very low oxygen. [Boyd, Dissolved oxygen is a major concern in aquaculture (2022)](https://www.globalseafood.org/advocate/dissolved-oxygen-is-a-major-concern-in-aquaculture-heres-why/) explains nighttime decline and the need to match feeding and biomass to available oxygen.

Implementation inference: oxygen below 3 mg/L warrants urgent aeration and farm review; a 5 mg/L management goal provides margin above the general minimum. Check dawn and shrimp-level oxygen, working aerators, and backup power. Avoid disturbing anaerobic sediment. During oxygen stress, defer carbon/molasses additions and other interventions that can increase oxygen demand. Nitrite must identify NO2-N versus NO2; molecular nitrite divided by approximately 46/14 gives nitrite nitrogen. Salinity cannot substitute for a measured chloride result.

## Report design requirements

- Show measured, estimated, missing, and out-of-range inputs separately. Zero is a real result; a blank is not zero.
- Report sample context and trends, and do not combine incompatible sampling times to imply precise ammonia exposure.
- Explain the finding, likely shrimp impact, conditional management, conflicting treatments, and what to recheck.
- Put immediate oxygen or animal-distress actions before mineral balancing.
- Require confirmed safe, compatible source water and farm biosecurity review before suggesting exchange. Do not prescribe a fixed percentage from incomplete measurements.
- Provide no chemical dose without the extra evidence needed for one: verified volume, product composition, reliable tests, current farm conditions, and professional review.
- Do not diagnose a disease or promise prevention, survival, or complete coverage of all possible pond conditions from a chemistry panel.
