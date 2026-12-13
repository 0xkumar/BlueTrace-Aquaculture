import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/domain/cycle_report.dart';

abstract final class ReportStudioStyle {
  static const surface = AquaColors.surface;
  static const soft = Color(0xFFE4F0EF);
  static const header = Color(0xFFE9F1EF);
  static const wash = AquaColors.surfaceLow;
  static const primary = AquaColors.brand;
  static const ink = AquaColors.ink;
  static const muted = AquaColors.muted;
  static const line = AquaColors.line;

  static TextStyle text(
    double size, {
    Color color = ink,
    FontWeight weight = FontWeight.w400,
    double height = 1.5,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    color: color,
    height: height,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Keeps each pond's newest cycles together in both report breakdowns.
List<ReportCycleResult> reportStudioCycles(CycleReportResult report) {
  final ponds = <String, List<ReportCycleResult>>{};
  for (final cycle in report.cycles) {
    ponds.putIfAbsent(cycle.entry.pond.id, () => []).add(cycle);
  }
  for (final cycles in ponds.values) {
    cycles.sort((a, b) {
      final byDate = b.entry.cycle.stockingDate.compareTo(
        a.entry.cycle.stockingDate,
      );
      return byDate != 0 ? byDate : b.entry.number.compareTo(a.entry.number);
    });
  }
  return ponds.values.expand((cycles) => cycles).toList(growable: false);
}
