import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/form_control_design.dart';

abstract final class DiscussionPageDesign {
  static const title = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -.35,
    color: AquaColors.ink,
  );
  static const question = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const feedQuestion = question;
  static const reply = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 13,
    height: 1.5,
    fontWeight: FontWeight.w500,
    color: AquaColors.ink,
  );
  static const threadByline = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const threadMetadata = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 11,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: AquaColors.muted,
  );
  static const body = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 14,
    height: 22 / 14,
    fontWeight: FontWeight.w400,
    color: AquaColors.ink,
  );
  static const secondary = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 12,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: AquaColors.muted,
  );
  static const label = TextStyle(
    fontFamily: 'Discussion Sans',
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );

  static InputDecoration input(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: body.copyWith(color: AquaColors.muted),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: FormControlDesign.padding,
    constraints: FormControlDesign.constraints,
    prefixIconConstraints: FormControlDesign.iconConstraints,
    suffixIconConstraints: FormControlDesign.iconConstraints,
    errorMaxLines: 3,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.inputLine),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.inputLine),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: AquaColors.brand, width: 2),
    ),
  );

  static ButtonStyle get primary => FilledButton.styleFrom(
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    backgroundColor: AquaColors.brand,
    foregroundColor: Colors.white,
    textStyle: label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );

  static ButtonStyle get action => TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 4),
    textStyle: secondary,
    foregroundColor: AquaColors.brand,
  );

  static ButtonStyle get threadAction => TextButton.styleFrom(
    minimumSize: const Size(48, 32),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: threadMetadata,
    foregroundColor: AquaColors.brand,
  );

  static BoxDecoration threadBox({Color color = Colors.white}) => BoxDecoration(
    color: color,
    border: Border.all(color: AquaColors.line),
    borderRadius: BorderRadius.circular(10),
  );
}

class DiscussionAvatar extends StatelessWidget {
  const DiscussionAvatar({super.key, required this.name, this.radius = 17});
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    final initials = parts.isEmpty
        ? '?'
        : parts
              .take(2)
              .map((part) => part.characters.first)
              .join()
              .toUpperCase();
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFFE2EFF0),
        child: Text(
          initials,
          style: TextStyle(
            fontFamily: 'Discussion Sans',
            fontSize: radius < 16 ? 10 : 12,
            fontWeight: FontWeight.w600,
            color: AquaColors.brandStrong,
          ),
        ),
      ),
    );
  }
}

class DiscussionFilter extends StatelessWidget {
  const DiscussionFilter({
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
    child: InkWell(
      onTap: () {
        FocusScope.of(context).unfocus();
        onSelected();
      },
      child: Container(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AquaColors.brand : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: DiscussionPageDesign.secondary.copyWith(
            color: selected ? AquaColors.brand : AquaColors.muted,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    ),
  );
}
