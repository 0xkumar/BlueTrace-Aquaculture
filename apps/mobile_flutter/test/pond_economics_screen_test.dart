import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'fixtures/running_cycle.dart';
import 'dart:async';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_economics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pond_history_economics_test.dart' show economicsHistory;

void main() {
  Future<void> pump(
    WidgetTester tester,
    Future<PondHistory> Function() load,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => const []),
          runningPondCycleProvider(
            'pond-a',
          ).overrideWith((ref) async => runningArchive(await load())),
          runningPondValuationProvider('pond-a').overrideWith(
            (ref) async =>
                (feedPercent: 2.58, prices: <double, double>{60: 300}),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondEconomicsScreen(pondId: 'pond-a'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('failed report load offers retry without fabricated totals', (
    tester,
  ) async {
    var calls = 0;
    await pump(tester, () async {
      if (++calls == 1) {
        throw const FormatException(
          'You do not have permission to view this pond.',
        );
      }
      return economicsHistory();
    });
    expect(find.textContaining('permission'), findsOneWidget);
    expect(find.text('Expense Breakdown'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Expense Breakdown'), findsOneWidget);
    expect(find.text('₹3,400.00'), findsNWidgets(2));
    expect(calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending report has no fabricated totals', (tester) async {
    final request = Completer<PondHistory>();
    await pump(tester, () => request.future);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Expense Breakdown'), findsNothing);
  });

  testWidgets('pull to refresh reloads the economics data', (tester) async {
    var calls = 0;
    await pump(tester, () async {
      calls++;
      return economicsHistory();
    });
    await tester.pumpAndSettle();
    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    final refresh = indicator.show();
    await tester.pumpAndSettle();
    await refresh;
    expect(calls, 2);
    expect(find.text('₹3,400.00'), findsNWidgets(2));
  });
}
