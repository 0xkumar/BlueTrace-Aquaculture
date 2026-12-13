import 'package:flutter/material.dart';

import 'pond_history_screen.dart';

export 'cycle_recorded_financials.dart' show CycleRecordedFinancials;

/// A selected cycle opens its Overview while retaining every swipeable record.
class PondCycleOverviewScreen extends StatelessWidget {
  const PondCycleOverviewScreen({
    super.key,
    required this.pondId,
    required this.cycleId,
  });
  final String pondId, cycleId;

  @override
  Widget build(BuildContext context) => PondHistoryDetailScreen(
    pondId: pondId,
    cycleId: cycleId,
    initialOverview: true,
  );
}
