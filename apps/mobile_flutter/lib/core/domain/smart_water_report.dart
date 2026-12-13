/// Deterministic, source-linked pond-water screening; never a dose or diagnosis.
library;

enum WaterRisk { unknown, reference, watch, action, urgent }

enum AmmoniaBasis { unknown, nitrogen, compound }

enum NitriteBasis { unknown, nitrogen, ion }

class WaterReportInput {
  WaterReportInput({
    required this.pondName,
    required this.species,
    required this.reportDate,
    required this.daysOfCulture,
    required Map<String, double> readings,
    this.pondAreaAcres,
    this.waterDepthFeet,
    this.ammoniaBasis = AmmoniaBasis.unknown,
    this.nitriteBasis = NitriteBasis.unknown,
    this.shrimpDistress = false,
  }) : readings = Map.unmodifiable(readings) {
    if (daysOfCulture < 0) {
      throw const FormatException('Days of culture must be at least 0.');
    }
    for (final e in this.readings.entries) {
      if (!_labels.containsKey(e.key)) {
        throw FormatException('Unrecognised parameter: ${e.key}.');
      }
      final max = switch (e.key) {
        'ph' || 'ph_morning' || 'ph_evening' => 14.0,
        'salinity' => 100.0,
        'temperature' => 60.0,
        'dissolved_oxygen' => 30.0,
        'chloride' => 100000.0,
        _ => 99999999.99,
      };
      if (!e.value.isFinite || e.value < 0 || e.value > max) {
        throw FormatException(
          '${_labels[e.key]} is outside its accepted measurement range. Check value and units.',
        );
      }
    }
    if (pondAreaAcres != null &&
        (!pondAreaAcres!.isFinite ||
            pondAreaAcres! < 0.0001 ||
            pondAreaAcres! > 25000)) {
      throw const FormatException(
        'Pond area must be between 0.0001 and 25000 acres.',
      );
    }
    if (waterDepthFeet != null &&
        (!waterDepthFeet!.isFinite ||
            waterDepthFeet! < 0.01 ||
            waterDepthFeet! > 100)) {
      throw const FormatException(
        'Water depth must be between 0.01 and 100 feet.',
      );
    }
  }
  final String pondName;
  final String species;
  final DateTime reportDate;
  final int daysOfCulture;
  final Map<String, double> readings;
  final double? pondAreaAcres;
  final double? waterDepthFeet;
  final AmmoniaBasis ammoniaBasis;
  final NitriteBasis nitriteBasis;
  final bool shrimpDistress;
}

class WaterFinding {
  WaterFinding({
    required this.id,
    required this.title,
    required this.risk,
    required List<String> evidence,
    required this.impact,
    required List<String> actions,
    required List<String> avoid,
    required List<String> sourceIds,
  }) : evidence = List.unmodifiable(evidence),
       actions = List.unmodifiable(actions),
       avoid = List.unmodifiable(avoid),
       sourceIds = List.unmodifiable(sourceIds);
  final String id;
  final String title;
  final WaterRisk risk;
  final List<String> evidence;
  final String impact;
  final List<String> actions;
  final List<String> avoid;
  final List<String> sourceIds;
}

class WaterParameterAssessment {
  const WaterParameterAssessment({
    required this.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.risk,
    required this.interpretation,
    required this.reference,
  });
  final String key;
  final String label;
  final double? value;
  final String unit;
  final WaterRisk risk;
  final String interpretation;
  final String reference;
}

class WaterReportSource {
  const WaterReportSource({
    required this.id,
    required this.title,
    required this.url,
  });
  final String id;
  final String title;
  final String url;
}

class SmartWaterReport {
  SmartWaterReport({
    required this.input,
    required this.generatedAt,
    required this.version,
    required this.risk,
    required this.summary,
    required List<WaterFinding> findings,
    required List<WaterParameterAssessment> parameters,
    required List<String> missingInformation,
    required List<String> nextSteps,
    required List<WaterReportSource> sources,
  }) : findings = List.unmodifiable(findings),
       parameters = List.unmodifiable(parameters),
       missingInformation = List.unmodifiable(missingInformation),
       nextSteps = List.unmodifiable(nextSteps),
       sources = List.unmodifiable(sources);
  final WaterReportInput input;
  final DateTime generatedAt;
  final String version;
  final WaterRisk risk;
  final String summary;
  final List<WaterFinding> findings;
  final List<WaterParameterAssessment> parameters;
  final List<String> missingInformation;
  final List<String> nextSteps;
  final List<WaterReportSource> sources;
  String toPlainText() {
    final b = StringBuffer()
      ..writeln('SMART POND WATER REPORT — ${input.pondName}')
      ..writeln('Species: ${input.species} | DOC: ${input.daysOfCulture}')
      ..writeln(
        'Area: ${input.pondAreaAcres?.toString() ?? 'Not supplied'} acres | Average depth: ${input.waterDepthFeet?.toString() ?? 'Not supplied'} feet',
      )
      ..writeln(
        'Reported shrimp distress: ${input.shrimpDistress ? 'Yes' : 'No'}',
      )
      ..writeln(
        'Ammonia basis: ${input.ammoniaBasis.name} | Nitrite basis: ${input.nitriteBasis.name}',
      )
      ..writeln('Sample date: ${input.reportDate.toIso8601String()}')
      ..writeln('Generated: ${generatedAt.toIso8601String()} | Rules: $version')
      ..writeln('Priority: ${risk.name.toUpperCase()}')
      ..writeln(summary)
      ..writeln('\nPARAMETERS');
    for (final p in parameters) {
      b.writeln(
        '${p.label}: ${p.value == null ? 'Not supplied' : '${p.value!} ${p.unit}'} [${p.risk.name}]\n${p.interpretation}\nReference: ${p.reference}',
      );
    }
    for (final f in findings) {
      b
        ..writeln('\n${f.title} [${f.risk.name}]')
        ..writeln(f.evidence.join('\n'))
        ..writeln('Impact on shrimp: ${f.impact}')
        ..writeln('Manage: ${f.actions.join(' ')}')
        ..writeln('Avoid: ${f.avoid.join(' ')}')
        ..writeln('Sources: ${f.sourceIds.join(', ')}');
    }
    if (missingInformation.isNotEmpty) {
      b.writeln(
        '\nINFORMATION NEEDED\n${missingInformation.map((s) => '• $s').join('\n')}',
      );
    }
    b.writeln('\nNEXT STEPS\n${nextSteps.map((s) => '• $s').join('\n')}');
    for (final s in sources) {
      b.writeln('\n[${s.id}] ${s.title}\n${s.url}');
    }
    b.writeln(
      '\nSample-based screening cannot establish pond safety or diagnose disease. Trends, sampling time, stock condition and local assessment can change interpretation. No chemical dose is prescribed.',
    );
    return b.toString();
  }
}

