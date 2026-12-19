import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/widgets/inline_manual_input.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/quick_cycle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime.utc(2026, 10, 22, 6);
const _hatchery = HatcherySummary(
  id: 'admin-hatchery',
  companyName: 'Coastal Hatchery',
  location: '',
  mobile: '',
  rating: 0,
  availability: {Species.vannamei: true},
  updatedLabel: '',
);

Map<String, dynamic> _pond({int delay = 0, String? hatchery}) => {
  'id': 'pond',
  'farm_id': 'farm',
  'name': 'Pond One',
  'farm_name': 'Blue Farm',
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'purchased_pl': 0,
  'bonus_pl': 0,
  'stocking_date': null,
  'check_tray_count': 0,
  'planned_stocking_date': DateTime(
    2026,
    10,
    22,
  ).subtract(Duration(days: delay)).toIso8601String(),
  'hatchery_name': ?hatchery,
};

class _CycleRepo extends QuickInputRepository {
  _CycleRepo() : super(demo: true);
  Completer<void>? pending;
  int calls = 0;
  bool? source;
  String? savedCrop, savedHatchery;
  int? savedTrays;
  final requests = <String>[];
  bool loseFirstResponse = false;
  @override
  Future<void> createCycle(
    QuickPond pond, {
    required String requestId,
    required int totalSeed,
    required DateTime stockingDate,
    required DateTime batchMonth,
    String? cropName,
    required int trays,
    required String hatchery,
    required Species species,
    double? previousFeedKg,
    bool? fromStore,
  }) async {
    calls++;
    savedCrop = cropName;
    savedTrays = trays;
    savedHatchery = hatchery;
    source = fromStore;
    requests.add(requestId);
    if (pending != null) return pending!.future;
    if (loseFirstResponse && calls == 1) throw StateError('Response lost');
    // Keep this fixture editable after failure; server behavior is tested at repository/SQL level.
    throw const FormatException('Saved request reached server.');
  }
}

Future<void> _pump(
  WidgetTester t, {
  int delay = 0,
  double width = 390,
  double height = 844,
  double scale = 1,
  _CycleRepo? repo,
  Future<StorePlBalance> Function()? balance,
  String? hatchery,
  GlobalKey? capture,
  Map<String, dynamic> details = const {},
  DateTime Function()? clock,
}) async {
  t.view.physicalSize = Size(width, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(QuickInputRepository.pondsKey, [
    jsonEncode({..._pond(delay: delay, hatchery: hatchery), ...details}),
  ]);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        quickInputRepositoryProvider.overrideWithValue(repo ?? _CycleRepo()),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        hatcheriesProvider.overrideWith((ref) async => const [_hatchery]),
        storePlBalanceProvider('farm').overrideWith(
          (ref) async =>
              balance == null ? const StorePlBalance.empty() : await balance(),
        ),
      ],
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: QuickCycleScreen(pondId: 'pond', now: clock ?? () => _now),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Finder _dropdown(String prefix) => find.byWidgetPredicate(
  (w) =>
      w is AquaDropdownFormField &&
      (w.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
);
Future<void> _reveal(WidgetTester t, Finder f, {double delta = 180}) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await t.ensureVisible(f);
  }
  await t.pumpAndSettle();
}

Future<void> _choose(WidgetTester t, String prefix, String label) async {
  final f = _dropdown(prefix);
  await _reveal(t, f);
  await t.tap(f);
  await t.pumpAndSettle();
  final choice = find.text(label);
  if (choice.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      choice,
      120,
      scrollable: find.byType(Scrollable).last,
    );
  } else {
    await t.ensureVisible(choice.last);
  }
  await t.pumpAndSettle();
  await t.tap(choice.last);
  await t.pumpAndSettle();
}

Future<void> _showSaved(WidgetTester t, Finder input) async {
  final field = find.ancestor(
    of: input,
    matching: find.byType(InlineManualInput),
  );
  final arrow = find.descendant(of: field, matching: find.byType(IconButton));
  t.testTextInput.hide();
  await _reveal(t, arrow);
  await t.tap(arrow);
  await t.pumpAndSettle();
}

