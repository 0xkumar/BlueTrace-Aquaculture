import 'package:flutter/material.dart';
import '../../app/theme.dart';
import 'page_navigation.dart';

class AquaPage extends StatelessWidget {
  const AquaPage({
    super.key,
    required this.title,
    this.eyebrow,
    this.titleStyle,
    this.actions = const [],
    required this.child,
    this.bottomNavigationBar,
    this.floatingActionButton,
  });
  final String title;
  final String? eyebrow;
  final TextStyle? titleStyle;
  final List<Widget> actions;
  final Widget child;
  final Widget? bottomNavigationBar, floatingActionButton;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: pageBackButton(context),
      backgroundColor: AquaColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 78,
      titleSpacing: 20,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (eyebrow != null) Eyebrow(eyebrow!),
          Text(
            title,
            style: titleStyle ?? Theme.of(context).textTheme.headlineMedium,
          ),
        ],
      ),
      actions: actions,
    ),
    body: SafeArea(child: child),
    bottomNavigationBar: bottomNavigationBar,
    floatingActionButton: floatingActionButton,
  );
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: .7,
      color: AquaColors.muted,
    ),
  );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.text, {super.key, this.tone = 'neutral', this.icon});
  final String text, tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      'success' => (AquaColors.successSoft, AquaColors.success),
      'warning' => (AquaColors.warningSoft, AquaColors.warning),
      'danger' => (AquaColors.dangerSoft, AquaColors.danger),
      _ => (AquaColors.brandSoft, AquaColors.brand),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    this.secondaryValue,
    this.detail,
    this.emphasis = false,
    this.compact = false,
    this.outlined = false,
  });
  final String label, value;
  final String? secondaryValue;
  final String? detail;
  final bool emphasis;
  final bool compact;

  /// Compact sentence-case metrics used by the pond insights design.
  /// Other dashboards retain their existing card appearance by default.
  final bool outlined;

  TextStyle? _valueStyle(BuildContext context) =>
      Theme.of(context).textTheme.titleLarge?.copyWith(
        fontSize: outlined
            ? 18
            : compact
            ? 20
            : (emphasis ? 32 : 20),
        fontWeight: outlined ? FontWeight.w600 : null,
        color: emphasis ? AquaColors.brandStrong : AquaColors.ink,
      );
  @override
  Widget build(BuildContext context) => Card(
    color: emphasis ? AquaColors.brandSoft : null,
    elevation: outlined ? 0 : null,
    margin: outlined ? EdgeInsets.zero : null,
    shape: outlined
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: AquaColors.line),
          )
        : compact
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AquaColors.line, width: 1.25),
          )
        : null,
    child: Padding(
      padding: EdgeInsets.all(
        outlined
            ? 11
            : compact
            ? 12
            : 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (outlined)
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                height: 1.35,
                color: AquaColors.muted,
              ),
            )
          else if (compact)
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    MediaQuery.textScalerOf(context).scale(11) * 1.35 * 2,
              ),
              child: Text(
                label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .35,
                  color: AquaColors.muted,
                ),
              ),
            )
          else
            Eyebrow(label),
          SizedBox(height: compact ? 4 : 7),
          if (secondaryValue == null)
            Text(value, style: _valueStyle(context))
          else
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: value),
                  if (secondaryValue != null) ...[
                    const TextSpan(text: ' | '),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.bottom,
                      child: Text(
                        secondaryValue!,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: outlined ? 11 : 12,
                          height: 1.35,
                          color: emphasis
                              ? AquaColors.brandStrong
                              : AquaColors.muted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              style: _valueStyle(context),
            ),
          if (detail != null) ...[
            SizedBox(height: compact ? 4 : 5),
            Text(
              detail!,
              style: outlined
                  ? const TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: AquaColors.muted,
                    )
                  : compact
                  ? const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: AquaColors.muted,
                    )
                  : Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(
    this.title, {
    super.key,
    this.action,
    this.icon,
    this.topPadding = 24,
  });
  final String title;
  final Widget? action;
  final IconData? icon;
  final double topPadding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(2, topPadding, 2, 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (icon != null) ...[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AquaColors.brandSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AquaColors.brand),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        if (action != null) Flexible(child: action!),
      ],
    ),
  );
}

class AttentionCard extends StatelessWidget {
  const AttentionCard({
    super.key,
    required this.title,
    required this.detail,
    this.onTap,
  });
  final String title, detail;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: AquaColors.warningSoft,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AquaColors.warning),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AquaColors.ink,
                    ),
                  ),
                  Text(detail, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.detail,
    this.action,
  });
  final String title, detail;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.water_drop_outlined,
            size: 42,
            color: AquaColors.brand,
          ),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}