const _labels = <String, String>{
  'ph': 'pH',
  'salinity': 'Salinity',
  'total_alkalinity': 'Total alkalinity',
  'bicarbonates': 'Bicarbonates',
  'calcium': 'Calcium',
  'magnesium': 'Magnesium',
  'total_hardness': 'Total hardness',
  'potassium': 'Potassium',
  'sodium': 'Sodium',
  'total_ammonia': 'Total ammonia',
  'ionised_ammonia': 'Ionised ammonia',
  'un_ionised_ammonia': 'Un-ionised ammonia',
  'nitrites': 'Nitrite',
  'dissolved_oxygen': 'Dissolved oxygen',
  'temperature': 'Water temperature',
  'chloride': 'Chloride',
  'ph_morning': 'Morning pH',
  'ph_evening': 'Evening pH',
};
const _factors = <String, double>{
  'sodium': 304.35,
  'magnesium': 39.13,
  'calcium': 11.59,
  'potassium': 11.01,
};
const _sources = <WaterReportSource>[
  WaterReportSource(
    id: 'ciba2024',
    title: 'ICAR-CIBA: Shrimp crop insurance farm record book',
    url:
        'https://ciba.res.in/wp-content/uploads/2024/11/Shrimp-crop-insurance-Farm-Record-Book.pdf',
  ),
  WaterReportSource(
    id: 'boyd2018',
    title:
        'Boyd: Revisiting ionic imbalance in low-salinity shrimp aquaculture',
    url:
        'https://www.globalseafood.org/advocate/revisiting-ionic-imbalance-in-low-salinity-shrimp-aquaculture/',
  ),
  WaterReportSource(
    id: 'boyd2016',
    title: 'Boyd: The importance of liming materials in aquaculture',
    url:
        'https://www.globalseafood.org/advocate/the-importance-of-liming-materials-in-aquaculture/',
  ),
  WaterReportSource(
    id: 'boyd2013',
    title: 'Boyd: Ammonia toxicity degrades animal health, growth',
    url:
        'https://www.globalseafood.org/advocate/ammonia-toxicity-degrades-animal-health-growth/',
  ),
  WaterReportSource(
    id: 'epa_ammonia',
    title: 'US EPA CADDIS: Ammonia and environmental interactions',
    url: 'https://www.epa.gov/caddis/ammonia',
  ),
  WaterReportSource(
    id: 'boyd_oxygen',
    title: 'Boyd: Dissolved oxygen dynamics',
    url: 'https://www.globalseafood.org/advocate/dissolved-oxygen-dynamics/',
  ),
  WaterReportSource(
    id: 'boyd_nitrite',
    title: 'Boyd: Nitrite toxicity and environmental conditions',
    url:
        'https://www.globalseafood.org/advocate/nitrite-toxicity-affected-by-species-susceptibility-environmental-conditions/',
  ),
];
// Keep trace measurements and values near a screening boundary unchanged.
String _n(double x) {
  final raw = x.toString();
  return raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw;
}

String _approx(double x) =>
    x.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
int _rank(WaterRisk r) => switch (r) {
  WaterRisk.reference => 0,
  WaterRisk.unknown => 1,
  WaterRisk.watch => 2,
  WaterRisk.action => 3,
  WaterRisk.urgent => 4,
};

SmartWaterReport generateSmartWaterReport(
  WaterReportInput input, {
  DateTime? now,
}) => _ReportBuilder(input).generate(now);

class _ReportBuilder {
  _ReportBuilder(this.input);
  final WaterReportInput input;
  bool historicalSample = false;
  final findings = <WaterFinding>[];
  final missing = <String>[];
  final risks = <String, WaterRisk>{};
  final interpretations = <String, String>{};
  final references = <String, String>{};
  Map<String, double> get r => input.readings;
  double? get ph => r['ph'];
  double? get sal => r['salinity'];
  double? get alk => r['total_alkalinity'];
  double? get oxygen => r['dissolved_oxygen'];
  double? get temp => r['temperature'];
  bool get vannamei {
    final s = input.species.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    return s.contains('vannamei') ||
        s == 'whitelegshrimp' ||
        s == 'pacificwhiteshrimp';
  }

  double? nitrogen(String key) {
    final v = r[key];
    if (v == null || input.ammoniaBasis == AmmoniaBasis.unknown) return null;
    return input.ammoniaBasis == AmmoniaBasis.nitrogen
        ? v
        : v * 14 / (key == 'ionised_ammonia' ? 18 : 17);
  }

  double? get tan => nitrogen('total_ammonia');
  double? get nh3 => nitrogen('un_ionised_ammonia');
  double? get nitrite =>
      r['nitrites'] == null || input.nitriteBasis == NitriteBasis.unknown
      ? null
      : r['nitrites']! * (input.nitriteBasis == NitriteBasis.ion ? 14 / 46 : 1);
  List<double> get phValues =>
      [ph, r['ph_morning'], r['ph_evening']].whereType<double>().toList();
  double? get lowestPh =>
      phValues.isEmpty ? null : phValues.reduce((a, b) => a < b ? a : b);
  double? get highestPh =>
      phValues.isEmpty ? null : phValues.reduce((a, b) => a > b ? a : b);
  bool get highCalcium =>
      vannamei &&
      r['calcium'] != null &&
      sal != null &&
      sal! > 0 &&
      r['calcium']! > 11.59 * sal! * 1.25;
  bool get ammoniaRisk =>
      tan == null || nh3 == null || tan! >= 1 || nh3! >= 0.05;
  void assess(String k, WaterRisk risk, String text, String reference) {
    risks[k] = risk;
    interpretations[k] = text;
    references[k] = reference;
  }

  void add(
    String id,
    String title,
    WaterRisk risk,
    List<String> evidence,
    String impact,
    List<String> actions,
    List<String> avoid,
    List<String> sources,
  ) {
    findings.add(
      WaterFinding(
        id: id,
        title: title,
        risk: risk,
        evidence: evidence,
        impact: impact,
        actions: actions,
        avoid: avoid,
        sourceIds: sources,
      ),
    );
  }

