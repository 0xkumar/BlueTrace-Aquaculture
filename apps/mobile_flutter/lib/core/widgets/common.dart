import 'package:flutter/material.dart';
import '../../app/theme.dart';
import 'page_navigation.dart';

class AquaPage extends StatelessWidget {
  const AquaPage({
    super.key,
    required this.title,
    this.eyebrow,
    this.actions = const [],
    required this.child,
    this.bottomNavigationBar,
    this.floatingActionButton,
  });
  final String title;
  final String? eyebrow;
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
          Text(title, style: Theme.of(context).textTheme.headlineMedium),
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
      fontSize: 11,
      fontWeight: FontWeight.w800,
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
              fontSize: 11,
              fontWeight: FontWeight.w800,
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
    this.detail,
    this.emphasis = false,
  });
  final String label, value;
  final String? detail;
  final bool emphasis;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(label),
          const SizedBox(height: 7),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontSize: emphasis ? 27 : 21),
          ),
          if (detail != null) ...[
            const SizedBox(height: 5),
            Text(detail!, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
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
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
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
                      fontWeight: FontWeight.w800,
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
