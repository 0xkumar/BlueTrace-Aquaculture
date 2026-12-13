import 'dart:convert';

import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/core/data/feeding_tray_repository.dart';
import 'package:aqualedger_mobile/core/domain/tray_observation.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/feeding_tray_form.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider;
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inline_pond_record_form.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';

void main() {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  final today = DateTime(india.year, india.month, india.day);
  final selectedDay = today.subtract(const Duration(days: 2));
  late InventoryRepository repo;
  late FeedingTrayRepository trayRepo;
  late QuickPond pond;
  late String feedProduct, treatmentProduct;
  var closed = false;

  PondCycle cycle() => PondCycle.fromRow({
    'id': 'crop',
    'stocking_date': seedDate(pond.stockingDate!),
    'check_tray_count': pond.trayCount,
    if (closed) 'closed_at': seedDate(today),
  });

  Future<PondCycleArchive> archive() async {
    final feeds = <PondFeedHistoryEntry>[];
    final trayChecks = <PondTrayHistoryEntry>[];
    for (var i = 0; i < 31; i++) {
      for (final value in await trayRepo.observations(
        pond,
        today.subtract(Duration(days: i)),
      )) {
        trayChecks.add(
          PondTrayHistoryEntry(
            feedingDate: value.date,
            feedNumber: value.feedNumber,
            checkAfterMinutes: value.minutes,
            readings: value.readings.map((r) => r.code).toList(),
          ),
        );
      }
      for (final entry in await repo.recordEntries(
        pond,
        feed: true,
        date: today.subtract(Duration(days: i)),
      )) {
        feeds.add(
          PondFeedHistoryEntry(
            date: entry.date,
            session: entry.session!,
            quantityKg: entry.quantity!,
            productName: entry.name,
          ),
        );
      }
    }
    final treatments = await repo.recordEntries(pond, feed: false);
    return PondCycleArchive(
      cycle: cycle(),
      history: PondHistory(
        currentCropStartDate: pond.stockingDate,
        feedEntries: feeds,
        applications: [
          for (final entry in treatments)
            PondApplicationHistoryEntry(
              id: entry.id,
              date: entry.date,
              name: entry.name,
              quantity: entry.quantity,
              unit: entry.unit,
              amount: null,
            ),
        ],
        counts: [],
        trayChecks: trayChecks,
      ),
    );
  }

  setUp(() async {
    seedRecordPond();
    closed = false;
    pond = QuickPond({...testRecordPond().data, 'current_crop_id': 'crop'});
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
      QuickInputRepository.cyclesKey: [
        jsonEncode({
          'id': 'crop',
          'pond_id': pond.id,
          'stocking_date': seedDate(pond.stockingDate!),
          'check_tray_count': pond.trayCount,
        }),
      ],
    });
    repo = InventoryRepository(demo: true);
    trayRepo = FeedingTrayRepository(QuickInputRepository(demo: true));
    await repo.purchase(
      recordFeedPurchase(bags: 100, recordDate: pond.stockingDate),
      'purchase-feed',
    );
    await repo.purchase(
      recordTreatmentPurchase(quantity: 100, recordDate: pond.stockingDate),
      'purchase-treatment',
    );
    final stock = await repo.stock('farm');
    feedProduct = stock.firstWhere((item) => item.category == 'Feed').id;
    treatmentProduct = stock.firstWhere((item) => item.category != 'Feed').id;
    await repo.saveRecordEntries(pond, [
      for (var day = 0; day < 7; day++)
        for (var session = 1; session <= 2; session++)
          PondRecordEntry(
            id: 'feed-$day-$session',
            date: today.subtract(Duration(days: day)),
            name: 'Avanti 2',
            quantity: 10,
            session: session,
            unit: 'kg',
            inventoryProductId: feedProduct,
          ),
    ], feed: true);
    await repo.saveRecordEntries(pond, [
      for (final (id, quantity) in [('treatment-a', 2), ('treatment-b', 3)])
        PondRecordEntry(
          id: id,
          date: selectedDay,
          name: 'Pond care',
          quantity: quantity.toDouble(),
          unit: 'kg',
          inventoryProductId: treatmentProduct,
        ),
    ], feed: false);
  });

  Future<void> pumpHistory(WidgetTester tester, {int index = 0}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          inventoryRepositoryProvider.overrideWithValue(repo),
          feedingTrayRepositoryProvider.overrideWithValue(trayRepo),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
          quickPondsProvider.overrideWith((ref) async => [pond]),
          pondsProvider.overrideWith(
            (ref) async => const [
              PondSummary(
                id: 'pond',
                name: 'Pond One',
                species: Species.vannamei,
                doc: 30,
                todayFeedKg: 20,
                latestCount: null,
                countAgeDays: null,
                estimatedBiomassKg: null,
                status: DataStatus.good,
              ),
            ],
          ),
          pondCyclesProvider('pond').overrideWith((ref) async => [cycle()]),
          runningPondCycleProvider('pond').overrideWith((ref) => archive()),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => Consumer(
            builder: (_, ref, _) => SessionDraftScope(
              store: ref.watch(sessionDraftStoreProvider),
              child: child!,
            ),
          ),
          home: PondHistoryDetailScreen(pondId: 'pond', initialIndex: index),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tapPencil(WidgetTester tester, String key) async {
    final pencil = find.byKey(ValueKey(key));
    await tester.ensureVisible(pencil);
    await tester.pumpAndSettle();
    await tester.tap(pencil);
    await tester.pumpAndSettle();
    expect(find.byType(QuickInputScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  Future<void> unlockInputs(WidgetTester tester, {bool feed = true}) async {
    final quantities = recordQuantity();
    expect(tester.widget<TextField>(quantities.first).enabled, isFalse);
    expect(recordOptions(feed: feed), findsWidgets);
    await editRecordForm(tester, feed: feed);
    expect(tester.widget<TextField>(quantities.first).enabled, isTrue);
    expect(find.text('Save changes'), findsOneWidget);
  }

  testWidgets(
    'Feed edits the selected day and returns to the same scroll position',
    (tester) async {
      await pumpHistory(tester);
      expect(find.text('Edit'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('feed-history-view-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('feed-history-view-detailed')),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      await tester.tap(find.byKey(const ValueKey('feed-history-view-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-history-view-general')));
      await tester.pumpAndSettle();
      final pencil = find.byKey(ValueKey('edit-feed-${seedDate(selectedDay)}'));
      await tester.ensureVisible(pencil);
      await tester.pumpAndSettle();
      final topBefore = tester.getTopLeft(pencil).dy;
      await tester.tap(pencil);
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('quantity-feed-2-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('quantity-feed-0-1')), findsNothing);
      expect(find.text('Farm:  '), findsOneWidget);
      expect(find.text('Ponds:  '), findsOneWidget);
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('entry-heading-feed-2-1')))
            .dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('entry-heading-feed-2-2')))
              .dy,
        ),
      );
      await unlockInputs(tester);
      await tester.enterText(
        find.byKey(const ValueKey('quantity-feed-2-1')),
        '15',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save-feed')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final entries = await repo.recordEntries(
        pond,
        feed: true,
        date: selectedDay,
      );
      expect(entries.length, 2);
      expect(entries.first.id, 'feed-2-1');
      expect(entries.first.quantity, 15);
      expect(entries.last.quantity, 10);
      expect(tester.getTopLeft(pencil).dy, closeTo(topBefore, 1));
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const PageStorageKey('pond-history-detail-0')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('feed-history-total-value')),
            )
            .data,
        '145 kg',
      );
      expect(find.text('General view'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Treatment opens the selected day in Daily Inputs and returns to its tab',
    (tester) async {
      await pumpHistory(tester, index: 1);
      expect(find.text('Edit'), findsNothing);
      await tapPencil(tester, 'edit-treatment-treatment-b');
      expect(
        find.byKey(const ValueKey('quantity-treatment-a')),
        findsOneWidget,
      );
      await unlockInputs(tester, feed: false);
      await tester.enterText(
        find.byKey(const ValueKey('quantity-treatment-b')),
        '4',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save-treatment')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final entries = await repo.recordEntries(
        pond,
        feed: false,
        date: selectedDay,
      );
      expect(
        entries.firstWhere((entry) => entry.id == 'treatment-a').quantity,
        2,
      );
      expect(
        entries.firstWhere((entry) => entry.id == 'treatment-b').quantity,
        4,
      );
      expect(
        find.byKey(const ValueKey('edit-treatment-treatment-b')),
        findsOneWidget,
      );
      expect(
        (await repo.stock(
          'farm',
        )).firstWhere((item) => item.id == treatmentProduct).remaining,
        94,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Cancel restores locked Daily Inputs without saving a treatment correction',
    (tester) async {
      await pumpHistory(tester, index: 1);
      await tapPencil(tester, 'edit-treatment-treatment-a');
      await unlockInputs(tester, feed: false);
      await tester.enterText(
        find.byKey(const ValueKey('quantity-treatment-a')),
        '8',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsOneWidget);
      expect(recordOptions(feed: false), findsWidgets);
      expect(
        (await repo.recordEntries(
          pond,
          feed: false,
          date: selectedDay,
        )).firstWhere((entry) => entry.id == 'treatment-a').quantity,
        2,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final feed in [true, false]) {
    final label = feed ? 'Feed' : 'Treatment';
    final pencilKey = feed
        ? 'edit-feed-${seedDate(selectedDay)}'
        : 'edit-treatment-treatment-a';
    final quantityKey = feed ? 'quantity-feed-2-1' : 'quantity-treatment-a';

    testWidgets(
      '$label first system Back closes the keyboard and second returns to History',
      (tester) async {
        addTearDown(tester.view.resetViewInsets);
        await pumpHistory(tester, index: feed ? 0 : 1);
        await tapPencil(tester, pencilKey);
        await unlockInputs(tester, feed: feed);
        await tester.showKeyboard(find.byKey(ValueKey(quantityKey)));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(QuickInputScreen), findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(find.text('Discard changes?'), findsNothing);

        // The device reports the closed keyboard after its animation finishes.
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(QuickInputScreen), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '$label keeps unsaved changes on keyboard Back and restores after reopening',
      (tester) async {
        addTearDown(tester.view.resetViewInsets);
        await pumpHistory(tester, index: feed ? 0 : 1);
        await tapPencil(tester, pencilKey);
        await unlockInputs(tester, feed: feed);
        final quantity = find.byKey(ValueKey(quantityKey));
        await tester.enterText(quantity, '8');
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(QuickInputScreen), findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(find.text('Discard changes?'), findsNothing);
        expect(tester.widget<TextField>(quantity).controller!.text, '8');

        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(QuickInputScreen), findsNothing);
        await tapPencil(tester, pencilKey);
        expect(tester.widget<TextField>(quantity).controller!.text, '8');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Concurrent corrections remain on the editor without overwriting',
    (tester) async {
      await pumpHistory(tester, index: 1);
      await tapPencil(tester, 'edit-treatment-treatment-a');
      await unlockInputs(tester, feed: false);
      final original = (await repo.recordEntries(
        pond,
        feed: false,
        date: selectedDay,
      )).firstWhere((entry) => entry.id == 'treatment-a');
      await repo.saveRecordEntries(pond, [
        PondRecordEntry(
          id: original.id,
          date: original.date,
          name: original.name,
          quantity: 5,
          unit: original.unit,
          inventoryProductId: original.inventoryProductId,
          expectedRevision: original.revision,
        ),
      ], feed: false);
      await tester.enterText(
        find.byKey(const ValueKey('quantity-treatment-a')),
        '6',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save-treatment')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsOneWidget);
      final conflict = find.textContaining('changed elsewhere');
      await tester.scrollUntilVisible(
        conflict,
        250,
        scrollable: find
            .descendant(
              of: find.byType(InlinePondRecordForm),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            )
            .first,
      );
      expect(conflict, findsOneWidget);
      expect(
        (await repo.recordEntries(
          pond,
          feed: false,
          date: selectedDay,
        )).firstWhere((entry) => entry.id == 'treatment-a').quantity,
        5,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Check Tray pencil opens the selected day locked and saves back to History',
    (tester) async {
      await trayRepo.saveAll(pond, [
        for (final feed in [1, 2])
          TrayObservation(
            id: 'tray-$feed',
            date: selectedDay,
            feedNumber: feed,
            minutes: 60,
            readings: List.filled(pond.trayCount, TrayReading.empty),
          ),
      ]);
      await pumpHistory(tester, index: 2);
      final pencil = find.byKey(ValueKey('edit-tray-${seedDate(selectedDay)}'));
      await tester.ensureVisible(pencil);
      await tester.pumpAndSettle();
      final topBefore = tester.getTopLeft(pencil).dy;
      await tapPencil(tester, 'edit-tray-${seedDate(selectedDay)}');
      final screen = tester.widget<QuickInputScreen>(
        find.byType(QuickInputScreen),
      );
      expect(screen.kind, QuickInputKind.tray);
      expect(DateUtils.isSameDay(screen.initialDate, selectedDay), isTrue);
      expect(find.byType(FeedingTrayForm), findsOneWidget);
      expect(find.byKey(const ValueKey('tray-menu-tray-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('save-tray')), findsNothing);
      expect(
        tester.widget<AquaDropdownFormField<int>>(trayTimeField(1)).onChanged,
        isNull,
      );
      final menu = find.byKey(const ValueKey('tray-menu-tray-1'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-tray-tray-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(trayTimeField(1));
      await tester.pumpAndSettle();
      await tester.tap(trayTimeField(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.30 hr').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final values = await trayRepo.observations(pond, selectedDay);
      expect(values.map((v) => v.feedNumber), [1, 2]);
      expect(values.map((v) => v.minutes), [90, 60]);
      expect(tester.getTopLeft(pencil).dy, closeTo(topBefore, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Blank Check Tray dates open new observations and return after saving',
    (tester) async {
      await pumpHistory(tester, index: 2);
      await tapPencil(tester, 'edit-tray-${seedDate(selectedDay)}');
      expect(
        tester.widget<AquaDropdownFormField<int>>(trayTimeField(1)).onChanged,
        isNotNull,
      );
      await tester.ensureVisible(trayTimeField(1));
      await tester.pumpAndSettle();
      await tester.tap(trayTimeField(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 hr').last);
      await tester.pumpAndSettle();
      for (var tray = 1; tray <= pond.trayCount; tray++) {
        final reading = find.byKey(ValueKey('tray-$tray-EMPTY'));
        await tester.ensureVisible(reading);
        await tester.pumpAndSettle();
        await tester.tap(reading);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('save-tray')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final saved = await trayRepo.observations(pond, selectedDay);
      expect(saved.single.feedNumber, 1);
      expect(saved.single.minutes, 60);
      expect(
        saved.single.readings,
        List.filled(pond.trayCount, TrayReading.empty),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('A Check Tray shortcut without feeds explains how to start', (
    tester,
  ) async {
    final emptyDay = today.subtract(const Duration(days: 8));
    await pumpHistory(tester, index: 2);
    await tapPencil(tester, 'edit-tray-${seedDate(emptyDay)}');
    expect(
      find.text(
        'Add feed data for this date. A check tray section will appear for each feed.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-tray')))
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(QuickInputScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Completed cycles show no edit pencils', (tester) async {
    closed = true;
    await pumpHistory(tester);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    await tester.ensureVisible(find.text('Check Tray Records').first);
    await tester.tap(find.text('Check Tray Records').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    await tester.ensureVisible(find.text('Treatment').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treatment').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Feed 1 through Feed 4 match the calendar page and start locked',
    (tester) async {
      await repo.saveRecordEntries(pond, [
        for (final session in [4, 3])
          PondRecordEntry(
            id: 'feed-2-$session',
            date: selectedDay,
            name: 'Avanti 2',
            quantity: 10,
            session: session,
            unit: 'kg',
            inventoryProductId: feedProduct,
          ),
      ], feed: true);
      Future<List<String>> headingOrder() async {
        final positions = <(String, double)>[];
        final scrollable = find
            .descendant(
              of: find.byType(InlinePondRecordForm),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        for (var session = 1; session <= 4; session++) {
          final heading = find.byKey(ValueKey('entry-heading-feed-2-$session'));
          await tester.scrollUntilVisible(heading, 180, scrollable: scrollable);
          await tester.pumpAndSettle();
          positions.add((
            'Feed $session',
            tester.getTopLeft(heading).dy +
                tester.state<ScrollableState>(scrollable).position.pixels,
          ));
        }
        positions.sort((a, b) => a.$2.compareTo(b.$2));
        expect(recordOptions(), findsWidgets);
        expect(
          tester.widget<TextField>(recordQuantity().last).enabled,
          isFalse,
        );
        return positions.map((item) => item.$1).toList();
      }

      await pumpHistory(tester);
      await tapPencil(tester, 'edit-feed-${seedDate(selectedDay)}');
      final shortcut = tester.widget<QuickInputScreen>(
        find.byType(QuickInputScreen),
      );
      expect(DateUtils.isSameDay(shortcut.initialDate, selectedDay), isTrue);
      expect(shortcut.initialPondId, pond.id);
      final fromHistory = await headingOrder();
      expect(fromHistory, ['Feed 1', 'Feed 2', 'Feed 3', 'Feed 4']);
      await tester.pumpWidget(const SizedBox());
      await pumpRecordForm(tester, repo: repo);
      await tester.tap(find.byKey(const ValueKey('feed-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('${selectedDay.day}').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        find.text(DateFormat('d MMMM yyyy').format(selectedDay)),
        findsOneWidget,
      );
      expect(await headingOrder(), fromHistory);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'A blank Feed date opens Daily Inputs for a new entry and returns after saving',
    (tester) async {
      final blank = today.subtract(const Duration(days: 8));
      await pumpHistory(tester);
      await tapPencil(tester, 'edit-feed-${seedDate(blank)}');
      expect(
        find.text(DateFormat('d MMMM yyyy').format(blank)),
        findsOneWidget,
      );
      expect(recordOptions(), findsNothing);
      expect(find.text('Feed 1'), findsOneWidget);
      expect(tester.widget<TextField>(recordQuantity()).enabled, isTrue);
      await tester.enterText(recordQuantity(), '7.5');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save-feed')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      final entries = await repo.recordEntries(pond, feed: true, date: blank);
      expect(entries.single.quantity, 7.5);
      expect(entries.single.session, 1);
      expect(
        find.byKey(ValueKey('edit-feed-${seedDate(blank)}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'An empty Treatment history shows blank dates that open new Daily Inputs entries',
    (tester) async {
      for (final entry in await repo.recordEntries(pond, feed: false)) {
        await repo.deleteRecordEntry(pond, entry, feed: false);
      }
      final blank = today.subtract(const Duration(days: 1));
      await pumpHistory(tester, index: 1);
      await tapPencil(tester, 'edit-treatment-date-${seedDate(blank)}');
      expect(
        find.text(DateFormat('d MMMM yyyy').format(blank)),
        findsOneWidget,
      );
      expect(recordOptions(feed: false), findsNothing);
      expect(tester.widget<TextField>(recordQuantity()).enabled, isTrue);
      final name = (await repo.stock(
        'farm',
      )).firstWhere((item) => item.id == treatmentProduct).name;
      await chooseRecordProduct(tester, name);
      await tester.enterText(recordQuantity(), '3');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('save-treatment')));
      await tester.pumpAndSettle();
      expect(find.byType(QuickInputScreen), findsNothing);
      expect(
        (await repo.recordEntries(
          pond,
          feed: false,
          date: blank,
        )).single.quantity,
        3,
      );
      expect(
        find.byKey(ValueKey('edit-treatment-date-${seedDate(blank)}')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