  SmartWaterReport generate(DateTime? now) {
    final generatedAt = now ?? DateTime.now();
    final today = DateTime.utc(
      generatedAt.year,
      generatedAt.month,
      generatedAt.day,
    );
    final sampleDay = DateTime.utc(
      input.reportDate.year,
      input.reportDate.month,
      input.reportDate.day,
    );
    if (sampleDay.isAfter(today)) {
      throw const FormatException(
        'The water sample date cannot be in the future.',
      );
    }
    historicalSample = sampleDay.isBefore(today);
    _context();
    if (historicalSample) {
      add(
        'historical_sample',
        'This sample describes an earlier pond condition',
        WaterRisk.watch,
        [
          'Sample date: ${input.reportDate.toIso8601String().split('T').first}.',
        ],
        'Oxygen, pH and nitrogen can change quickly. An older result cannot establish the current exposure or treatment need.',
        [
          'Measure current oxygen, pH, temperature and nitrogen before acting on this report.',
          'If shrimp are distressed now, check oxygen and obtain on-site help immediately.',
        ],
        [
          'Do not apply a chemical or change feeding solely because of an old reading.',
        ],
        ['ciba2024', 'boyd_oxygen'],
      );
    }
    _oxygenTemperature();
    // Reconcile laboratory results before discussing a corrective product.
    _consistency();
    _nitrogen();
    _phAlkalinity();
    _salinityMinerals();
    findings.sort((a, b) {
      final n = _rank(b.risk).compareTo(_rank(a.risk));
      return n == 0 ? a.id.compareTo(b.id) : n;
    });
    final overall = findings.fold(
      WaterRisk.reference,
      (WaterRisk a, b) => _rank(b.risk) > _rank(a) ? b.risk : a,
    );
    return SmartWaterReport(
      input: input,
      generatedAt: generatedAt,
      version: '1.0.0',
      risk: overall,
      summary: historicalSample
          ? 'Historical sample: these findings describe the recorded conditions. Recheck current water and shrimp before acting; follow urgent oxygen guidance if distress is present now.'
          : switch (overall) {
              WaterRisk.urgent =>
                'Act on urgent findings immediately. Check oxygen and shrimp behaviour, and review the combined findings before any water treatment.',
              WaterRisk.action =>
                'Some readings or interactions need prompt review. Check shrimp and oxygen, confirm results, then plan gradual correction with your farm technician.',
              WaterRisk.watch =>
                'Some readings differ from operating references or need contextual review. Confirm trends and the full water profile before treatment.',
              WaterRisk.unknown =>
                'Missing measurements or unconfirmed units prevent a reliable overall assessment.',
              WaterRisk.reference =>
                'Assessed readings do not trigger the review bands. A single sample cannot establish pond safety; check daily variation and shrimp response.',
            },
      findings: findings,
      parameters: _parameters(),
      missingInformation: missing,
      nextSteps: [
        if (historicalSample)
          'Collect a current sample before choosing a treatment or changing feeding.'
        else if (input.shrimpDistress || oxygen != null && oxygen! < 3)
          'Check oxygen and shrimp immediately; operate aeration and contact on-site support.',
        'Confirm sampling time, meter calibration, chemical units and inconsistent laboratory results.',
        'Measure oxygen before dawn and pH morning and late afternoon; record feeding, moulting, mortality and recent treatments.',
        'Resolve the highest-priority interaction before supplementation. Use trends and local technical advice for treatment selection.',
        'Retest after intervention. Verify source-water safety and match temperature, pH and salinity before gradual exchange.',
      ],
      sources: _sources,
    );
  }

  void _context() {
    const core = [
      'ph',
      'salinity',
      'total_alkalinity',
      'calcium',
      'magnesium',
      'potassium',
      'sodium',
      'total_ammonia',
      'nitrites',
      'dissolved_oxygen',
      'temperature',
    ];
    for (final k in core) {
      if (!r.containsKey(k)) {
        missing.add('${_labels[k]}: a current measurement is needed.');
      }
    }
    if (input.ammoniaBasis == AmmoniaBasis.unknown) {
      missing.add(
        'Confirm ammonia units: all as nitrogen, or TAN as NH3 equivalent / ionised NH4+ / un-ionised NH3.',
      );
    }
    if (input.nitriteBasis == NitriteBasis.unknown) {
      missing.add('Confirm nitrite as NO2-N or NO2−.');
    }
    if (nh3 == null) {
      missing.add(
        'Measured un-ionised ammonia with its unit basis, or a qualified assessment using current TAN, pH, temperature and salinity.',
      );
    }
    if (r['ph_morning'] == null || r['ph_evening'] == null) {
      missing.add(
        'Paired morning and late-afternoon pH from the same day to assess daily variation.',
      );
    }
    if (oxygen != null) {
      missing.add(
        'Confirm oxygen includes pre-dawn and bottom-water checks; a daytime spot reading can miss stress.',
      );
    }
    if (input.pondAreaAcres == null || input.waterDepthFeet == null) {
      missing.add(
        'Verified pond area and average depth are needed for any later treatment plan.',
      );
    }
    if (sal != null && sal! < 5 && r['chloride'] == null) {
      missing.add(
        'Measured chloride: salinity alone cannot establish protection from nitrite.',
      );
    }
    if (!vannamei) {
      add(
        'species_scope',
        'Species-specific interpretation is limited',
        WaterRisk.unknown,
        [
          'Recorded species: ${input.species}. This ruleset is designed for vannamei.',
        ],
        'Tolerance depends on species and life stage. General chemistry checks remain useful; vannamei mineral comparisons are withheld.',
        [
          'Request species-specific review of operating ranges and acclimation history.',
        ],
        [
          'Do not transfer vannamei mineral references or treatments directly to another species.',
        ],
        ['ciba2024', 'boyd2018'],
      );
    }
    if (core.any((k) => !r.containsKey(k)) ||
        input.ammoniaBasis == AmmoniaBasis.unknown ||
        input.nitriteBasis == NitriteBasis.unknown ||
        nh3 == null ||
        !vannamei) {
      add(
        'incomplete_data',
        'Available measurements cannot establish pond safety',
        WaterRisk.unknown,
        ['${r.length} of ${_labels.length} supported measurements supplied.'],
        'An acceptable mineral result can coexist with oxygen stress, ammonia risk or unmeasured daily variation.',
        [
          'Collect missing readings, confirm units and regenerate the report.',
          'Inspect shrimp and compare repeated measurements taken at similar times.',
        ],
        [
          'An unflagged or unmeasured parameter must not be interpreted as safe.',
          'Do not start chemical treatment solely from a partial report.',
        ],
        ['ciba2024', 'epa_ammonia'],
      );
    }
    if (input.shrimpDistress) {
      add(
        'shrimp_distress',
        'Shrimp distress needs immediate on-site assessment',
        WaterRisk.urgent,
        ['Shrimp distress was reported by the farmer.'],
        'Surface crowding, weak swimming or feed refusal can signal oxygen stress, toxic water or disease; this report cannot identify the cause.',
        [
          'Check dissolved oxygen immediately at several depths and locations; inspect and operate aeration.',
          'Pause feeding while distress is assessed and contact a farm technician or aquatic-animal health professional promptly.',
          'Retest pH, temperature and ammonia; record affected areas and recent treatments.',
        ],
        [
          'Do not wait for every laboratory result before checking oxygen.',
          'Do not add a chemical mixture or prescribe antibiotics from this report.',
        ],
        ['ciba2024', 'boyd_oxygen'],
      );
    }
  }

