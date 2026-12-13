import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/form_control_design.dart';

/// The typography and field sizes shared by the pond record pages.
abstract final class RecordFormDesign {
  static const label = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: AquaColors.ink,
  );
  static const value = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: AquaColors.ink,
  );
  static const input = InputDecoration(
    isDense: true,
    contentPadding: FormControlDesign.padding,
    constraints: FormControlDesign.constraints,
    prefixIconConstraints: FormControlDesign.iconConstraints,
    suffixIconConstraints: FormControlDesign.iconConstraints,
    hintStyle: TextStyle(
      fontFamily: 'Noto Sans',
      fontSize: 13,
      fontWeight: FontWeight.w400,
      color: AquaColors.muted,
    ),
  );
  static ButtonStyle get outlined => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(FormControlDesign.fieldHeight),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    foregroundColor: AquaColors.brandStrong,
    textStyle: value,
    side: const BorderSide(color: AquaColors.inputLine),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );
  static ButtonStyle get save => FilledButton.styleFrom(
    backgroundColor: AquaColors.brand,
    foregroundColor: Colors.white,
    disabledBackgroundColor: AquaColors.surfaceHigh,
    disabledForegroundColor: AquaColors.muted,
    minimumSize: const Size.fromHeight(48),
    textStyle: label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
  static ThemeData theme(ThemeData base) => base.copyWith(
    textTheme: base.textTheme.copyWith(
      bodyLarge: base.textTheme.bodyLarge?.merge(value),
      bodyMedium: base.textTheme.bodyMedium?.merge(value),
      labelLarge: base.textTheme.labelLarge?.merge(label),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      isDense: true,
      contentPadding: input.contentPadding,
      constraints: input.constraints,
      prefixIconConstraints: input.prefixIconConstraints,
      suffixIconConstraints: input.suffixIconConstraints,
      labelStyle: label,
      hintStyle: input.hintStyle,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: outlined),
    filledButtonTheme: FilledButtonThemeData(style: save),
  );
}
