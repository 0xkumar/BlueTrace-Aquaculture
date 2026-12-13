import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/quick_input_repository.dart';
import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/common.dart';
import 'compact_record_controls.dart';
import 'pond_history_browser_widgets.dart';

class PondCyclesScreen extends ConsumerStatefulWidget {
  const PondCyclesScreen({super.key, required this.pondId});
  final String pondId;
  @override
  ConsumerState<PondCyclesScreen> createState() => _PondCyclesScreenState();
}

class _PondCyclesScreenState extends ConsumerState<PondCyclesScreen> {
  int? _year;

  @override
  Widget build(BuildContext context) {
    final cycles = ref.watch(pondCyclesProvider(widget.pondId));
    final name =
        ref
            .watch(quickPondsProvider)
            .asData
            ?.value
            .where((pond) => pond.id == widget.pondId)
            .firstOrNull
            ?.name ??
        'This pond';
    return Scaffold(
      backgroundColor: AquaColors.background,
      appBar: pondHistoryBrowserAppBar(context, 'Pond Cycles'),
      body: SafeArea(
        child: cycles.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: EmptyState(
              title: 'Pond cycles unavailable',
              detail: error is FormatException
                  ? error.message
                  : 'Check your connection and try again.',
              action: FilledButton(
                onPressed: () =>
                    ref.invalidate(pondCyclesProvider(widget.pondId)),
                child: const Text('Retry'),
              ),
            ),
          ),
          data: (rows) {
            final numbers = yearlyPondCycleNumbers(rows);
            final years =
                rows.map((cycle) => cycle.stockingDate.year).toSet().toList()
                  ..sort((a, b) => b.compareTo(a));
            final selected = years.contains(_year) ? _year : null;
            final visible =
                rows
                    .where(
                      (cycle) =>
                          selected == null ||
                          cycle.stockingDate.year == selected,
                    )
                    .toList()
                  ..sort((a, b) {
                    final date = b.stockingDate.compareTo(a.stockingDate);
                    return date != 0
                        ? date
                        : numbers[b.id]!.compareTo(numbers[a.id]!);
                  });
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(pondCyclesProvider(widget.pondId));
                await ref.read(pondCyclesProvider(widget.pondId).future);
              },
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                itemCount: visible.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w500,
                                  color: AquaColors.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                'Total cycles: ${rows.length}',
                                key: const ValueKey('pond-cycle-total'),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: historySecondaryInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (rows.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          AquaDropdownButton<int?>(
                            key: ValueKey('pond-cycle-year-$selected'),
                            value: selected,
                            menuMinWidth: 160,
                            style: CompactRecordControls.value.copyWith(
                              fontSize: 14,
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('All years'),
                              ),
                              for (final year in years)
                                DropdownMenuItem(
                                  value: year,
                                  child: Text('$year'),
                                ),
                            ],
                            onChanged: (year) => setState(() => _year = year),
                          ),
                        ],
                        if (rows.isEmpty)
                          const EmptyState(
                            title: 'No cycles yet',
                            detail:
                                'Cycles will appear here after this pond is stocked.',
                          ),
                      ],
                    );
                  }
                  final i = index - 1;
                  final cycle = visible[i];
                  return _CycleTimelineEntry(
                    pondId: widget.pondId,
                    cycle: cycle,
                    number: numbers[cycle.id]!,
                    showYear:
                        i == 0 ||
                        visible[i - 1].stockingDate.year !=
                            cycle.stockingDate.year,
                    last: i == visible.length - 1,
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CycleTimelineEntry extends StatelessWidget {
  const _CycleTimelineEntry({
    required this.pondId,
    required this.cycle,
    required this.number,
    required this.showYear,
    required this.last,
  });
  final String pondId;
  final PondCycle cycle;
  final int number;
  final bool showYear, last;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showYear)
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 10),
          child: Row(
            children: [
              const SizedBox(
                width: 20,
                child: Icon(
                  Icons.calendar_month_outlined,
                  size: 18,
                  color: AquaColors.brand,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${cycle.stockingDate.year}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: historySecondaryInk,
                ),
              ),
            ],
          ),
        ),
      Stack(
        children: [
          Positioned(
            left: 9,
            top: 0,
            bottom: last ? null : 0,
            height: last ? 22 : null,
            child: Container(width: 1, color: AquaColors.line),
          ),
          Positioned(
            left: 0,
            top: 12,
            child: ExcludeSemantics(
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cycle.isRunning ? AquaColors.brandSoft : Colors.white,
                  border: Border.all(
                    color: cycle.isRunning ? AquaColors.brand : AquaColors.line,
                  ),
                ),
                child: Icon(
                  cycle.isRunning
                      ? Icons.schedule_rounded
                      : Icons.check_rounded,
                  size: 12,
                  color: cycle.isRunning
                      ? AquaColors.brand
                      : historySecondaryInk,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 30, bottom: 13),
            child: PondCycleCard(pondId: pondId, cycle: cycle, number: number),
          ),
        ],
      ),
    ],
  );
}

class PondCycleCard extends StatelessWidget {
  const PondCycleCard({
    super.key,
    required this.pondId,
    required this.cycle,
    required this.number,
    this.showHarvestDate = true,
  });
  final String pondId;
  final PondCycle cycle;
  final int number;
  final bool showHarvestDate;

  @override
  Widget build(BuildContext context) {
    final date = DateFormat('d MMM yyyy');
    return Material(
      key: ValueKey('pond-cycle-${cycle.id}'),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AquaColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/farmer/pond/$pondId/cycles/${cycle.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Cycle $number',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AquaColors.ink,
                      ),
                    ),
                    HistoryStatusBadge(
                      label: cycle.isRunning ? 'Running' : 'Closed',
                      running: cycle.isRunning,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wideText =
                      MediaQuery.textScalerOf(context).scale(1) > 1.25;
                  final width = wideText || !showHarvestDate
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 10) / 2;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: width,
                        child: _DateLabel(
                          'Start date',
                          date.format(cycle.stockingDate),
                        ),
                      ),
                      if (showHarvestDate)
                        SizedBox(
                          width: width,
                          child: _DateLabel(
                            'Harvest date',
                            cycle.harvestDate == null
                                ? (cycle.isRunning
                                      ? 'Not harvested'
                                      : 'Not recorded')
                                : date.format(cycle.harvestDate!),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const Divider(height: 22, color: AquaColors.line),
              Wrap(
                spacing: 10,
                runSpacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Stocked: '),
                        TextSpan(
                          text:
                              '${NumberFormat.decimalPattern('en_IN').format(cycle.totalSeed)} PL',
                          style: const TextStyle(fontWeight: FontWeight.w400),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: historySecondaryInk,
                    ),
                  ),
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View cycle',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: AquaColors.brand,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: AquaColors.brand,
                      ),
                    ],
                  ),
                ],
              ),
              if (cycle.batchMonth != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${DateFormat('MMMM yyyy').format(cycle.batchMonth!)} batch',
                    style: const TextStyle(
                      fontSize: 12,
                      color: historySecondaryInk,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateLabel extends StatelessWidget {
  const _DateLabel(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: historySecondaryInk),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: AquaColors.ink,
        ),
      ),
    ],
  );
}