  void _oxygenTemperature() {
    if (oxygen != null) {
      final x = oxygen!;
      final risk = x < 3
          ? WaterRisk.urgent
          : x <= 4
          ? WaterRisk.action
          : WaterRisk.reference;
      assess(
        'dissolved_oxygen',
        risk,
        x <= 4
            ? 'Below the >4 mg/L operating reference; check pre-dawn and bottom water.'
            : 'Above the operating reference at sampling; the daily minimum remains unknown.',
        'ICAR-CIBA: >4 mg/L. <3 mg/L is an immediate-response screening trigger, not a lethality limit.',
      );
      if (x <= 4) {
        add(
          'low_oxygen',
          'Dissolved oxygen needs priority attention',
          risk,
          ['Dissolved oxygen is ${_n(x)} mg/L.'],
          'Low oxygen reduces feeding and stresses shrimp. It also limits aerobic processing of ammonia and nitrite.',
          [
            'Operate aeration, check power and backup equipment, and inspect circulation.',
            x < 3
                ? 'Pause feeding until oxygen and shrimp behaviour recover; seek immediate on-site support.'
                : 'Adjust feeding to tray response while oxygen recovers.',
            'Retest before dawn and near the bottom; inspect organic loading and bloom changes.',
          ],
          [
            'Aeration does not directly remove dissolved ammonium or nitrite.',
            'Avoid carbon/molasses and other oxygen-consuming additions while oxygen is low.',
            'Avoid disturbing anaerobic sediment or adding chemical oxygen products without professional assessment.',
          ],
          ['ciba2024', 'boyd_oxygen'],
        );
      }
    }
    if (temp != null) {
      final x = temp!;
      final risk = x < 20 || x > 35
          ? WaterRisk.action
          : x < 28 || x > 32
          ? WaterRisk.watch
          : WaterRisk.reference;
      assess(
        'temperature',
        risk,
        risk == WaterRisk.reference
            ? 'Within the operating reference at sampling.'
            : 'Outside the operating reference; evaluate daily changes, oxygen and feeding response.',
        'ICAR-CIBA: 28–32 °C. <20 or >35 °C are app priority-review triggers, not tolerance limits.',
      );
      if (risk != WaterRisk.reference) {
        add(
          'temperature_review',
          'Temperature changes the water-quality risk',
          risk,
          ['Water temperature is ${_n(x)} °C.'],
          'Temperature changes oxygen demand, feeding and the toxic ammonia fraction. Abrupt changes add stress.',
          [
            'Check temperature and oxygen through the day and inspect water-depth variation.',
            'Adjust feeding to oxygen and shrimp response; use a farm-specific temperature plan.',
          ],
          ['Avoid abrupt temperature changes or sudden water exchange.'],
          ['ciba2024', 'epa_ammonia'],
        );
      }
    }
  }