Future<void> _fill(WidgetTester t) async {
  final quantity = find.byKey(const ValueKey('cycle-total-seed'));
  await _reveal(t, quantity, delta: -180);
  await t.enterText(quantity, '24000');
  t.testTextInput.hide();
  await _choose(t, 'cycle-trays-', '3');
  await _choose(t, 'hatchery-', 'Coastal Hatchery');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Start Cycle uses Store PL without crop grouping or source choices',
    (t) async {
      final repo = _CycleRepo();
      var reads = 0;
      await _pump(
        t,
        repo: repo,
        height: 1400,
        balance: () async {
          reads++;
          return const StorePlBalance.empty();
        },
      );
      expect(find.text('From Store'), findsNothing);
      expect(find.byType(RadioGroup<bool>), findsNothing);
      expect(find.text('Select Crop'), findsNothing);
      expect(find.textContaining('Pond Cycles will be Grouped'), findsNothing);
      expect(reads, 1);
      await _fill(t);
      await t.tap(find.byKey(const ValueKey('start-cycle')));
      await t.pumpAndSettle();
      expect(repo.calls, 1);
      expect(repo.source, isTrue);
      expect(repo.savedCrop, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('field order and exact compact Feed/Store typography', (t) async {
    await _pump(t, delay: 2, height: 1800);
    final labels = [
      'Stocking Date',
      'Total Stocking PL (Include Bonus)',
      'Total Feed Used',
      'Total Check Trays',
      'Hatchery',
      'Species',
    ];
    var last = 0.0;
    for (final label in labels) {
      final f = find.text(label);
      expect(f, findsOneWidget);
      expect(t.getTopLeft(f).dy, greaterThan(last));
      last = t.getTopLeft(f).dy;
      final text = t.widget<Text>(f);
      expect(text.textSpan?.style ?? text.style, CompactRecordControls.label);
    }
    final input = t.widget<TextField>(
      find.byKey(const ValueKey('cycle-total-seed')),
    );
    expect(input.style, CompactRecordControls.value);
    expect(input.style?.fontSize, 13);
    expect(input.style?.fontFamily, 'Noto Sans');
    expect(
      t.getSize(find.byKey(const ValueKey('cycle-total-seed'))).height,
      40,
    );
    expect(
      input.decoration?.contentPadding,
      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
    final species = t.widget<AquaDropdownFormField<Species>>(
      find.byType(AquaDropdownFormField<Species>),
    );
    final speciesControl = t.widget<AquaDropdownButton<Species>>(
      find.descendant(
        of: find.byWidget(species),
        matching: find.byType(AquaDropdownButton<Species>),
      ),
    );
    expect(speciesControl.items.map((e) => e.value), [Species.vannamei]);
    expect(speciesControl.style, CompactRecordControls.value);
    expect(find.text('Total seed'), findsNothing);
    expect(find.text('Other hatchery…'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('date selection keeps the completed stocking field unfocused', (
    t,
  ) async {
    await _pump(t, height: 700);
    final seedField = find.byKey(const ValueKey('cycle-total-seed'));
    await t.enterText(seedField, '250000');
    final seedInput = t.widget<EditableText>(
      find.descendant(of: seedField, matching: find.byType(EditableText)),
    );
    expect(seedInput.focusNode.hasFocus, isTrue);
    expect(t.testTextInput.isVisible, isTrue);

    await _reveal(t, seedField, delta: -180);
    await t.enterText(seedField, '250000');
    final date = find.byKey(const ValueKey('cycle-stocking-date'));
    await _reveal(t, date, delta: -180);
    await t.tap(date);
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(seedInput.focusNode.hasFocus, isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(t.widget<TextField>(seedField).controller!.text, '250000');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'tray and hatchery selections do not restore completed numeric inputs',
    (t) async {
      await _pump(t, delay: 2, height: 700);
      final seedField = find.byKey(const ValueKey('cycle-total-seed'));
      await t.enterText(seedField, '250000');
      final seedInput = t.widget<EditableText>(
        find.descendant(of: seedField, matching: find.byType(EditableText)),
      );
      await _choose(t, 'cycle-trays-', '3');
      expect(seedInput.focusNode.hasFocus, isFalse);
      expect(t.testTextInput.isVisible, isFalse);
      expect(
        t
            .widget<AquaDropdownFormField<int>>(_dropdown('cycle-trays-'))
            .initialValue,
        3,
      );
      expect(
        t.getTopLeft(_dropdown('cycle-trays-')).dy,
        inInclusiveRange(56, 600),
      );

      final previous = find.byKey(const ValueKey('cycle-previous-feed'));
      await _reveal(t, previous);
      await t.enterText(previous, '12.5');
      final previousInput = t.widget<EditableText>(
        find.descendant(of: previous, matching: find.byType(EditableText)),
      );
      await _choose(t, 'hatchery-', 'Coastal Hatchery');
      expect(previousInput.focusNode.hasFocus, isFalse);
      expect(seedInput.focusNode.hasFocus, isFalse);
      expect(t.testTextInput.isVisible, isFalse);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(_dropdown('hatchery-'))
            .initialValue,
        'coastal hatchery',
      );
      expect(
        t.getTopLeft(_dropdown('hatchery-')).dy,
        inInclusiveRange(56, 600),
      );
      expect(t.widget<TextField>(previous).controller!.text, '12.5');
      expect(t.widget<TextField>(seedField).controller!.text, '250000');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'hatchery replaces its selector and keeps other fields unfocused',
    (t) async {
      await _pump(t, delay: 2, height: 700);
      final seedField = find.byKey(const ValueKey('cycle-total-seed'));
      await t.enterText(seedField, '250000');
      await _choose(t, 'cycle-trays-', '4');
      await _choose(t, 'hatchery-', 'Enter Manually');
      final hatchery = find.byKey(const ValueKey('cycle-hatchery-manual'));
      expect(_dropdown('hatchery-'), findsNothing);
      expect(t.widget<TextField>(hatchery).controller!.text, isEmpty);
      expect(t.widget<TextField>(hatchery).focusNode!.hasFocus, isTrue);
      await t.enterText(hatchery, 'Delta Hatchery');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(hatchery).controller!.text, 'Delta Hatchery');
      expect(t.testTextInput.isVisible, isFalse);
      await _showSaved(t, hatchery);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(_dropdown('hatchery-'))
            .initialValue,
        'delta hatchery',
      );
      expect(t.widget<TextField>(seedField).controller!.text, '250000');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'manual hatchery saves directly and disables while starting a cycle',
    (t) async {
      final repo = _CycleRepo()..pending = Completer<void>();
      await _pump(t, repo: repo, height: 1400);
      await _fill(t);
      await _choose(t, 'hatchery-', 'Enter Manually');
      final hatchery = find.byKey(const ValueKey('cycle-hatchery-manual'));
      await t.enterText(hatchery, '  My   Hatchery ');
      t.testTextInput.hide();
      await t.tap(find.byKey(const ValueKey('start-cycle')));
      await t.pump();
      await t.pump();
      expect(repo.savedTrays, 3);
      expect(repo.savedHatchery, 'My Hatchery');
      expect(t.widget<TextField>(hatchery).enabled, isFalse);
      repo.pending!.completeError(const FormatException('Retry this save.'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(hatchery).controller!.text, 'My Hatchery');
      expect(t.widget<TextField>(hatchery).enabled, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'stocking keyboard Next and previous feed Done dismiss the keyboard',
    (t) async {
      await _pump(t, delay: 2, height: 700);
      final seedField = find.byKey(const ValueKey('cycle-total-seed'));
      await t.enterText(seedField, '250000');
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      final previous = find.byKey(const ValueKey('cycle-previous-feed'));
      await _reveal(t, previous);
      await t.enterText(previous, '12.5');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      final input = t.widget<EditableText>(
        find.descendant(of: previous, matching: find.byType(EditableText)),
      );
      expect(input.focusNode.hasFocus, isFalse);
      expect(t.testTextInput.isVisible, isFalse);
      expect(t.widget<TextField>(previous).controller!.text, '12.5');
      expect(t.widget<TextField>(seedField).controller!.text, '250000');
      expect(t.takeException(), isNull);
    },
  );

  for (final delay in [0, 1, 2]) {
    testWidgets('Total Feed Used appears at DOC $delay only from DOC 2', (
      t,
    ) async {
      await _pump(t, delay: delay, height: 1400);
      expect(
        find.byKey(const ValueKey('cycle-previous-feed')),
        delay >= 2 ? findsOneWidget : findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('cycle-stocking-date')));
      await t.pumpAndSettle();
      // The initial planned date changes to today, immediately hiding previous feed.
      await t.tap(find.text('22').last);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('cycle-previous-feed')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'closed crop date picker uses the India calendar across UTC midnight',
    (t) async {
      await _pump(
        t,
        height: 1400,
        details: {
          'status': 'CLOSED',
          'purchased_pl': 20000,
          'stocking_date': '2026-09-01',
          'closed_at': '2026-10-21T21:00:00Z',
        },
      );
      await t.tap(find.byKey(const ValueKey('cycle-stocking-date')));
      await t.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(
        find.text('The next cycle can start from 23 Oct 2026.'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Store retry reaches server even when displayed balance is zero',
    (t) async {
      final repo = _CycleRepo()..loseFirstResponse = true;
      await _pump(t, repo: repo, height: 1400);
      await _fill(t);
      expect(
        find.textContaining('No Product is Available in Store.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('start-cycle')));
      await t.pumpAndSettle();
      expect(repo.calls, 1);
      await t.tap(find.byKey(const ValueKey('start-cycle')));
      await t.pumpAndSettle();
      expect(repo.calls, 2);
      expect(repo.requests[0], repo.requests[1]);
      expect(repo.source, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('check tray dropdown contains only 1, 2, 3, 4', (t) async {
    await _pump(t, height: 1400);
    expect(
      t
          .widget<AquaDropdownFormField<int>>(_dropdown('cycle-trays-'))
          .items
          .map((item) => item.value),
      [1, 2, 3, 4],
    );
    await _choose(t, 'cycle-trays-', '4');
    expect(
      t
          .widget<AquaDropdownFormField<int>>(_dropdown('cycle-trays-'))
          .initialValue,
      4,
    );
    expect(find.byKey(const ValueKey('cycle-trays-manual')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'inline hatchery validates, remembers names and reuses admin duplicates',
    (t) async {
      await _pump(t, height: 1400);
      await _choose(t, 'hatchery-', 'Enter Manually');
      final input = find.byKey(const ValueKey('cycle-hatchery-manual'));
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        find.text('Enter a hatchery name, up to 120 characters.'),
        findsOneWidget,
      );
      await t.enterText(input, '  My   Hatchery  ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, 'My Hatchery');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('aqualedger.hatcheries.local.v1:demo:farm:farm'),
        ['My Hatchery'],
      );
      await t.pumpWidget(const SizedBox());
      await _pump(t, height: 1400);
      await _choose(t, 'hatchery-', 'My Hatchery');
      await _choose(t, 'hatchery-', 'Enter Manually');
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await t.enterText(input, ' coastal   HATCHERY ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, 'Coastal Hatchery');
      await _showSaved(t, input);
      expect(
        t
            .widget<AquaDropdownFormField<String>>(_dropdown('hatchery-'))
            .initialValue,
        'coastal hatchery',
      );
      expect(
        prefs.getStringList('aqualedger.hatcheries.local.v1:demo:farm:farm'),
        ['My Hatchery'],
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'historical hatchery remains visible after catalog deactivation',
    (t) async {
      await _pump(t, height: 1400, hatchery: 'Old Hatchery');
      final f = _dropdown('hatchery-');
      expect(
        t.widget<AquaDropdownFormField<String>>(f).initialValue,
        'old hatchery',
      );
      await t.tap(f);
      await t.pumpAndSettle();
      expect(find.text('Old Hatchery'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('save disables all fields and failed save keeps draft', (
    t,
  ) async {
    final repo = _CycleRepo()..pending = Completer<void>();
    await _pump(t, repo: repo, height: 1400);
    await _fill(t);
    await t.tap(find.byKey(const ValueKey('start-cycle')));
    await t.pump();
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
          .enabled,
      isFalse,
    );
    expect(
      t
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('cycle-stocking-date')),
          )
          .onPressed,
      isNull,
    );
    for (final field in t.widgetList<AquaDropdownFormField>(
      find.byWidgetPredicate((w) => w is AquaDropdownFormField),
    )) {
      expect(field.onChanged, isNull);
    }
    expect(
      t
          .widget<FilledButton>(find.byKey(const ValueKey('start-cycle')))
          .onPressed,
      isNull,
    );
    repo.pending!.completeError(const FormatException('Retry this save.'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('cycle-total-seed')))
          .controller!
          .text,
      '24000',
    );
    expect(find.text('Retry this save.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('compact form works at narrow width and enlarged text', (
    t,
  ) async {
    await _pump(t, width: 320, scale: 1.5);
    await _fill(t);
    for (final (prefix, key, value) in [
      ('hatchery-', 'cycle-hatchery-manual', 'My Coastal Hatchery'),
    ]) {
      await _choose(t, prefix, 'Enter Manually');
      final input = find.byKey(ValueKey(key));
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await t.enterText(input, value);
      t.testTextInput.hide();
      await t.pumpAndSettle();
      expect(t.getSize(input).width, lessThan(320));
    }
    await _reveal(t, find.byType(AquaDropdownFormField<Species>));
    expect(t.takeException(), isNull);
  });

  if (Platform.environment['BLUETRACE_CAPTURE_START_CYCLE'] == '1') {
    testWidgets('capture actual compact Start Cycle form', (t) async {
      await t.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
                ).readAsBytes(),
              ),
            ),
          );
        }
        await fonts.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytes(),
              ),
            ),
          );
        await icons.load();
      });
      final capture = GlobalKey();
      await _pump(
        t,
        delay: 2,
        height: 1100,
        capture: capture,
        width:
            double.tryParse(
              Platform.environment['BLUETRACE_FORM_CAPTURE_WIDTH'] ?? '',
            ) ??
            390,
        scale:
            double.tryParse(
              Platform.environment['BLUETRACE_FORM_CAPTURE_SCALE'] ?? '',
            ) ??
            1,
      );
      await _fill(t);
      await _reveal(
        t,
        find.byKey(const ValueKey('cycle-stocking-date')),
        delta: -180,
      );
      await t.runAsync(() async {
        final image =
            await (capture.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(
          Platform.environment['BLUETRACE_FORM_CAPTURE_DIRECTORY'] ??
              '../../preview/pond-insights-start-cycle-implemented',
        )..createSync(recursive: true);
        await File(
          '${dir.path}/start-cycle.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    });
  }
}
