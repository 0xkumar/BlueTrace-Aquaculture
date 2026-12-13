import 'package:aqualedger_mobile/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
}

void main() {
  test('pond palette keeps labels and primary actions readable', () {
    for (final bg in [
      AquaColors.surface,
      AquaColors.background,
      AquaColors.mist,
      AquaColors.brandSoft,
      AquaColors.field,
    ]) {
      expect(contrast(AquaColors.ink, bg), greaterThanOrEqualTo(4.5));
      expect(contrast(AquaColors.muted, bg), greaterThanOrEqualTo(4.5));
    }
    expect(contrast(Colors.white, AquaColors.brand), greaterThanOrEqualTo(4.5));
    expect(
      contrast(Colors.white, AquaColors.brandHighlight),
      greaterThanOrEqualTo(4.5),
    );
    for (final pair in [
      (AquaColors.information, AquaColors.informationSoft),
      (AquaColors.success, AquaColors.successSoft),
      (AquaColors.warning, AquaColors.warningSoft),
      (AquaColors.danger, AquaColors.dangerSoft),
    ]) {
      expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
    }
    expect(
      contrast(AquaColors.inputLine, AquaColors.field),
      greaterThanOrEqualTo(3),
    );
  });

  test('cards and fields retain visible boundaries', () {
    final theme = AquaTheme.light;
    expect(theme.scaffoldBackgroundColor, isNot(theme.cardTheme.color));
    final card = theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(card.side.width, greaterThanOrEqualTo(1.25));
    final input =
        theme.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
    final focus =
        theme.inputDecorationTheme.focusedBorder! as OutlineInputBorder;
    expect(input.borderSide.color, AquaColors.inputLine);
    expect(focus.borderSide.width, greaterThan(input.borderSide.width));
  });
}
