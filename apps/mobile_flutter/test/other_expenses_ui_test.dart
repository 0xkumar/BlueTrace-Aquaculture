import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/other_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider;
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/other_expenses_form.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_other_expenses.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final day = storePlToday();
QuickPond pond() => QuickPond({
  'id': 'expense-pond',
  'name': 'Pond 01',
  'farm_id': 'farm',
  'farms': {'name': 'Bluewater Farm'},
  'species': 'VANNAMEI',
  'stocking_date': seedDate(day.subtract(const Duration(days: 30))),
  'purchased_pl': 100,
  'bonus_pl': 0,
  'status': 'ACTIVE',
});

class TestExpenses extends OtherExpensesRepository {
  TestExpenses() : super(QuickInputRepository(demo: true));
  List<Map<String, dynamic>> values = [];
  bool fail = false;
  int saves = 0;
  Completer<void>? deleteGate;
  Completer<void>? saveGate;
  @override
  Future<OtherExpenseContext> load(QuickPond pond) async => OtherExpenseContext(
    'cycle',
    day.subtract(const Duration(days: 30)),
    values.map((e) => Map<String, dynamic>.from(e)).toList(),
  );
  @override
  Future<List<Map<String, dynamic>>> save({
    required QuickPond pond,
    required String? cycleId,
    required DateTime date,
    required List<Map<String, dynamic>> entries,
  }) async {
    if (fail) throw const FormatException('Connection failed. Retry saving.');
    saves++;
    await saveGate?.future;
    final rows = [
      for (final e in entries)
        <String, dynamic>{
          'id': e['id'],
          'expense_date': seedDate(date),
          'daily_input_type': e['type'],
          'category': 'Other expenses',
          'amount': e['amount'],
          'description': e['note'],
          'updated_at': 'revision-$saves',
        },
    ];
    values.removeWhere((e) => rows.any((r) => r['id'] == e['id']));
    values.addAll(rows);
    return rows;
  }

  @override
  Future<void> delete(
    QuickPond pond,
    String? cycleId,
    Map<String, dynamic> original,
  ) async {
    await deleteGate?.future;
    values.removeWhere((r) => r['id'] == original['id']);
  }
}

