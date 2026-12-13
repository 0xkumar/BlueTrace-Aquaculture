import 'package:flutter/material.dart';

/// Shared visible field sizes. Content and accessibility text may grow taller.
abstract final class FormControlDesign {
  static const fieldHeight = 40.0;
  static const searchHeight = 48.0;
  static const radius = 8.0;
  static const value = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    fontWeight: FontWeight.w400,
  );
  static const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
  static const constraints = BoxConstraints(minHeight: fieldHeight);
  static const iconConstraints = BoxConstraints.tightFor(
    width: fieldHeight,
    height: fieldHeight,
  );
  static const input = InputDecoration(
    isDense: true,
    contentPadding: padding,
    constraints: constraints,
    prefixIconConstraints: iconConstraints,
    suffixIconConstraints: iconConstraints,
    hintStyle: value,
  );

  /// Search remains visibly larger than ordinary form fields.
  static InputDecoration search(InputDecoration decoration) =>
      decoration.copyWith(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        constraints: const BoxConstraints(minHeight: searchHeight),
        prefixIconConstraints: const BoxConstraints(
          minWidth: searchHeight,
          minHeight: searchHeight,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: searchHeight,
          minHeight: searchHeight,
        ),
      );

  static ButtonStyle get date => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(fieldHeight),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    alignment: Alignment.centerLeft,
    textStyle: value,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
  );
}
