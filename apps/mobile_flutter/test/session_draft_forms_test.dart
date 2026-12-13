import 'dart:async';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/community_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/other_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/session_drafts.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/features/farmer/other_expenses_form.dart';
import 'package:aqualedger_mobile/features/farmer/quick_feed_form.dart';
import 'package:aqualedger_mobile/features/farmer/store_pl_purchase_form.dart';
import 'package:aqualedger_mobile/features/farmer/water_report_form.dart';
import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'add_water_report_test.dart' as water;
import 'other_expenses_ui_test.dart' as expenses;
import 'store_pl_purchase_form_test.dart' as pl;
import 'community_test.dart' show account;
import 'record_form_test_support.dart';

class _Host {
  _Host(this.tester, this.container)
    : drafts = container.read(sessionDraftStoreProvider);
  final WidgetTester tester;
  final ProviderContainer container;
  final SessionDraftStore drafts;
  Future<void> show(Widget child) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AquaTheme.light,
          builder: (_, child) =>
              SessionDraftScope(store: drafts, child: child!),
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> leave() => show(const Scaffold(body: Text('Another page')));
}

void main() {
  setUp(seedRecordPond);
  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Store purchase retains units, arithmetic and unfinished text', (
    tester,
  ) async {
    viewport(tester);
    final repo = pl.FormPlRepository();
    final container = ProviderContainer(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        storePlRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final host = _Host(tester, container);
    Widget form() => Scaffold(
      body: StorePlPurchaseForm(
        farm: const FarmChoice('farm', 'Farm'),
        onSaving: (_) {},
      ),
    );
    await host.show(form());
    await pl.enterPl(tester, 'purchased', '100000');
    await pl.enterPl(tester, 'bonus', '10000');
    await pl.choosePlUnit(tester, 'Paise');
    await pl.enterPl(tester, 'each-price', '35');
    await pl.enterPl(tester, 'transport', '500');
    final before = {
      for (final w in tester.widgetList<TextFormField>(
        find.byType(TextFormField),
      ))
        w.key: w.controller!.text,
    };
    await host.leave();
    await host.show(form());
    await pl.revealPl(tester, pl.plUnit);
    expect(
      tester.widget(pl.plUnit).toString(),
      contains('AquaDropdownFormField'),
    );
    expect(find.text('Paise'), findsWidgets);
    for (final w in tester.widgetList<TextFormField>(
      find.byType(TextFormField),
    )) {
      if (before.containsKey(w.key)) {
        expect(w.controller!.text, before[w.key], reason: '${w.key}');
      }
    }
    await pl.revealPl(tester, pl.plField('purchased'), delta: -250);
    expect(pl.plText(tester, 'purchased'), '100000');
    expect(tester.takeException(), isNull);
    await host.leave();
  });

  for (final succeeds in [true, false]) {
    testWidgets(
      'a Store save finishing after navigation ${succeeds ? 'clears submitted' : 'retains failed'} values',
      (tester) async {
        viewport(tester);
        final repo = pl.FormPlRepository()
          ..pendingSave = Completer<void>()
          ..failures = succeeds ? 0 : 1;
        final container = ProviderContainer(
          overrides: [
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            storePlRepositoryProvider.overrideWithValue(repo),
            storeAccessProvider('farm').overrideWith(
              (ref) async => const StoreAccess(canAdd: true, canRemove: true),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(storeAccessProvider('farm').future);
        final host = _Host(tester, container);
        Widget form() => Scaffold(
          body: StorePlPurchaseForm(
            farm: const FarmChoice('farm', 'Farm'),
            onSaving: (_) {},
          ),
        );
        await host.show(form());
        await pl.enterPl(tester, 'purchased', '100000');
        await pl.enterPl(tester, 'each-price', '0.35');
        final save = find.byKey(const ValueKey('store-pl-save'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pump();
        expect(repo.records, hasLength(1));
        await host.leave();
        repo.pendingSave!.complete();
        await tester.pumpAndSettle();
        await host.show(form());
        expect(pl.plText(tester, 'purchased'), succeeds ? '' : '100000');
        expect(tester.takeException(), isNull);
        await host.leave();
      },
    );
  }

  testWidgets(
    'expense rows survive recreation, failed saves and pond switching',
    (tester) async {
      viewport(tester);
      final repo = expenses.TestExpenses();
      final container = ProviderContainer(
        overrides: [
          otherExpensesRepositoryProvider.overrideWithValue(repo),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        ],
      );
      addTearDown(container.dispose);
      final host = _Host(tester, container);
      Widget form(QuickPond pond) => Scaffold(
        body: OtherExpensesForm(pond: pond, now: () => expenses.day),
      );
      await host.show(form(expenses.pond()));
      await expenses.selectType(tester, 'Labour');
      await tester.enterText(expenses.field('expense-amount-'), '1250');
      await tester.enterText(expenses.field('expense-note-'), 'Gate repair');
      final rowKey = tester.widget(expenses.field('expense-amount-')).key;
      final second = QuickPond({...expenses.pond().data, 'id': 'second-pond'});
      await host.show(form(second));
      expect(find.text('Gate repair'), findsNothing);
      await host.show(form(expenses.pond()));
      expect(find.text('Gate repair'), findsOneWidget);
      expect(tester.widget(expenses.field('expense-amount-')).key, rowKey);
      repo.fail = true;
      final save = find.byKey(const ValueKey('save-other-expenses'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await host.leave();
      await host.show(form(expenses.pond()));
      expect(find.text('Gate repair'), findsOneWidget);
      repo.fail = false;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.saves, 1);
      await host.leave();
      expect(
        host.drafts.read(
          'expenses/${expenses.pond().id}/${expenses.pond().stockingDate}/null',
        ),
        isNull,
      );
      await host.show(form(expenses.pond()));

      expect(
        find.text('Gate repair'),
        findsOneWidget,
      ); // saved record remains visible
      expect(tester.takeException(), isNull);
      await host.leave();
    },
  );

  testWidgets(
    'saving one expense date leaves another dates unfinished entry intact',
    (tester) async {
      viewport(tester);
      final repo = expenses.TestExpenses();
      final container = ProviderContainer(
        overrides: [
          otherExpensesRepositoryProvider.overrideWithValue(repo),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        ],
      );
      addTearDown(container.dispose);
      final host = _Host(tester, container);
      Widget form() => Scaffold(
        body: OtherExpensesForm(pond: expenses.pond(), now: () => expenses.day),
      );
      await host.show(form());
      await expenses.selectType(tester, 'Labour');
      await tester.enterText(expenses.field('expense-amount-'), '1500');
      await tester.enterText(
        expenses.field('expense-note-'),
        'Today unfinished',
      );
      Future<void> choose(DateTime day) async {
        final date = find.byKey(const ValueKey('other-expenses-date'));
        await tester.ensureVisible(date);
        await tester.tap(date);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('expense-date-${seedDate(day)}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
      }

      await choose(expenses.day.subtract(const Duration(days: 1)));
      await expenses.selectType(tester, 'Electricity');
      await tester.enterText(expenses.field('expense-amount-'), '800');
      await tester.enterText(
        expenses.field('expense-note-'),
        'Yesterday saved',
      );
      final save = find.byKey(const ValueKey('save-other-expenses'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.saves, 1);
      await host.leave();
      await host.show(form());
      await choose(expenses.day);
      expect(find.text('Today unfinished'), findsOneWidget);
      expect(find.text('1500'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await host.leave();
    },
  );

  testWidgets(
    'Feed draft rows and product selection return with stable row identities',
    (tester) async {
      viewport(tester);
      final inventory = InventoryRepository(demo: true);
      await inventory.purchase(recordFeedPurchase(), 'draft-feed-stock');
      final container = ProviderContainer(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          inventoryRepositoryProvider.overrideWithValue(inventory),
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Farm')],
          ),
        ],
      );
      addTearDown(container.dispose);
      final host = _Host(tester, container);
      Widget form() => Scaffold(body: QuickFeedForm(pond: testRecordPond()));
      await host.show(form());
      await addRecord(tester);
      expect(
        recordQuantity(),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(" | "),
      );
      final savedProduct = (await inventory.stock('farm')).single;
      await chooseRecordProduct(tester, savedProduct.variantLabel);
      await tester.enterText(recordQuantity(), '12.75');
      final rowKey = tester.widget(recordQuantity()).key;
      await host.leave();
      await host.show(form());
      expect(find.text('12.75'), findsOneWidget);
      expect(find.text(savedProduct.variantLabel), findsWidgets);
      expect(tester.widget(recordQuantity()).key, rowKey);
      expect(tester.takeException(), isNull);
      await host.leave();
    },
  );

  testWidgets(
    'Water choices survive navigation and backgrounding; restart clears unfinished readings',
    (tester) async {
      viewport(tester);
      final container = ProviderContainer(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      final host = _Host(tester, container);
      Widget form() => Scaffold(body: WaterReportForm(pond: testRecordPond()));
      await host.show(form());
      await water.chooseWater(tester, 'ph', '8.0', delta: -250);
      await water.chooseWater(tester, 'salinity', '15');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('15'), findsWidgets);
      await host.leave();
      await host.show(form());
      expect(find.text('8.0'), findsWidgets);
      await host.leave();
      host.drafts.expire();
      container.invalidate(sessionDraftStoreProvider);
      final restarted = _Host(tester, container);
      await restarted.show(form());
      expect(find.text('8.0'), findsNothing);
      expect(tester.takeException(), isNull);
      await restarted.leave();
    },
  );

  testWidgets(
    'Discussion question draft stays in session without being written to disk',
    (tester) async {
      viewport(tester);
      SharedPreferences.setMockInitialValues({});
      await account('farmer-one', 'Anil');
      final repo = CommunityRepository(demo: true);
      final container = ProviderContainer(
        overrides: [communityRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final host = _Host(tester, container);
      await host.show(const CommunityComposeScreen());
      await tester.enterText(
        find.byType(TextFormField),
        'How should I record water changes after rain?',
      );
      await host.leave();
      await host.show(const CommunityComposeScreen());
      expect(
        find.text('How should I record water changes after rain?'),
        findsOneWidget,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('community.draft.')),
        isEmpty,
      );
      await host.leave();
      host.drafts.expire();
      container.invalidate(sessionDraftStoreProvider);
      final restarted = _Host(tester, container);
      await restarted.show(const CommunityComposeScreen());
      expect(
        find.text('How should I record water changes after rain?'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await restarted.leave();
    },
  );
}