  void _phAlkalinity() {
    for (final k in ['ph', 'ph_morning', 'ph_evening']) {
      final x = r[k];
      if (x == null) continue;
      assess(
        k,
        x < 7 || x > 9
            ? WaterRisk.action
            : x < 7.5 || x > 8.5
            ? WaterRisk.watch
            : WaterRisk.reference,
        x < 7.5
            ? 'Low against the operating reference; investigate alkalinity, CO2 and daily variation.'
            : x > 8.5
            ? 'High against the reference; review bloom, ammonia and sampling time.'
            : 'Within the operating reference at sampling.',
        'ICAR-CIBA: pH 7.5–8.5. <7 or >9 is an app priority-review trigger.',
      );
    }
    if (lowestPh != null && lowestPh! < 7.5) {
      final sodium = r['sodium'];
      final sodiumReviewed =
          vannamei &&
          sodium != null &&
          sal != null &&
          sal! > 0 &&
          sodium >= 304.35 * sal! * 0.75 &&
          sodium <= 304.35 * sal! * 1.25;
      final chemistryConflicts = findings.any(
        (finding) =>
            finding.id == 'hardness_consistency' ||
            finding.id == 'ammonia_consistency',
      );
      final canDiscussBuffer =
          !historicalSample &&
          !input.shrimpDistress &&
          !chemistryConflicts &&
          highestPh != null &&
          highestPh! <= 8.5 &&
          r['calcium'] != null &&
          r['magnesium'] != null &&
          r['potassium'] != null &&
          r['total_hardness'] != null &&
          nitrogen('ionised_ammonia') != null &&
          alk != null &&
          alk! < 120 &&
          !ammoniaRisk &&
          oxygen != null &&
          oxygen! > 4 &&
          sodiumReviewed &&
          temp != null &&
          temp! >= 28 &&
          temp! <= 32 &&
          ph != null;
      add(
        'low_ph',
        'Low pH: investigate the cause before choosing a buffer',
        lowestPh! < 7 ? WaterRisk.action : WaterRisk.watch,
        [
          'Lowest supplied pH is ${_n(lowestPh!)}.',
          if (alk != null) 'Alkalinity is ${_n(alk!)} mg/L as CaCO3.',
          if (highCalcium)
            'Calcium is above the salinity comparison; this is not a toxicity diagnosis.',
        ],
        'Persistent low pH or large daily variation can stress shrimp and disturb microbial processes. Extra calcium does not address every cause of low pH.',
        [
          'Calibrate the pH meter; repeat morning and afternoon samples and check alkalinity and oxygen.',
          'Assess excess CO2, organic load, bloom change and acidic source water or soil with a farm technician.',
          if (canDiscussBuffer)
            'If repeat tests confirm low alkalinity and the technician has reviewed daily pH, shrimp condition, oxygen, sodium and ammonia together, they may consider sodium bicarbonate for buffering without adding calcium. Confirm product suitability and monitor pH and ammonia; this report gives no dose.'
          else
            'Defer pH-raising products until shrimp distress, conflicting lab results and daily pH variation have been resolved, and current alkalinity, sodium, oxygen, ammonia, temperature and salinity have been reviewed.',
        ],
        [
          if (highCalcium)
            'Avoid calcium-containing supplements, agricultural lime, dolomite, gypsum or calcium chloride solely to correct this pH.',
          'Do not apply quicklime or hydrated lime directly to a stocked pond.',
          if (ammoniaRisk)
            'Raising pH can increase toxic NH3; ammonia is elevated or not adequately characterised.',
          'Do not add minerals to chase a single pH reading.',
        ],
        ['ciba2024', 'boyd2016', 'boyd2018', 'epa_ammonia'],
      );
    }
    if (highestPh != null && highestPh! > 8.5) {
      add(
        'high_ph',
        'High pH increases concern about ammonia',
        highestPh! > 9 ? WaterRisk.action : WaterRisk.watch,
        [
          'Highest supplied pH is ${_n(highestPh!)}.',
          if (tan != null) 'TAN is ${_n(tan!)} mg/L as N.',
        ],
        'Higher pH shifts ammonia toward toxic NH3. An afternoon bloom peak can also precede low overnight oxygen.',
        [
          'Repeat pH in the morning and afternoon and measure oxygen before dawn.',
          'Check TAN, measured NH3 and temperature together; review feeding, organic loading and bloom condition.',
          'Seek a gradual correction plan if high pH persists.',
        ],
        [
          'Do not add lime or other pH-raising products.',
          'Do not abruptly acidify the pond or kill a bloom; sudden changes can reduce oxygen.',
        ],
        ['ciba2024', 'epa_ammonia'],
      );
    }
    final morning = r['ph_morning'];
    final evening = r['ph_evening'];
    if (morning != null && evening != null && (evening - morning).abs() > 0.5) {
      final swing = (evening - morning).abs();
      add(
        'ph_swing',
        'Daily pH variation needs review',
        swing > 1 ? WaterRisk.action : WaterRisk.watch,
        [
          'Morning ${_n(morning)}, evening ${_n(evening)}: difference ${_n(swing)} pH units.',
          '>0.5 review and >1 priority review are app heuristics, not toxicity limits.',
        ],
        'Large variation may reflect weak buffering or strong photosynthesis and respiration. Oxygen and NH3 risk change during the day.',
        [
          'Confirm both readings are from the same day and comparable locations.',
          'Check alkalinity, bloom condition and pre-dawn oxygen before correction.',
        ],
        [
          'Do not treat only the morning reading or apply sudden pH correction.',
        ],
        ['ciba2024', 'boyd2016', 'epa_ammonia'],
      );
    }
    if (alk != null) {
      final x = alk!;
      final risk = x < 80
          ? WaterRisk.action
          : x < 120 || x > 200
          ? WaterRisk.watch
          : WaterRisk.reference;
      assess(
        'total_alkalinity',
        risk,
        x < 120
            ? 'Below the operating reference: less buffering against daily pH change and acid produced during nitrification.'
            : x > 200
            ? 'Above the operating reference; this alone does not establish toxicity or justify lowering alkalinity.'
            : 'Within the operating reference; also check daily pH variation.',
        'ICAR-CIBA operating reference: 120–200 mg/L as CaCO3. <80 is an app priority-review trigger.',
      );
      if (x < 120) {
        add(
          'low_alkalinity',
          'Low alkalinity reduces buffering',
          risk,
          [
            'Total alkalinity is ${_n(x)} mg/L as CaCO3.',
            if (tan != null && tan! >= 1 || nitrite != null && nitrite! >= 0.25)
              'Ammonia or nitrite also exceeds a screening reference.',
          ],
          'Alkalinity buffers pH and is consumed during nitrification. Weak buffering and low oxygen can undermine biological nitrogen processing.',
          [
            'Repeat the alkalinity titration and track daily pH, oxygen and nitrogen results.',
            'Restore oxygen first if low; review feeding and sludge management.',
            'Select any buffering product only after checking calcium, sodium and ammonia; obtain a measured treatment plan.',
          ],
          [
            'Do not add lime automatically to a stocked pond.',
            if (highCalcium)
              'Avoid calcium-based correction while calcium is above its salinity comparison.',
            if (ammoniaRisk)
              'Defer pH-raising products while ammonia risk is elevated or unknown.',
            'A probiotic does not correct inadequate oxygen or buffering.',
          ],
          ['ciba2024', 'boyd2016', 'epa_ammonia'],
        );
      }
      if (x > 200) {
        add(
          'high_alkalinity',
          'Alkalinity is above the operating reference',
          WaterRisk.watch,
          [
            'Total alkalinity is ${_n(x)} mg/L as CaCO3; operating reference 120–200.',
          ],
          'A higher value supplies buffering and is not by itself evidence of toxicity. Its meaning depends on pH, ions and source water.',
          [
            'Confirm units and titration; review pH and sodium and compare with source water.',
          ],
          [
            'Do not add more buffer or use acid solely to force alkalinity into a reference band.',
          ],
          ['ciba2024', 'boyd2016'],
        );
      }
    }
    if ((lowestPh != null && lowestPh! < 7.5 || alk != null && alk! < 120) &&
        ammoniaRisk) {
      add(
        'buffer_ammonia_guardrail',
        'Ammonia limits pH-raising treatment choices',
        WaterRisk.action,
        [
          'Low pH or alkalinity is present.',
          tan == null || nh3 == null
              ? 'Ammonia risk is not adequately characterised by confirmed TAN and measured NH3.'
              : 'TAN or measured NH3 reaches a screening trigger.',
        ],
        'Increasing pH can raise the toxic NH3 fraction even when a buffer appears appropriate for pH alone.',
        [
          'Check ammonia units, TAN, NH3, pH, temperature, salinity and oxygen before considering a buffer.',
          'Prioritise oxygen and investigate the low-pH cause with a technician.',
        ],
        [
          'Defer pH-raising products, including sodium bicarbonate, until this interaction is assessed.',
          'Do not apply quicklime or hydrated lime directly to stocked water.',
        ],
        ['epa_ammonia', 'boyd2016'],
      );
    }
  }

