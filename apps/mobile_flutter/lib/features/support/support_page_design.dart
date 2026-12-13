import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../farmer/compact_record_controls.dart';

/// Compact controls shared by the approved support pages.
abstract final class SupportPageDesign {
  static const title = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const label = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const value = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
    color: AquaColors.ink,
  );
  static const secondary = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.4,
    color: AquaColors.muted,
  );

  static InputDecoration input(String hint) =>
      CompactRecordControls.input(hint).copyWith(
        isDense: true,
        errorMaxLines: 3,
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
      );

  static ButtonStyle get primary => FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(44),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    backgroundColor: AquaColors.brand,
    foregroundColor: Colors.white,
    textStyle: label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );

  static ButtonStyle get action => TextButton.styleFrom(
    minimumSize: const Size(0, 32),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
    textStyle: secondary,
  );

  static ButtonStyle get attachment => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(42),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    textStyle: value,
    backgroundColor: Colors.white,
    side: const BorderSide(color: AquaColors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );
}

class SupportFilterChip extends StatelessWidget {
  const SupportFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? AquaColors.brand : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: selected ? AquaColors.brand : AquaColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () {
          FocusScope.of(context).unfocus();
          onSelected();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 30),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Noto Sans',
              fontSize: 11,
              height: 1.4,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? Colors.white : AquaColors.muted,
            ),
          ),
        ),
      ),
    ),
  );
}
