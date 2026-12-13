import 'package:flutter/material.dart';

import '../../app/theme.dart';

abstract final class GroupedRecordsStyle {
  static const canvas = AquaColors.surface;
  static const surface = AquaColors.surface;
  static const header = AquaColors.surfaceHigh;
  static const total = AquaColors.surfaceLow;
  static const ink = AquaColors.ink;
  static const muted = AquaColors.muted;
  static const line = AquaColors.line;
  static const rowLine = AquaColors.surfaceHigh;
  static const accent = AquaColors.brand;
  static const selected = AquaColors.brandSoft;
  static const onSelected = AquaColors.onBrandSoft;
  static const frameWidth = 1.0;
  static const radius = 13.0;
  static const gap = 16.0;
  static const screenPadding = 20.0;
  static const contentPadding = 12.0;

  static const heading = TextStyle(
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w700,
    color: ink,
  );
}
