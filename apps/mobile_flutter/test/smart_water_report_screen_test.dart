import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/smart_water_report.dart';
import 'package:aqualedger_mobile/features/farmer/smart_water_report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

SmartWaterReport _report({double? ammonia}) => SmartWaterReport(
  input: WaterReportInput(
    pondName: 'North pond with a long field name',
    species: 'vannamei',
    reportDate: DateTime(2026, 10, 2),
    daysOfCulture: 5,
    readings: {
      'ph': 6.8,
      'calcium': 180,
      'salinity': 2,
      'un_ionised_ammonia': ?ammonia,
    },
    pondAreaAcres: 1.25,
    waterDepthFeet: 4,
    ammoniaBasis: AmmoniaBasis.unknown,
    nitriteBasis: NitriteBasis.unknown,
    shrimpDistress: false,
  ),
  generatedAt: DateTime(2026, 10, 2, 9),
  version: 'test-1',
  risk: WaterRisk.action,
  summary: 'Low pH needs investigation alongside the measured calcium.',
  findings: [
    WaterFinding(
      id: 'ph-calcium',
      title: 'Low pH with elevated calcium',
      risk: WaterRisk.action,
      evidence: ['pH 6.8', 'Calcium 180 mg/L at salinity 2 ppt'],
      impact: 'Unstable pH can stress shrimp and affect feeding.',
      actions: [
        'Confirm the reading and measure alkalinity before a correction.',
        'Check dissolved oxygen before dawn and compare morning and evening pH.',
      ],
      avoid: [
        'Do not add hydrated lime to this pond without field assessment.',
      ],
      sourceIds: ['extension'],
    ),
  ],
  parameters: [
    if (ammonia != null)
      WaterParameterAssessment(
        key: 'un_ionised_ammonia',
        label: 'Un-ionised ammonia',
        value: ammonia,
        unit: 'mg/L as N',
        risk: WaterRisk.reference,
        interpretation: 'Below the review level; confirm trends.',
        reference: 'Check the laboratory unit basis.',
      ),
    const WaterParameterAssessment(
      key: 'ph',
      label: 'pH',
      value: 6.8,
      unit: '',
      risk: WaterRisk.action,
      interpretation: 'Below the operational reference range.',
      reference: 'Confirm a calibrated morning and evening reading.',
    ),
    const WaterParameterAssessment(
      key: 'calcium',
      label: 'Calcium',
      value: 180,
      unit: 'mg/L',
      risk: WaterRisk.watch,
      interpretation: 'Interpret against the measured salinity and other ions.',
      reference: 'No universal mineral correction applies to every pond.',
    ),
    const WaterParameterAssessment(
      key: 'dissolved_oxygen',
      label: 'Dissolved oxygen',
      value: null,
      unit: 'mg/L',
      risk: WaterRisk.unknown,
      interpretation: 'Not supplied; oxygen stress cannot be assessed.',
      reference: 'Measure near dawn and when shrimp appear stressed.',
    ),
  ],
  missingInformation: ['Dissolved oxygen', 'Alkalinity and morning/evening pH'],
  nextSteps: ['Confirm the meter reading and observe shrimp before treatment.'],
  sources: [
    const WaterReportSource(
      id: 'extension',
      title: 'Aquaculture water quality reference',
      url: 'https://example.org/water-quality-reference',
    ),
  ],
);

