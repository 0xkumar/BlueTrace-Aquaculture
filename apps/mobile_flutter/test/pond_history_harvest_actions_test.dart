import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_harvest.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harvest_observation_controls_test.dart' show addHarvest, savedHarvests;
import 'sampling_observation_controls_test.dart'
    show seedProtocol, protocolPond, today;

class CheckedHarvestRepository extends QuickInputRepository {
  CheckedHarvestRepository() : super(demo: true);
  int deleteCalls = 0;
  String? deleteFailure;
  Completer<void>? deleteGate;
  @override
  Future<void> deleteHarvest(
    QuickPond pond,
    Map<String, dynamic> original,
  ) async {
    ++deleteCalls;
    await deleteGate?.future;
    if (deleteFailure != null) throw FormatException(deleteFailure!);
    await super.deleteHarvest(pond, original);
  }
}

void main() {
  late QuickInputRepository repo;
  late Map<String, dynamic> older;
  final day = today.subtract(const Duration(days: 2));
  var closed = false;
  Future<PondCycleArchive> archive() async {
    final data = await PondCycleHistoryRepository(
      demo: true,
    ).load('pond', 'legacy-pond');
    if (!closed) return data;
    return PondCycleArchive(
      cycle: PondCycle.fromRow({
        'id': data.cycle.id,
        'stocking_date': seedDate(data.cycle.stockingDate),
        'closed_at': today.toIso8601String(),
      }),
      history: data.history,
    );
  }

  Future<void> pumpHistory(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    bool dailyInputs = false,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          quickInputRepositoryProvider.overrideWithValue(repo),
          quickPondsProvider.overrideWith((ref) async => [protocolPond()]),
          pondCyclesProvider(
            'pond',
          ).overrideWith((ref) async => [(await archive()).cycle]),
          runningPondCycleProvider('pond').overrideWith((ref) => archive()),
          pondsProvider.overrideWith(
            (ref) async => const [
              PondSummary(
                id: 'pond',
                name: 'Protocol pond',
                species: Species.vannamei,
                doc: 87,
                todayFeedKg: 0,
                latestCount: null,
                countAgeDays: null,
                estimatedBiomassKg: null,
                status: DataStatus.good,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('harvest-actions-capture'),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
          home: dailyInputs
              ? QuickInputScreen(
                  kind: QuickInputKind.harvest,
                  initialPondId: 'pond',
                  initialDate: day,
                )
              : const PondHistoryDetailScreen(pondId: 'pond', initialIndex: 6),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String id, String action) async {
    final options = find.byKey(ValueKey('harvest-options-$id'));
    await tester.ensureVisible(options);
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text(action).last);
    await tester.pumpAndSettle();
  }

  setUp(() async {
    closed = false;
    await seedProtocol();
    repo = QuickInputRepository(demo: true);
    older = await addHarvest(repo, 'older', date: day);
    await addHarvest(repo, 'newer', weight: 50, partial: false);
  });
  testWidgets(
    'Edit opens the exact backdated harvest unlocked and returns after saving',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Edit');
      final route = tester.widget<QuickInputScreen>(
        find.byType(QuickInputScreen),
      );
      expect(route.initialRecordId, 'older');
      expect(DateUtils.isSameDay(route.initialDate, day), isTrue);
      expect(find.text(DateFormat('dd MMMM yyyy').format(day)), findsOneWidget);
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      expect(tester.widget<TextField>(weight).enabled, isTrue);
      expect(tester.widget<TextField>(weight).controller!.text, '100');
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '125');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final values = await savedHarvests();
      expect(values, hasLength(2));
      expect(values.singleWhere((r) => r['id'] == 'older')['weight_kg'], 125);
      expect(values.singleWhere((r) => r['id'] == 'newer')['weight_kg'], 50);
      expect(
        (await archive()).history.financials!.realizedHarvestRevenueRupees,
        35000,
      );
      expect(
        find.byKey(const ValueKey('harvest-options-older')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Delete Cancel preserves data and Okay removes only the selected harvest',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Delete');
      expect(find.text('Delete Harvest Record?'), findsOneWidget);
      expect(find.text('Okay'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await savedHarvests(), hasLength(2));
      await menu(tester, 'older', 'Delete');
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-history-harvest')),
      );
      await tester.pumpAndSettle();
      expect((await savedHarvests()).single['id'], 'newer');
      expect(find.byKey(const ValueKey('harvest-options-older')), findsNothing);
      final updated = await archive();
      expect(updated.totalHarvestKg, 50);
      expect(updated.history.financials!.realizedHarvestRevenueRupees, 10000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'stale deletion reports a conflict and preserves the newer values',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Delete');
      await addHarvest(repo, 'older', date: day, weight: 120, original: older);
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-history-harvest')),
      );
      await tester.pumpAndSettle();
      expect(await savedHarvests(), hasLength(2));
      expect(
        (await savedHarvests()).singleWhere(
          (r) => r['id'] == 'older',
        )['weight_kg'],
        120,
      );
      expect(find.textContaining('changed elsewhere'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'legacy same-date harvests edit by ID instead of selecting the newest',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final rows = prefs.getStringList(QuickInputRepository.harvestKey)!;
      await prefs.setStringList(QuickInputRepository.harvestKey, [
        ...rows,
        jsonEncode({
          ...older,
          'id': 'legacy-duplicate',
          'weight_kg': 75,
          'total_price': 15000,
          'created_at': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 1))
              .toIso8601String(),
        }),
      ]);
      await pumpHistory(tester);
      await menu(tester, 'older', 'Edit');
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      expect(tester.widget<TextField>(weight).controller!.text, '100');
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '110');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      final saved = await savedHarvests();
      expect(saved, hasLength(3));
      expect(
        saved.singleWhere((r) => r['id'] == 'legacy-duplicate')['weight_kg'],
        75,
      );
      expect(saved.singleWhere((r) => r['id'] == 'older')['weight_kg'], 110);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('a harvest removed before Edit cannot turn into a new record', (
    tester,
  ) async {
    await pumpHistory(tester);
    await repo.deleteHarvest(protocolPond(), older);
    await menu(tester, 'older', 'Edit');
    expect(find.textContaining('removed or moved'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('save-daily-harvest')),
          )
          .onPressed,
      isNull,
    );
    expect((await savedHarvests()).single['id'], 'newer');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('closed history and read-only harvest cards have no actions', (
    tester,
  ) async {
    closed = true;
    await pumpHistory(tester);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    final data = (await archive()).history;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PondHarvestRecords(history: data)),
      ),
    );
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    final formal = PondHistory(
      feedEntries: const [],
      applications: const [],
      counts: const [],
      harvestRecords: [
        PondHarvestHistoryEntry(
          id: 'formal',
          revision: 'revision',
          source: 'DEAL_FINALIZATION',
          date: today,
          isPartial: false,
          weightKg: 50,
          countPerKg: 40,
          notes: '',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PondHarvestRecords(
            history: formal,
            onEdit: (_) => fail('Formal harvest cannot edit'),
            onDelete: (_) async => fail('Formal harvest cannot delete'),
          ),
        ),
      ),
    );
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('harvest menu fits narrow screens with enlarged text', (
    tester,
  ) async {
    await pumpHistory(tester, width: 320, scale: 2);
    await menu(tester, 'newer', 'Delete');
    expect(find.text('Delete Harvest Record?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'History and Daily Inputs edit and delete the same persisted harvest',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Edit');
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '125');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await pumpHistory(tester, dailyInputs: true);
      expect(tester.widget<TextField>(weight).controller!.text, '125');
      expect(tester.widget<TextField>(weight).enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '140');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      await pumpHistory(tester);
      expect(find.text('140 kg'), findsOneWidget);
      expect(await savedHarvests(), hasLength(2));
      await menu(tester, 'older', 'Delete');
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-history-harvest')),
      );
      await tester.pumpAndSettle();
      await pumpHistory(tester, dailyInputs: true);
      expect(tester.widget<TextField>(weight).controller!.text, isEmpty);
      expect((await savedHarvests()).single['id'], 'newer');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Cancel in the History editor discards draft changes without saving',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Edit');
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '125');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(weight).controller!.text, '100');
      expect(tester.widget<TextField>(weight).enabled, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      expect(
        (await savedHarvests()).singleWhere(
          (r) => r['id'] == 'older',
        )['weight_kg'],
        100,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a conflicting edit keeps the draft and does not overwrite another entry point',
    (tester) async {
      await pumpHistory(tester);
      await menu(tester, 'older', 'Edit');
      await addHarvest(repo, 'older', date: day, weight: 120, original: older);
      final weight = find.byKey(const ValueKey('quick-record-harvest weight'));
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '125');
      await tester.tap(find.byKey(const ValueKey('save-daily-harvest')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsOneWidget);
      expect(tester.widget<TextField>(weight).controller!.text, '125');
      expect(
        (await savedHarvests()).singleWhere(
          (r) => r['id'] == 'older',
        )['weight_kg'],
        120,
      );
      expect(find.textContaining('changed elsewhere'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failed History deletion keeps records and permits a successful retry',
    (tester) async {
      final checked = CheckedHarvestRepository()
        ..deleteFailure = 'Connection failed. Retry deleting.';
      repo = checked;
      await pumpHistory(tester);
      await menu(tester, 'older', 'Delete');
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-history-harvest')),
      );
      await tester.pumpAndSettle();
      expect(await savedHarvests(), hasLength(2));
      expect(find.text('Connection failed. Retry deleting.'), findsOneWidget);
      checked.deleteFailure = null;
      await menu(tester, 'older', 'Delete');
      await tester.tap(
        find.byKey(const ValueKey('confirm-delete-history-harvest')),
      );
      await tester.pumpAndSettle();
      expect(checked.deleteCalls, 2);
      expect((await savedHarvests()).single['id'], 'newer');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'rapid confirmation taps issue one delete and keep History open',
    (tester) async {
      final checked = CheckedHarvestRepository()
        ..deleteGate = Completer<void>();
      repo = checked;
      await pumpHistory(tester);
      await menu(tester, 'older', 'Delete');
      final confirm = find.byKey(
        const ValueKey('confirm-delete-history-harvest'),
      );
      await tester.tap(confirm);
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(checked.deleteCalls, 1);
      checked.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PondHistoryDetailScreen), findsOneWidget);
      expect((await savedHarvests()).single['id'], 'newer');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  if (Platform.environment['BLUETRACE_CAPTURE_HARVEST_ACTIONS'] == '1') {
    testWidgets('capture implemented Harvest history actions', (tester) async {
      await tester.runAsync(() async {
        for (final (family, path) in [
          ('Noto Sans', 'assets/fonts/NotoSans-Regular.ttf'),
          (
            'MaterialIcons',
            '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ),
        ]) {
          await (FontLoader(family)..addFont(
                Future.value(
                  ByteData.sublistView(await File(path).readAsBytes()),
                ),
              ))
              .load();
        }
      });
      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final dir = Directory(
            '../../preview/harvest-history-actions-implemented',
          );
          await dir.create(recursive: true);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('harvest-actions-capture')),
          );
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await pumpHistory(tester);
      await capture('history');
      await tester.tap(find.byKey(const ValueKey('harvest-options-newer')));
      await tester.pumpAndSettle();
      await capture('menu');
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      await capture('delete-confirmation');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await menu(tester, 'older', 'Edit');
      await capture('edit-saved-date');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