  void _salinityMinerals() {
    if (sal != null) {
      final x = sal!;
      assess(
        'salinity',
        x < 5 || x > 40 ? WaterRisk.watch : WaterRisk.reference,
        x < 5
            ? 'Low-salinity culture: check actual ion composition, chloride and acclimation.'
            : x > 40
            ? 'Elevated salinity: review evaporation, acclimation and the measured ion profile.'
            : 'Interpret with stock acclimation and ion composition; salinity alone cannot establish suitability.',
        '<5 ppt identifies low-salinity review conditions; >40 ppt is an app review trigger, not a universal tolerance limit.',
      );
      if (x < 5) {
        add(
          'low_salinity_context',
          'Low salinity makes the mineral balance important',
          WaterRisk.watch,
          [
            'Salinity is ${_n(x)} ppt; DOC is ${input.daysOfCulture}.',
            if (input.daysOfCulture <= 14)
              'Early culture: the ≤14-day marker is a review heuristic, not a mineral target.',
          ],
          'Shrimp regulate body salts. Inland low-salinity water may lack particular ions even when hardness is adequate; recently stocked shrimp need acclimation and moulting observation.',
          [
            'Review hatchery and pond salinity, acclimation history, feeding, swimming and moulting response.',
            'Measure potassium, magnesium, calcium, sodium and actual chloride; compare source water and crop history.',
            'Make confirmed corrections gradually under farm technical guidance.',
          ],
          [
            'Do not infer chloride from salinity or total hardness.',
            'Do not add a complete mineral mixture because one ion is low.',
            'DOC alone does not set a mineral dose or a safe salinity.',
          ],
          ['boyd2018'],
        );
      }
      if (x > 40) {
        add(
          'high_salinity_context',
          'Review elevated salinity and gradual correction',
          WaterRisk.watch,
          ['Salinity is ${_n(x)} ppt; >40 ppt is an app review trigger.'],
          'Elevated or rapidly changing salinity increases osmoregulatory demands. Tolerance depends on stock history and life stage.',
          [
            'Verify the salinity meter and assess evaporation, source water and shrimp response.',
            'If dilution is needed, verify source-water safety and chemistry and plan gradual acclimation.',
          ],
          [
            'Do not abruptly dilute the pond or label high absolute mineral concentrations toxic without a salinity comparison.',
          ],
          ['boyd2018'],
        );
      }
    }
    for (final e in _factors.entries) {
      final key = e.key;
      final x = r[key];
      if (x == null) continue;
      if (!vannamei || sal == null || sal! <= 0) {
        assess(
          key,
          WaterRisk.unknown,
          'A mineral comparison requires confirmed vannamei species and salinity above zero. Concentration alone cannot establish deficiency or toxicity.',
          'No universal mineral target is applied.',
        );
        continue;
      }
      final comparison = e.value * sal!;
      final low = x < comparison * 0.75;
      final high = x > comparison * 1.25;
      final relation = low
          ? 'below'
          : high
          ? 'above'
          : 'near';
      final risk = low && sal! < 5 && (key == 'potassium' || key == 'magnesium')
          ? WaterRisk.action
          : low || high
          ? WaterRisk.watch
          : WaterRisk.reference;
      assess(
        key,
        risk,
        '${_labels[key]} is $relation the salinity-scaled seawater comparison; this is not a deficiency, toxicity or dose diagnosis.',
        '${_approx(comparison)} mg/L at ${_n(sal!)} ppt (${e.value} × salinity). ±25% is an app review band, not a biological optimum.',
      );
      if (low || high) {
        final impact = switch (key) {
          'calcium' =>
            'Calcium contributes to ionic balance and moulting. A value above the seawater comparison does not prove calcium toxicity; magnesium and potassium balance also matter.',
          'magnesium' =>
            'Magnesium supports ion regulation and enzyme function. Low availability can matter in low-salinity culture; total hardness can mask the individual balance.',
          'potassium' =>
            'Potassium supports ion regulation and cellular function. Low availability is a particular concern in inland low-salinity vannamei culture.',
          _ =>
            'Sodium contributes to osmoregulation; interpretation depends on chloride, salinity and the other ions.',
        };
        add(
          'mineral_$key',
          '${_labels[key]} is $relation the salinity comparison',
          risk,
          [
            'Measured ${_n(x)} mg/L; seawater comparison ${_approx(comparison)} mg/L at ${_n(sal!)} ppt.',
            'Deviation beyond ±25% triggers review; it is not a dose target or toxicity threshold.',
          ],
          impact,
          [
            'Confirm the laboratory result, salinity and units; compare source water and the complete ion profile.',
            low
                ? 'If shortage is confirmed alongside shrimp response, select an ion-specific gradual correction with a technician.'
                : 'Review recent mineral additions and source water before adding more of this ion.',
            if (key == 'calcium' && high && lowestPh != null && lowestPh! < 7.5)
              'Investigate low-pH causes and buffering; review ammonia, oxygen and sodium before selecting correction.',
          ],
          [
            high
                ? 'Do not supplement ${_labels[key]!.toLowerCase()} solely to match a generic mineral chart.'
                : 'Do not calculate a dose by subtracting this concentration from seawater composition.',
            if (key == 'calcium' && high)
              'Avoid routine calcium-containing lime, dolomite, gypsum or calcium chloride for this result.',
            'Do not chase a fixed mineral ratio or treat seawater composition as a toxicity boundary.',
          ],
          ['boyd2018'],
        );
      }
    }
  }

