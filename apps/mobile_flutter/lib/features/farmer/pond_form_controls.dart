import 'package:flutter/material.dart';
import '../../app/theme.dart';
import 'compact_record_controls.dart';

/// Clear outlines scoped to pond setup, without changing other record forms.
abstract final class PondFormControls {
  static const outline = Color(0xFF809293);
  static InputDecoration input(String hint) =>
      CompactRecordControls.input(hint).copyWith(
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: outline, width: 1.25),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: outline, width: 1.25),
        ),
      );
  static Widget unit(Widget child) => Container(
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: outline)),
    ),
    child: DropdownButtonHideUnderline(child: child),
  );
  static ButtonStyle get location => CompactRecordControls.date.copyWith(
    side: const WidgetStatePropertyAll(BorderSide(color: outline, width: 1.25)),
    backgroundColor: const WidgetStatePropertyAll(Colors.white),
    foregroundColor: const WidgetStatePropertyAll(AquaColors.ink),
  );
}
