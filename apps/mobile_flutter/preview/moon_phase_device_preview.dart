// Emulator-only entry point for inspecting the production widgets with fixtures.
// The released APK continues to use lib/main.dart and live application data.
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/farm_overview.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/compact_farmer_home.dart';
import 'package:aqualedger_mobile/features/farmer/moon_phase_section.dart';
import 'package:flutter/material.dart';

void main() => runApp(MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AquaTheme.light,
  home: CompactFarmerHome(
    identity: const FarmerIdentity(name: 'Kumar', farmName: 'Blue Pond Farm'),
    totals: const FarmOverviewTotals(
      pondCount: 2, biomassKg: 2122.6, feedKg: 3184, survivalPercent: 89.1,
      runningValueRupees: 870266, valuedPondCount: 2,
    ),
    loading: false, failed: false, onRefresh: () async {}, onRetry: () {},
  ),
  routes: {
    for (final (route, date) in [
      ('/near-full', DateTime.utc(2026, 12, 23, 1, 28)),
      ('/waxing', DateTime.utc(2026, 12, 17, 5, 42)),
      ('/waning', DateTime.utc(2026, 12, 30, 18, 59)),
      ('/new', DateTime.utc(2026, 12, 9, 12)),
    ]) route: (context) => Scaffold(
      appBar: AppBar(title: const Text('Moon Phase')),
      body: SingleChildScrollView(padding: const EdgeInsets.all(16),
        child: MoonPhaseSection(clock: () => date.toLocal())),
    ),
  },
));