  void _consistency() {
    final hardness = r['total_hardness'];
    final ca = r['calcium'];
    final mg = r['magnesium'];
    if (hardness != null) {
      if (ca != null && mg != null) {
        final expected = 2.497 * ca + 4.118 * mg;
        final mismatch =
            (hardness - expected).abs() > (expected > 0 ? expected * 0.20 : 1);
        assess(
          'total_hardness',
          mismatch ? WaterRisk.watch : WaterRisk.reference,
          'Measured hardness ${_n(hardness)}; calcium and magnesium imply about ${_approx(expected)} mg/L as CaCO3. This checks data consistency, not animal health.',
          'Hardness ≈ 2.497 × Ca + 4.118 × Mg; ±20% is an app data-review tolerance.',
        );
        if (mismatch) {
          add(
            'hardness_consistency',
            'Hardness does not agree with calcium and magnesium',
            WaterRisk.watch,
            [
              'Measured ${_n(hardness)} versus calculated ${_approx(expected)} mg/L as CaCO3.',
              'The difference exceeds the app’s 20% review tolerance.',
            ],
            'A unit, method or sample mismatch can lead to unnecessary mineral treatment. Hardness does not describe potassium or sodium.',
            [
              'Confirm matched sample times, elemental mg/L for calcium/magnesium, and hardness as CaCO3.',
              'Ask the laboratory to reconcile the values before mineral treatment.',
            ],
            [
              'Do not interpret the mismatch as shrimp disease or automatically add hardness minerals.',
            ],
            ['boyd2018'],
          );
        }
      } else {
        assess(
          'total_hardness',
          WaterRisk.unknown,
          'Individual calcium and magnesium results are needed to interpret hardness.',
          'mg/L as CaCO3; no universal vannamei hardness target.',
        );
      }
    }
    if (r['bicarbonates'] != null) {
      assess(
        'bicarbonates',
        WaterRisk.unknown,
        'Bicarbonate contributes to alkalinity. Confirm HCO3− mg/L and review measured total alkalinity and pH before considering buffer.',
        '1 mg/L HCO3− ≈ 50/61 mg/L as CaCO3 alkalinity; other contributors depend on pH.',
      );
    }
    if (r['chloride'] != null) {
      assess(
        'chloride',
        WaterRisk.unknown,
        'Measured chloride helps interpret nitrite and ionic composition; no universal shrimp chloride:nitrite treatment ratio is applied.',
        'mg/L Cl−; assess with measured nitrite, salinity and stock acclimation.',
      );
    }
  }

