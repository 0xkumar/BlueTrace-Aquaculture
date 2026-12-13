import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycle_overview_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycles_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_browser_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final scale in [1.0, 1.5]) {
    for (final screen in ['cycles', 'overview', 'browser']) {
      testWidgets('archived $screen fits 360px at text scale $scale', (
        t,
      ) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final cycle = PondCycle.fromRow({
          'id': 'crop',
          'cycle_number': 10,
          'stocking_date': '2026-05-04',
          'closed_at': '2026-09-20',
          'harvest_date': '2026-09-19',
          'hatchery_name': 'A long hatchery name added by the farmer',
          'total_seed': 250000,
          'species': 'VANNAMEI',
        });
        final archive = PondCycleArchive(
          cycle: cycle,
          history: const PondHistory(
            feedEntries: [],
            applications: [],
            counts: [],
          ),
        );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              pondsProvider.overrideWith(
                (ref) async => [
                  const PondSummary(
                    id: 'pond',
                    name: 'A very long pond name entered by the farmer',
                    species: Species.vannamei,
                    doc: 90,
                    todayFeedKg: 0,
                    latestCount: null,
                    countAgeDays: null,
                    estimatedBiomassKg: null,
                    status: DataStatus.good,
                  ),
                ],
              ),
              quickPondsProvider.overrideWith(
                (ref) async => const [
                  QuickPond({
                    'id': 'pond',
                    'name': 'A very long pond name entered by the farmer',
                    'farm_id': 'farm',
                    'farms': {
                      'name': 'A very long farm name entered by the farmer',
                    },
                    'status': 'CLOSED',
                  }),
                ],
              ),
              pondCyclesProvider('pond').overrideWith((ref) async => [cycle]),
              pondCycleHistoryProvider((
                pondId: 'pond',
                cycleId: 'crop',
              )).overrideWith((ref) async => archive),
            ],
            child: MaterialApp(
              theme: AquaTheme.light,
              home: screen == 'browser'
                  ? const PondHistoryBrowserScreen()
                  : screen == 'cycles'
                  ? const PondCyclesScreen(pondId: 'pond')
                  : const PondCycleOverviewScreen(
                      pondId: 'pond',
                      cycleId: 'crop',
                    ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  }
}
