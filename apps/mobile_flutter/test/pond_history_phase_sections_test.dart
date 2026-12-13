import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/domain/pond_history_doc.dart';
import 'package:aqualedger_mobile/core/domain/pond_history_phase.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_other_expenses.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cycle_overview_slides_test.dart' show overviewApp;
import 'fixtures/phase_history.dart';

void main() {
  test('phase split uses stocking date rather than nursery culture origin', () {
    final original = phaseHistoryArchive().history;
    final before = pondHistoryInPhase(
      original,
      stockingDate: DateTime(2026, 12, 3, 18),
      preparation: true,
    );
    final during = pondHistoryInPhase(
      original,
      stockingDate: DateTime(2026, 12, 3, 18),
      preparation: false,
    );
    expect(before.applications.map((e) => e.id), ['prep']);
    expect(during.applications.map((e) => e.id), ['stock', 'during']);
    expect(before.waterReports.single.date, DateTime(2026, 12, 2));
    expect(during.waterReports.single.date, DateTime(2026, 12, 3));
    expect(before.vibrioReports.single.date, DateTime(2026, 12, 2));
    expect(during.vibrioReports.single.date, DateTime(2026, 12, 3));
    expect(before.financials!.expenses.single.amountRupees, 200);
    expect(during.financials!.expenses.single.amountRupees, 400);
    expect(original.applications, hasLength(3));
    expect(original.financials!.expenses, hasLength(2));
    expect(before.cropCycles, isEmpty);
    expect(before.currentCropStartDate, isNull);
    expect(pondHistoryCultureDay(before, DateTime(2026, 12, 2)), isNull);
    expect(pondHistoryCultureDay(during, DateTime(2026, 12, 3)), 13);
    expect(during.cropCycles.single.closedAt, DateTime(2026, 12, 5));
  });

  test(
    'phase split preserves financial restrictions and section availability',
    () {
      final original = phaseHistoryArchive(money: false).history;
      for (final preparation in [true, false]) {
        final section = pondHistoryInPhase(
          original,
          stockingDate: DateTime(2026, 12, 3),
          preparation: preparation,
        );
        expect(section.financials, isNull);
        expect(section.applications.every((e) => e.amount == null), isTrue);
      }
    },
  );

  for (final (index, type) in [
    (1, PondTreatmentWeeklyTables),
    (4, PondWaterMatrix),
    (5, PondMicrobiologyMatrix),
    (8, PondHistoryOtherExpenses),
  ]) {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5)]) {
      testWidgets(
        'archive tab $index shows phase tables together at $width / $scale',
        (t) async {
          t.view.physicalSize = Size(width, 844);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          await t.pumpWidget(
            overviewApp(
              PondHistoryDetailScreen(
                pondId: 'pond-a',
                cycleId: 'old-crop',
                initialIndex: index,
              ),
              archive: phaseHistoryArchive(),
              textScale: scale,
            ),
          );
          await t.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pond-history-section-preparation')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('pond-history-section-during')),
            findsOneWidget,
          );
          expect(find.byType(type), findsNWidgets(2));
          expect(
            find.byKey(const ValueKey('pond-history-phase-all')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('pond-history-phase-preparation')),
            findsNothing,
          );
          final during = find.byKey(
            const ValueKey('pond-history-section-during'),
          );
          await t.ensureVisible(during);
          await t.pumpAndSettle();
          if (index == 8) {
            expect(find.text('₹200'), findsWidgets);
            expect(find.text('₹400'), findsWidgets);
            expect(find.text('₹600'), findsNothing);
          }
          expect(t.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'running history separates preparation without adding another request',
    (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            runningPondCycleProvider(
              'pond-a',
            ).overrideWith((_) async => phaseHistoryArchive(running: true)),
          ],
          child: overviewApp(
            const PondHistoryDetailScreen(pondId: 'pond-a', initialIndex: 1),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(PondTreatmentWeeklyTables), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('pond-history-section-preparation')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('pond-history-section-during')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a cycle without preparation keeps one normal table', (t) async {
    await t.pumpWidget(
      overviewApp(
        const PondHistoryDetailScreen(
          pondId: 'pond-a',
          cycleId: 'old-crop',
          initialIndex: 1,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(PondTreatmentWeeklyTables), findsOneWidget);
    expect(
      find.byKey(const ValueKey('pond-history-section-preparation')),
      findsNothing,
    );
    expect(t.takeException(), isNull);
  });
}