Finder field(String prefix) => find.byWidgetPredicate(
  (w) =>
      w is TextFormField &&
      (w.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
);
Future<void> selectType(WidgetTester tester, String value) async {
  final selector = find.byType(AquaDropdownFormField<String>).last;
  await tester.ensureVisible(selector);
  await tester.tap(selector);
  await tester.pumpAndSettle();
  await tester.tap(find.text(value).last);
  await tester.pumpAndSettle();
}

Future<void> pumpForm(
  WidgetTester tester,
  TestExpenses repo, {
  Size size = const Size(390, 844),
  double scale = 1,
  bool fullScreen = false,
  QuickPond? selectedPond,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        otherExpensesRepositoryProvider.overrideWithValue(repo),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickPondsProvider.overrideWith((ref) async => [pond()]),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: fullScreen
            ? QuickInputScreen(
                kind: QuickInputKind.expenses,
                initialPondId: pond().id,
              )
            : Scaffold(
                appBar: AppBar(title: const Text('Other Expenses')),
                body: OtherExpensesForm(
                  pond: selectedPond ?? pond(),
                  now: () => day,
                ),
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

PondHistory history({bool empty = false, bool long = false}) => PondHistory(
  currentCropStartDate: day.subtract(const Duration(days: 30)),
  feedEntries: const [],
  applications: const [],
  counts: const [],
  financials: PondFinancialHistory(
    seedAndTransportRupees: 100,
    otherManualExpensesRupees: 2350,
    totalFeedKg: 0,
    totalFeedCostRupees: 0,
    applicationExpensesRupees: 0,
    realizedHarvestRevenueRupees: 0,
    countPrices: const {},
    expenses: [
      PondExpenseHistoryEntry(
        date: day,
        category: 'PL purchase',
        description: 'Seed bill',
        amountRupees: 100,
      ),
      if (!empty) ...[
        PondExpenseHistoryEntry(
          date: day,
          category: 'Other expenses',
          dailyInputType: long
              ? 'Electrical control panel and aerator motor repairs'
              : 'Labour',
          description: long
              ? 'Replaced the damaged starter, checked the wiring, and repaired the motor near the pond inlet. Labour and transport included.'
              : '3 workers · Pond preparation',
          amountRupees: 1500,
        ),
        PondExpenseHistoryEntry(
          date: day,
          category: 'Other expenses',
          dailyInputType: 'Generator costs',
          description: 'Diesel for 4 hours',
          amountRupees: 850,
        ),
      ],
    ],
  ),
);

Future<void> pumpHistory(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  bool empty = false,
  bool long = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Pond History')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: PondHistoryOtherExpenses(
            history: history(empty: empty, long: long),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> pumpFullHistory(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pondsProvider.overrideWith(
          (ref) async => [
            const PondSummary(
              id: 'expense-pond',
              name: 'Pond 01',
              species: Species.vannamei,
              doc: 30,
              todayFeedKg: 0,
              latestCount: null,
              countAgeDays: null,
              estimatedBiomassKg: null,
              status: DataStatus.good,
            ),
          ],
        ),
        runningPondCycleProvider.overrideWith(
          (ref, id) async => PondCycleArchive(
            cycle: PondCycle.fromRow({
              'id': 'cycle',
              'pond_id': id,
              'stocking_date': seedDate(day.subtract(const Duration(days: 30))),
              'total_seed': 100,
            }),
            history: history(),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        home: const PondHistoryDetailScreen(
          pondId: 'expense-pond',
          initialIndex: 8,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'manual input replaces the selector; optional note, saved edit, add and delete work',
    (tester) async {
      final repo = TestExpenses();
      await pumpForm(tester, repo);
      await selectType(tester, 'Enter Manually');
      expect(find.byType(AquaDropdownFormField<String>), findsNothing);
      await tester.enterText(field('expense-type-'), 'Pond bund repair');
      await tester.enterText(field('expense-amount-'), '2500.50');
      await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
      await tester.pumpAndSettle();
      expect(repo.values.single['daily_input_type'], 'Pond bund repair');
      expect(repo.values.single['amount'], 2500.50);
      expect(find.text('Edit expenses'), findsOneWidget);
      await tester.tap(find.text('Edit expenses'));
      await tester.pumpAndSettle();
      await tester.enterText(field('expense-amount-'), '2800');
      await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
      await tester.pumpAndSettle();
      expect(repo.values, hasLength(1));
      expect(repo.values.single['amount'], 2800);
      await tester.ensureVisible(
        find.byKey(const ValueKey('add-other-expense')),
      );
      await tester.tap(find.byKey(const ValueKey('add-other-expense')));
      await tester.pumpAndSettle();
      await selectType(tester, 'Electricity');
      await tester.enterText(field('expense-amount-').last, '800');
      await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
      await tester.pumpAndSettle();
      expect(repo.values, hasLength(2));
      final menu = find
          .byWidgetPredicate((w) => w is PopupMenuButton<String>)
          .last;
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete expense'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-expense')));
      await tester.pumpAndSettle();
      expect(repo.values, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a save completed after closing its form still refreshes monthly consumption',
    (tester) async {
      final repo = TestExpenses()..saveGate = Completer<void>();
      final container = ProviderContainer(
        overrides: [
          otherExpensesRepositoryProvider.overrideWithValue(repo),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          quickPondsProvider.overrideWith((ref) async => [pond()]),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AquaTheme.light,
            home: Scaffold(body: OtherExpensesForm(pond: pond())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await selectType(tester, 'Labour');
      await tester.enterText(field('expense-amount-'), '1500');
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-other-expenses')),
      );
      await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
      await tester.pump();
      expect(repo.saves, 1);
      final before = container.read(storeConsumptionRevisionProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: Text('Form closed'))),
        ),
      );
      repo.saveGate!.complete();
      await tester.pumpAndSettle();
      expect(repo.values.single['amount'], 1500);
      expect(
        container.read(storeConsumptionRevisionProvider),
        greaterThan(before),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('validation and failed saves retain every draft field', (
    tester,
  ) async {
    final repo = TestExpenses();
    await pumpForm(tester, repo);
    await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
    await tester.pumpAndSettle();
    expect(find.text('Choose an expense type.'), findsOneWidget);
    expect(repo.saves, 0);
    await selectType(tester, 'Labour');
    await tester.enterText(field('expense-amount-'), '1500');
    await tester.ensureVisible(field('expense-note-'));
    await tester.enterText(field('expense-note-'), 'Three workers');
    repo.fail = true;
    await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(field('expense-amount-')).controller!.text,
      '1500',
    );
    expect(
      tester.widget<TextFormField>(field('expense-note-')).controller!.text,
      'Three workers',
    );
    repo.fail = false;
    await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
    await tester.pumpAndSettle();
    expect(repo.saves, 1);
  });
  testWidgets(
    'finishing a delete after switching ponds leaves the new form intact',
    (tester) async {
      final repo = TestExpenses();
      await pumpForm(tester, repo);
      await selectType(tester, 'Labour');
      await tester.enterText(field('expense-amount-'), '1500');
      await tester.tap(find.byKey(const ValueKey('save-other-expenses')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate((w) => w is PopupMenuButton<String>),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete expense'));
      await tester.pumpAndSettle();
      repo.deleteGate = Completer<void>();
      await tester.tap(find.byKey(const ValueKey('confirm-delete-expense')));
      await tester.pumpAndSettle();
      await pumpForm(
        tester,
        repo,
        selectedPond: QuickPond({...pond().data, 'id': 'another-pond'}),
      );
      repo.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Expense 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 640), 1.0),
    (const Size(320, 640), 2.0),
    (const Size(768, 1024), 1.0),
    (const Size(844, 390), 1.0),
  ]) {
    testWidgets(
      'static history total and inline notes fit ${config.$1} scale ${config.$2}',
      (tester) async {
        await pumpHistory(
          tester,
          size: config.$1,
          scale: config.$2,
          long: true,
        );
        expect(find.text('Total Other Expenses'), findsOneWidget);
        expect(find.text('₹2,350'), findsOneWidget);
        expect(find.text('Seed bill'), findsNothing);
        expect(find.text('Full cycle'), findsNothing);
        expect(find.text('All types'), findsNothing);
        expect(find.byType(PopupMenuButton<String>), findsNothing);
        await tester.tap(find.byKey(const ValueKey('total-other-expenses')));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('entry fields fit ${config.$1} scale ${config.$2}', (
      tester,
    ) async {
      await pumpForm(tester, TestExpenses(), size: config.$1, scale: config.$2);
      expect(find.text('Expense 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Expenses opens inside Daily Inputs and history without record actions',
    (tester) async {
      await pumpForm(tester, TestExpenses(), fullScreen: true);
      expect(find.text('Other Expenses'), findsOneWidget);
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Bluewater Farm'), findsOneWidget);
      await pumpFullHistory(tester);
      expect(find.text('Total Other Expenses'), findsOneWidget);
      expect(find.text('₹2,350'), findsOneWidget);
      await tester.tap(find.text('Labour'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Full cycle'), findsNothing);
      expect(find.text('All types'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('empty history has a genuine zero and no actions', (
    tester,
  ) async {
    await pumpHistory(tester, empty: true);
    expect(find.text('₹0'), findsOneWidget);
    expect(
      find.text('No other expenses recorded for this cycle.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  if (Platform.environment['BLUETRACE_CAPTURE_OTHER_EXPENSES'] == '1') {
    testWidgets('capture actual Flutter expense form and history', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          font.addFont(
            Future.value(
              ByteData.sublistView(
                await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
              ),
            ),
          );
        }
        await font.load();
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
      final dir = Directory(
        Platform.environment['BLUETRACE_OTHER_EXPENSES_CAPTURE_DIR'] ??
            '../../preview/other-expenses-implemented',
      );
      await tester.runAsync(() => dir.create(recursive: true));
      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byType(RepaintBoundary).first,
          );
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await pumpForm(tester, TestExpenses(), fullScreen: true);
      await capture('entry');
      await selectType(tester, 'Labour');
      await tester.enterText(field('expense-amount-'), '1500');
      await tester.enterText(field('expense-note-'), '3 workers');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await capture('labour-entry');
      await selectType(tester, 'Enter Manually');
      await tester.enterText(field('expense-type-'), 'Pond bund repair');
      await tester.enterText(field('expense-amount-'), '2500');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await capture('manual-entry');
      await pumpForm(tester, TestExpenses(), size: const Size(320, 640));
      await capture('entry-narrow');
      await pumpForm(
        tester,
        TestExpenses(),
        size: const Size(320, 640),
        scale: 2,
      );
      await capture('entry-large-text');
      await pumpFullHistory(tester);
      await capture('history');
      await pumpHistory(
        tester,
        size: const Size(320, 640),
        scale: 2,
        long: true,
      );
      await capture('history-large-text');
    });
  }
}
