import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/domain/smart_water_report.dart';

/// A review of the current water entries. Saving remains the caller's job.
class SmartWaterReportScreen extends StatelessWidget {
  const SmartWaterReportScreen({
    super.key,
    required this.report,
    this.canSave = false,
  });

  final SmartWaterReport report;
  final bool canSave;

  Future<void> _copyReport(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: report.toPlainText()));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Report copied, including sources.')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not copy the report. Try again.')),
      );
    }
  }

  Future<void> _openSource(
    BuildContext context,
    WaterReportSource source,
  ) async {
    try {
      final uri = Uri.parse(source.url);
      if ((uri.scheme == 'https' || uri.scheme == 'http') &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // Keep the report available if the device cannot open a browser.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Could not open this source. Copy the report for its link.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final input = report.input;
    final theme = Theme.of(context).textTheme;
    final measured = report.parameters.where((p) => p.value != null).length;
    final assessed = report.parameters
        .where((p) => p.value != null && p.risk != WaterRisk.unknown)
        .length;
    final horizontal = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Water report'),
        actions: [
          IconButton(
            key: const ValueKey('smart-report-copy'),
            tooltip: 'Copy complete report',
            onPressed: () => _copyReport(context),
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              key: const ValueKey('smart-report-scroll'),
              padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 24),
              children: [
                Text('Smart pond report', style: theme.headlineLarge),
                const SizedBox(height: 8),
                Text(
                  canSave
                      ? 'Preview based on your current entries. The water record '
                            'is saved only when you tap Save water record.'
                      : 'Preview based on your current entries. These entries are '
                            'not saved. Complete the required lab readings, pond '
                            'area and water depth to save.',
                  style: theme.bodyMedium,
                ),
                const SizedBox(height: 20),
                _ReportCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(input.pondName, style: theme.titleLarge),
                      const SizedBox(height: 6),
                      Text(
                        '${_speciesLabel(input.species)}'
                        ' · DOC ${input.daysOfCulture}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reading date: ${DateFormat('d MMM yyyy').format(input.reportDate)}',
                      ),
                      if (input.pondAreaAcres != null ||
                          input.waterDepthFeet != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (input.pondAreaAcres != null)
                              'Area ${_formatValue(input.pondAreaAcres!)} acres',
                            if (input.waterDepthFeet != null)
                              'Depth ${_formatValue(input.waterDepthFeet!)} ft',
                          ].join(' · '),
                        ),
                      ],
                      if (input.readings.keys.any(
                        (key) => key.contains('ammonia'),
                      )) ...[
                        const SizedBox(height: 8),
                        Text(switch (input.ammoniaBasis) {
                          AmmoniaBasis.unknown =>
                            'Ammonia test basis: not confirmed',
                          AmmoniaBasis.nitrogen =>
                            'Ammonia test basis: mg/L as nitrogen (N)',
                          AmmoniaBasis.compound =>
                            'Ammonia test basis: mg/L as NH₃ / NH₄⁺',
                        }),
                      ],
                      if (input.readings.containsKey('nitrites')) ...[
                        const SizedBox(height: 4),
                        Text(switch (input.nitriteBasis) {
                          NitriteBasis.unknown =>
                            'Nitrite test basis: not confirmed',
                          NitriteBasis.nitrogen =>
                            'Nitrite test basis: mg/L as nitrogen (NO₂–N)',
                          NitriteBasis.ion =>
                            'Nitrite test basis: mg/L as nitrite ion (NO₂)',
                        }),
                      ],
                      const SizedBox(height: 16),
                      _RiskBadge(risk: report.risk),
                      const SizedBox(height: 12),
                      Text(report.summary, style: theme.bodyLarge),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'What this report can assess'),
                const SizedBox(height: 12),
                _ReportCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$measured readings supplied · $assessed assessed',
                        style: theme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'A reading within a reference range does not establish '
                        'that the pond is safe. Missing measurements and changing '
                        'pond conditions can change the advice.',
                      ),
                      if (report.missingInformation.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Measurements and context to add',
                          style: theme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        _BulletList(items: report.missingInformation),
                      ],
                    ],
                  ),
                ),
                if (report.nextSteps.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const _SectionTitle(title: 'Your next steps'),
                  const SizedBox(height: 12),
                  _ReportCard(child: _BulletList(items: report.nextSteps)),
                ],
                const SizedBox(height: 24),
                _SectionTitle(
                  title: 'Priority findings (${report.findings.length})',
                ),
                const SizedBox(height: 12),
                if (report.findings.isEmpty)
                  const _ReportCard(
                    child: Text(
                      'No specific issue was identified from these entries. '
                      'Review missing measurements and continue routine monitoring.',
                    ),
                  ),
                for (final finding in report.findings) ...[
                  _FindingCard(
                    finding: finding,
                    sources: report.sources,
                    openSource: (source) => _openSource(context, source),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 12),
                _ReportCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    key: const ValueKey('smart-report-parameters'),
                    title: const Text('All parameter checks'),
                    subtitle: Text(
                      '${report.parameters.length} parameters checked',
                    ),
                    tilePadding: const EdgeInsets.all(16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    children: [
                      for (
                        var index = 0;
                        index < report.parameters.length;
                        index++
                      ) ...[
                        if (index > 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Divider(height: 1),
                          ),
                        _ParameterCheck(parameter: report.parameters[index]),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ReportCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    key: const ValueKey('smart-report-sources'),
                    title: const Text('Sources and report details'),
                    subtitle: const Text(
                      'Review the evidence behind the guidance',
                    ),
                    tilePadding: const EdgeInsets.all(16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    children: [
                      for (final source in report.sources)
                        _SourceLink(
                          source: source,
                          onPressed: () => _openSource(context, source),
                        ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Report version ${report.version}\n'
                          'Generated ${DateFormat('d MMM yyyy, HH:mm').format(report.generatedAt.toLocal())}\n'
                          'Guidance uses the supplied measurements and published '
                          'references. Confirm field conditions before a treatment.',
                          style: theme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (canSave) ...[
                    FilledButton(
                      key: const ValueKey('smart-report-save'),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text(
                        'Save water record',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton(
                    key: const ValueKey('smart-report-back'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text(
                      'Back to readings',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({
    required this.finding,
    required this.sources,
    required this.openSource,
  });

  final WaterFinding finding;
  final List<WaterReportSource> sources;
  final ValueChanged<WaterReportSource> openSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final references = sources
        .where((source) => finding.sourceIds.contains(source.id))
        .toList();
    return _ReportCard(
      key: ValueKey('smart-report-finding-${finding.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RiskBadge(risk: finding.risk),
          const SizedBox(height: 12),
          Text(finding.title, style: theme.titleMedium),
          if (finding.evidence.isNotEmpty) ...[
            const SizedBox(height: 12),
            _BulletList(items: finding.evidence),
          ],
          const SizedBox(height: 16),
          Text('Impact on shrimp', style: theme.titleSmall),
          const SizedBox(height: 6),
          Text(finding.impact),
          if (finding.actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('What to do', style: theme.titleSmall),
            const SizedBox(height: 6),
            _BulletList(items: finding.actions),
          ],
          if (finding.avoid.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AquaColors.warningSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Avoid for this pond',
                    style: theme.titleSmall?.copyWith(
                      color: AquaColors.warning,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _BulletList(items: finding.avoid, color: AquaColors.warning),
                ],
              ),
            ),
          ],
          if (references.isNotEmpty) ...[
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text('Evidence sources (${references.length})'),
              children: [
                for (final source in references)
                  _SourceLink(
                    source: source,
                    onPressed: () => openSource(source),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ParameterCheck extends StatelessWidget {
  const _ParameterCheck({required this.parameter});

  final WaterParameterAssessment parameter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(parameter.label, style: theme.titleMedium),
          const SizedBox(height: 6),
          Text(
            parameter.value == null
                ? 'Not supplied'
                : '${_formatValue(parameter.value!)} ${parameter.unit}'.trim(),
            style: theme.titleLarge,
          ),
          const SizedBox(height: 8),
          _RiskBadge(risk: parameter.risk),
          const SizedBox(height: 8),
          Text(parameter.interpretation),
          if (parameter.reference.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Reference: ${parameter.reference}', style: theme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.source, required this.onPressed});

  final WaterReportSource source;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      minimumSize: const Size(48, 48),
      alignment: Alignment.centerLeft,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.open_in_new_rounded, size: 18),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${source.title}\n${Uri.tryParse(source.url)?.host ?? source.url}',
          ),
        ),
      ],
    ),
  );
}

class _RiskBadge extends StatelessWidget {
  const _RiskBadge({required this.risk});

  final WaterRisk risk;

  @override
  Widget build(BuildContext context) {
    final (label, icon, foreground, background) = switch (risk) {
      WaterRisk.urgent => (
        'Urgent attention',
        Icons.error_outline_rounded,
        AquaColors.danger,
        AquaColors.dangerSoft,
      ),
      WaterRisk.action => (
        'Action needed',
        Icons.warning_amber_rounded,
        AquaColors.warning,
        AquaColors.warningSoft,
      ),
      WaterRisk.watch => (
        'Monitor closely',
        Icons.visibility_outlined,
        AquaColors.warning,
        AquaColors.warningSoft,
      ),
      WaterRisk.reference => (
        'Within reference',
        Icons.check_circle_outline_rounded,
        AquaColors.success,
        AquaColors.successSoft,
      ),
      WaterRisk.unknown => (
        'Not fully assessed',
        Icons.info_outline_rounded,
        AquaColors.muted,
        AquaColors.surfaceLow,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: foreground),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class _BulletList extends StatelessWidget {
  const _BulletList({required this.items, this.color});

  final List<String> items;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var index = 0; index < items.length; index++)
        Padding(
          padding: EdgeInsets.only(bottom: index == items.length - 1 ? 0 : 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('•  ', style: TextStyle(color: color)),
              Expanded(
                child: Text(items[index], style: TextStyle(color: color)),
              ),
            ],
          ),
        ),
    ],
  );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) =>
      Text(title, style: Theme.of(context).textTheme.titleLarge);
}

String _formatValue(double value) {
  if (value == 0) return '0';
  final formatted = value.toString();
  return formatted.endsWith('.0')
      ? formatted.substring(0, formatted.length - 2)
      : formatted;
}

String _speciesLabel(String species) => switch (species.toLowerCase()) {
  'vannamei' => 'Vannamei shrimp',
  'tiger' => 'Monodon (Tiger shrimp)',
  _ => species,
};
