import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/form_control_design.dart';
import 'record_form_design.dart';

abstract final class CompactRecordControls {
  static final value = RecordFormDesign.value.copyWith(fontSize: 13);
  static final label = RecordFormDesign.label.copyWith(fontSize: 13);
  static const storeLockedFill = Color(0xFFE9EFEE);
  static const storeLockedText = Color(0xFF5B6F72);
  static const storeCalculatedFill = Color(0xFFE5F1F2);
  static const storeCalculatedLine = Color(0xFFC0D9DC);
  static const storeOutline = Color(0xFF93A4A5);
  static final storeHint = value.copyWith(color: const Color(0xFF5F7276));
  static const storeLockIcon = Icon(
    Icons.lock_outline_rounded,
    size: 15,
    color: storeLockedText,
  );
  static const storeLockConstraints = BoxConstraints(
    minWidth: 36,
    minHeight: 40,
  );
  static final calculatedLabel = value.copyWith(
    fontSize: 11,
    color: AquaColors.muted,
  );
  static TextStyle storeValue({bool locked = false, bool calculated = false}) =>
      value.copyWith(
        color: locked
            ? storeLockedText
            : calculated
            ? AquaColors.brandStrong
            : AquaColors.ink,
        fontWeight: calculated ? FontWeight.w500 : FontWeight.w400,
      );
  static InputDecoration storeInput(
    String hint, {
    bool locked = false,
    bool calculated = false,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(
        color: locked
            ? AquaColors.line
            : calculated
            ? storeCalculatedLine
            : storeOutline,
        width: 1,
      ),
    );
    return input(hint).copyWith(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      constraints: const BoxConstraints(minHeight: 40),
      fillColor: locked
          ? storeLockedFill
          : calculated
          ? storeCalculatedFill
          : Colors.white,
      hintStyle: locked
          ? storeHint.copyWith(color: storeLockedText)
          : storeHint,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: calculated
          ? border
          : OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AquaColors.brand, width: 2),
            ),
      suffixIcon: locked ? storeLockIcon : null,
      suffixIconConstraints: locked ? storeLockConstraints : null,
    );
  }

  static ButtonStyle get storeDate => date.copyWith(
    minimumSize: const WidgetStatePropertyAll(Size.fromHeight(40)),
    backgroundColor: const WidgetStatePropertyAll(Colors.white),
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.focused)
            ? AquaColors.brand
            : storeOutline,
        width: states.contains(WidgetState.focused) ? 2 : 1,
      ),
    ),
  );
  static InputDecoration input(String hint) => RecordFormDesign.input.copyWith(
    hintText: hint,
    filled: true,
    fillColor: Colors.white,
    contentPadding: FormControlDesign.padding,
    constraints: FormControlDesign.constraints,
    hintStyle: RecordFormDesign.input.hintStyle?.copyWith(fontSize: 13),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.line),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.brand, width: 1.5),
    ),
  );
  static InputDecoration search(String hint) =>
      FormControlDesign.search(input(hint));

  static ButtonStyle get date => OutlinedButton.styleFrom(
    alignment: Alignment.centerLeft,
    foregroundColor: AquaColors.ink,
    minimumSize: const Size.fromHeight(FormControlDesign.fieldHeight),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    side: const BorderSide(color: AquaColors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    textStyle: value,
  );
  static ButtonStyle get save => RecordFormDesign.save.copyWith(
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}

class StoreRecordTheme extends StatelessWidget {
  const StoreRecordTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(
      context,
    ).copyWith(disabledColor: CompactRecordControls.storeLockedText),
    child: child,
  );
}

class CompactRecordLabel extends StatelessWidget {
  const CompactRecordLabel(
    this.label,
    this.field, {
    super.key,
    this.required = false,
    this.calculated = false,
  });
  final String label;
  final Widget field;
  final bool required;
  final bool calculated;
  @override
  Widget build(BuildContext context) {
    final text = Text.rich(
      TextSpan(
        text: label,
        style: CompactRecordControls.label,
        children: [
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: AquaColors.danger),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (calculated)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                const SizedBox(width: 10),
                Text(
                  'Calculated',
                  style: CompactRecordControls.calculatedLabel,
                ),
              ],
            )
          else
            text,
          const SizedBox(height: 6),
          field,
        ],
      ),
    );
  }
}
