import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';
import 'compact_record_controls.dart';

/// Compact presentation shared by the approved pond tools and profile pages.
abstract final class PondPageDesign {
  static const title = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const section = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 14,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const label = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );
  static const value = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: AquaColors.ink,
  );
  static const secondary = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w400,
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
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    foregroundColor: Colors.white,
    backgroundColor: AquaColors.brand,
    textStyle: label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );

  static ButtonStyle get outlined => OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(42),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    foregroundColor: AquaColors.brand,
    backgroundColor: Colors.white,
    textStyle: value,
    side: const BorderSide(color: AquaColors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );
}

class PondToolPage extends StatelessWidget {
  const PondToolPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: pageBackButton(context),
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: PondPageDesign.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: PondPageDesign.secondary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      actions: actions,
    ),
    body: SafeArea(child: child),
  );
}

class PondPageCard extends StatelessWidget {
  const PondPageCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: AquaColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class PondPageSection extends StatelessWidget {
  const PondPageSection(this.title, {super.key, this.meta});
  final String title;
  final String? meta;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: PondPageDesign.section)),
      if (meta != null) ...[
        const SizedBox(width: 8),
        Flexible(
          fit: FlexFit.tight,
          child: Text(
            meta!,
            textAlign: TextAlign.end,
            style: PondPageDesign.secondary.copyWith(fontSize: 10),
          ),
        ),
      ],
    ],
  );
}

class PondPageLine extends StatelessWidget {
  const PondPageLine(
    this.label,
    this.value, {
    super.key,
    this.detail,
    this.emphasize = false,
    this.last = false,
  });
  final String label, value;
  final String? detail;
  final bool emphasize, last;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: BoxDecoration(
      border: Border(
        bottom: last
            ? BorderSide.none
            : const BorderSide(color: AquaColors.line),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: PondPageDesign.secondary),
              if (detail != null && detail!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  detail!,
                  style: PondPageDesign.secondary.copyWith(fontSize: 11),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          fit: FlexFit.tight,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: emphasize ? PondPageDesign.label : PondPageDesign.value,
          ),
        ),
      ],
    ),
  );
}

class PondPageHeader extends StatelessWidget {
  const PondPageHeader({
    super.key,
    required this.name,
    this.farmName,
    this.doc,
    this.detail,
    this.status,
  });
  final String name;
  final String? farmName, detail, status;
  final int? doc;
  @override
  Widget build(BuildContext context) => PondPageCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: PondPageDesign.section)),
            if (doc != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft.withValues(alpha: .65),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'DOC $doc',
                  style: PondPageDesign.secondary.copyWith(
                    fontSize: 11,
                    color: AquaColors.brandStrong,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        if ((farmName?.isNotEmpty ?? false) ||
            (detail?.isNotEmpty ?? false)) ...[
          const SizedBox(height: 5),
          Text(
            [
              if (farmName?.isNotEmpty ?? false) farmName!,
              if (detail?.isNotEmpty ?? false) detail!,
            ].join(' · '),
            style: PondPageDesign.secondary.copyWith(fontSize: 11),
          ),
        ],
        if (status?.isNotEmpty ?? false) ...[
          const SizedBox(height: 7),
          Text(
            status!,
            style: PondPageDesign.secondary.copyWith(
              fontSize: 10,
              color: status == 'Running'
                  ? AquaColors.success
                  : AquaColors.muted,
            ),
          ),
        ],
      ],
    ),
  );
}