Future<void> _open(
  WidgetTester tester, {
  bool canSave = true,
  double width = 390,
  double textScale = 1,
  double? ammonia,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: SmartWaterReportScreen(
        report: _report(ammonia: ammonia),
        canSave: canSave,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  final scroll = find.descendant(
    of: find.byKey(const ValueKey('smart-report-scroll')),
    matching: find.byType(Scrollable),
  );
  for (var attempt = 0; target.evaluate().isEmpty && attempt < 100; attempt++) {
    await tester.drag(scroll, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
  expect(target, findsWidgets);
  await tester.ensureVisible(target.first);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'report remains readable at width $width and text scale $scale',
        (tester) async {
          await _open(tester, width: width, textScale: scale);
          expect(find.text('Smart pond report'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await _reveal(tester, find.text('Avoid for this pond'));
          expect(
            find.text(
              'Do not add hydrated lime to this pond without field assessment.',
            ),
            findsOneWidget,
          );
          final parameters = find.byKey(
            const ValueKey('smart-report-parameters'),
          );
          await _reveal(tester, parameters);
          await tester.tap(find.text('All parameter checks'));
          await tester.pumpAndSettle();
          await _reveal(tester, find.text('Not supplied'));
          expect(tester.takeException(), isNull);
          final sources = find.byKey(const ValueKey('smart-report-sources'));
          await _reveal(tester, sources);
          await tester.tap(find.text('Sources and report details'));
          await tester.pumpAndSettle();
          await _reveal(tester, find.textContaining('Report version test-1'));
          expect(find.textContaining('example.org'), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('smart-report-save')).hitTestable(),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('smart-report-back')).hitTestable(),
            findsOneWidget,
          );
        },
      );
    }
  }

  testWidgets('preview clearly describes saving and exposes evidence sources', (
    tester,
  ) async {
    await _open(tester);
    expect(
      find.textContaining('saved only when you tap Save water record'),
      findsOneWidget,
    );
    await _reveal(tester, find.text('2 readings supplied · 2 assessed'));
    await _reveal(tester, find.text('Evidence sources (1)'));
    await tester.tap(find.text('Evidence sources (1)'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Aquaculture water quality reference'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
  });

  for (final ammonia in [0.0001, 0.00000001, 0.04999]) {
    testWidgets('ammonia $ammonia retains its supplied precision', (
      tester,
    ) async {
      await _open(tester, ammonia: ammonia);
      await _reveal(
        tester,
        find.byKey(const ValueKey('smart-report-parameters')),
      );
      await tester.tap(find.text('All parameter checks'));
      await tester.pumpAndSettle();
      await _reveal(tester, find.text('Un-ionised ammonia'));
      expect(find.text('$ammonia mg/L as N'), findsOneWidget);
      expect(find.text('0 mg/L as N'), findsNothing);
    });
  }

  for (final opens in [true, false]) {
    testWidgets(
      'source link ${opens ? 'opens externally' : 'handles unavailable browser'}',
      (tester) async {
        Map<Object?, Object?>? launched;
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'launch') {
              launched = call.arguments as Map<Object?, Object?>;
              return opens;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );
        await _open(tester);
        await _reveal(tester, find.text('Evidence sources (1)'));
        await tester.tap(find.text('Evidence sources (1)'));
        await tester.pumpAndSettle();
        final link = find.textContaining('Aquaculture water quality reference');
        await _reveal(tester, link);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(launched?['url'], 'https://example.org/water-quality-reference');
        expect(launched?['useWebView'], false);
        expect(launched?['useSafariVC'], false);
        expect(find.byType(SmartWaterReportScreen), findsOneWidget);
        if (!opens) {
          expect(
            find.text(
              'Could not open this source. Copy the report for its link.',
            ),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets('copy includes the complete report and its sources', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('smart-report-copy')));
    await tester.pumpAndSettle();
    expect(copied, _report().toPlainText());
    expect(copied, contains('https://example.org/water-quality-reference'));
    expect(find.text('Report copied, including sources.'), findsOneWidget);
  });

  for (final save in [false, true]) {
    testWidgets('return ${save ? 'save' : 'back'} result to the water form', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Generate report'),
                onPressed: () async {
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => SmartWaterReportScreen(
                        report: _report(),
                        canSave: true,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('smart-report-${save ? 'save' : 'back'}')),
      );
      await tester.pumpAndSettle();
      expect(result, save);
      expect(find.text('Generate report'), findsOneWidget);
    });
  }

  testWidgets(
    'incomplete previews explain saving and offer back without a save action',
    (tester) async {
      await _open(tester, canSave: false);
      expect(find.byKey(const ValueKey('smart-report-save')), findsNothing);
      expect(find.byKey(const ValueKey('smart-report-back')), findsOneWidget);
      expect(
        find.textContaining('not saved. Complete the required lab readings'),
        findsOneWidget,
      );
    },
  );
}