  void _nitrogen() {
    for (final k in [
      'total_ammonia',
      'ionised_ammonia',
      'un_ionised_ammonia',
    ]) {
      if (r[k] == null) continue;
      final n = nitrogen(k);
      if (n == null) {
        assess(
          k,
          WaterRisk.unknown,
          'Unit basis unconfirmed: thresholds and speciation calculations are withheld.',
          'Confirm as N, or TAN as NH3 equivalent / NH4+ / NH3 mass.',
        );
      } else if (k == 'total_ammonia') {
        assess(
          k,
          n >= 1 ? WaterRisk.watch : WaterRisk.reference,
          '${_n(n)} mg/L as N. TAN includes NH4 and NH3; evaluate pH, temperature, salinity and measured NH3.',
          'ICAR-CIBA: TAN <1 mg/L. TAN alone is not an NH3 toxicity threshold.',
        );
      } else if (k == 'un_ionised_ammonia') {
        assess(
          k,
          n >= 0.1
              ? WaterRisk.action
              : n >= 0.05
              ? WaterRisk.watch
              : WaterRisk.reference,
          '${_n(n)} mg/L NH3-N; exposure, oxygen and shrimp condition modify risk.',
          'App screening: ≥0.05 mg/L NH3-N review, ≥0.10 priority review, informed by Boyd’s 0.05–0.15 warmwater guidance; not shrimp-specific safe/lethal limits.',
        );
      } else {
        assess(
          k,
          WaterRisk.unknown,
          '${_n(n)} mg/L NH4-N. Review with TAN and NH3; NH4 is not interchangeable with toxic NH3.',
          'No independent NH4 treatment threshold is applied.',
        );
      }
    }
    if (input.ammoniaBasis == AmmoniaBasis.unknown &&
        [
          'total_ammonia',
          'ionised_ammonia',
          'un_ionised_ammonia',
        ].any(r.containsKey)) {
      add(
        'ammonia_basis_unknown',
        'Confirm ammonia reporting units',
        WaterRisk.unknown,
        ['Ammonia was supplied without its nitrogen or compound basis.'],
        'NH3-N, NH3, NH4-N and NH4+ are different mass units. Misreading labels changes interpretation.',
        [
          'Check the test-kit or laboratory labels and select the exact basis.',
          'Measure pH, temperature and salinity alongside ammonia.',
        ],
        [
          'Do not treat total ammonia as measured NH3.',
          'Defer pH-raising products until ammonia risk is characterised.',
        ],
        ['epa_ammonia', 'boyd2013'],
      );
    }
    if (tan != null && tan! >= 1) {
      add(
        'elevated_tan',
        'Total ammonia exceeds the operating reference',
        highestPh != null && highestPh! > 8.5
            ? WaterRisk.action
            : WaterRisk.watch,
        [
          'TAN is ${_n(tan!)} mg/L as N; operating reference <1.',
          if (highestPh != null) 'Highest measured pH is ${_n(highestPh!)}.',
          'No NH3 concentration was estimated from TAN.',
        ],
        'TAN becomes more hazardous as pH or temperature increases. Organic loading, feeding and weak biological processing can contribute.',
        [
          'Measure NH3 with its basis and assess pH, temperature, oxygen and salinity together.',
          'Maintain oxygen and circulation, adjust feeding to actual response and review feed waste and bottom sludge.',
          'Before any gradual exchange, verify source-water safety and match its chemistry and temperature.',
        ],
        [
          'Do not raise pH or add lime while ammonia is elevated.',
          'Do not assume aeration directly removes ammonium or that zeolite reliably removes ammonia in saline water.',
          'Avoid an automatic probiotic, chemical or antibiotic prescription.',
        ],
        ['ciba2024', 'epa_ammonia', 'boyd2013'],
      );
    }
    if (nh3 != null && nh3! >= 0.05) {
      add(
        'un_ionised_ammonia',
        'Un-ionised ammonia needs attention',
        nh3! >= 0.1 ? WaterRisk.action : WaterRisk.watch,
        [
          'Measured NH3 converts to ${_n(nh3!)} mg/L NH3-N.',
          '0.05 / 0.10 mg/L are app screening triggers, not a diagnosis or universal safe limit.',
        ],
        'NH3 can impair gill function, feeding and growth and increase physiological stress. Exposure and oxygen affect the response.',
        [
          'Confirm promptly, inspect shrimp and check oxygen.',
          'Support oxygen, review feeding and organic loading, and obtain a technician’s correction and monitoring plan.',
        ],
        [
          'Do not apply pH-raising products; higher pH increases the NH3 fraction.',
          'Avoid abrupt acidification or unverified water exchange.',
        ],
        ['boyd2013', 'epa_ammonia'],
      );
    }
    final nh4 = nitrogen('ionised_ammonia');
    if (tan != null) {
      final sum = nh3 != null && nh4 != null ? nh3! + nh4 : null;
      final tolerance = tan! * 0.2 > 0.02 ? tan! * 0.2 : 0.02;
      final fractionExceedsTotal =
          (nh3 != null && nh3! > tan! + 0.00000001) ||
          (nh4 != null && nh4 > tan! + 0.00000001);
      if (fractionExceedsTotal ||
          (sum != null && (sum - tan!).abs() > tolerance)) {
        add(
          'ammonia_consistency',
          'Ammonia components do not reconcile',
          WaterRisk.watch,
          [
            'After conversion to N, TAN is ${_n(tan!)} mg/L.',
            if (sum != null) 'NH4-N + NH3-N is ${_n(sum)} mg/L.',
            if (fractionExceedsTotal)
              'An ammonia component exceeds the reported total; confirm the measurements and reporting basis.'
            else
              'Difference exceeds max(20% TAN, 0.02 mg/L), an app data-review tolerance.',
          ],
          'Different samples or reporting units can produce misleading toxicity and correction advice.',
          [
            'Confirm each reporting basis, sampling time and method with the laboratory; repeat if needed.',
          ],
          ['Do not choose treatment or derive NH3 from inconsistent results.'],
          ['epa_ammonia'],
        );
      }
    }
    if (r['nitrites'] != null) {
      if (nitrite == null) {
        assess(
          'nitrites',
          WaterRisk.unknown,
          'Reporting basis unconfirmed; NO2− and NO2-N cannot be compared directly.',
          'ICAR-CIBA: <0.25 mg/L as NO2-N.',
        );
        add(
          'nitrite_basis_unknown',
          'Confirm nitrite reporting units',
          WaterRisk.unknown,
          ['Nitrite basis was not confirmed as NO2-N or NO2−.'],
          'A unit mismatch changes comparison by 46/14. Actual chloride, oxygen and salinity also affect risk.',
          [
            'Check the lab or test-kit label; measure chloride in low-salinity water.',
          ],
          [
            'Do not derive salt doses from unknown units or a chloride ratio intended for fish.',
          ],
          ['ciba2024', 'boyd_nitrite'],
        );
      } else {
        assess(
          'nitrites',
          nitrite! >= 0.25 ? WaterRisk.action : WaterRisk.reference,
          '${_n(nitrite!)} mg/L NO2-N. Review actual chloride, salinity, oxygen and exposure.',
          'ICAR-CIBA: <0.25 mg/L as NO2-N; not a universal toxicity limit.',
        );
        if (nitrite! >= 0.25) {
          add(
            'elevated_nitrite',
            'Nitrite exceeds the operating reference',
            WaterRisk.action,
            [
              'Nitrite is ${_n(nitrite!)} mg/L NO2-N.',
              if (sal != null && sal! < 5)
                'Low salinity adds concern; measured chloride is ${r['chloride'] == null ? 'missing' : '${_n(r['chloride']!)} mg/L'}.',
              if (oxygen != null && oxygen! <= 4) 'Low oxygen is also present.',
            ],
            'Nitrite can impair oxygen transport and stress shrimp. Actual chloride, exposure and oxygen modify risk, especially in low-salinity water.',
            [
              'Confirm units, retest and check shrimp and oxygen first.',
              'Review feeding, organic loading, nitrification and alkalinity; aeration supports the process but does not directly remove nitrite.',
              'Measure chloride and obtain a vannamei-specific correction plan if risk persists.',
            ],
            [
              'Do not infer adequate chloride from salinity or automatically add salt.',
              'Do not apply a chloride:nitrite ratio developed for fish to shrimp.',
              'Avoid unverified source-water exchange.',
            ],
            ['ciba2024', 'boyd_nitrite'],
          );
        }
      }
    }
  }

  List<WaterParameterAssessment> _parameters() => _labels.entries.map((e) {
    final key = e.key;
    final value = r[key];
    final unit = switch (key) {
      'ph' || 'ph_morning' || 'ph_evening' => 'pH units',
      'salinity' => 'ppt',
      'temperature' => '°C',
      'total_alkalinity' || 'total_hardness' => 'mg/L as CaCO3',
      'nitrites' => switch (input.nitriteBasis) {
        NitriteBasis.nitrogen => 'mg/L as NO2-N',
        NitriteBasis.ion => 'mg/L as NO2−',
        _ => 'mg/L (basis unconfirmed)',
      },
      'total_ammonia' => switch (input.ammoniaBasis) {
        AmmoniaBasis.nitrogen => 'mg/L as N',
        AmmoniaBasis.compound => 'mg/L as NH3 equivalent',
        _ => 'mg/L (basis unconfirmed)',
      },
      'ionised_ammonia' => switch (input.ammoniaBasis) {
        AmmoniaBasis.nitrogen => 'mg/L as NH4-N',
        AmmoniaBasis.compound => 'mg/L as NH4+',
        _ => 'mg/L (basis unconfirmed)',
      },
      'un_ionised_ammonia' => switch (input.ammoniaBasis) {
        AmmoniaBasis.nitrogen => 'mg/L as NH3-N',
        AmmoniaBasis.compound => 'mg/L as NH3',
        _ => 'mg/L (basis unconfirmed)',
      },
      'bicarbonates' => 'mg/L as HCO3−',
      'chloride' => 'mg/L as Cl−',
      _ => 'mg/L',
    };
    return WaterParameterAssessment(
      key: key,
      label: e.value,
      value: value,
      unit: unit,
      risk: value == null ? WaterRisk.unknown : risks[key] ?? WaterRisk.unknown,
      interpretation: value == null
          ? 'Not measured or not supplied; no assessment is possible.'
          : interpretations[key] ?? 'Review with the full water profile.',
      reference:
          references[key] ??
          'No assessment without a confirmed measurement and unit.',
    );
  }).toList();
}
