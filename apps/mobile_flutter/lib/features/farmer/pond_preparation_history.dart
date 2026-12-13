import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/pond_preparation_provider.dart';
import '../../core/domain/store_pl_purchase.dart' show storePlToday;
import '../../core/domain/pond_preparation.dart';
import 'quick_input_screen.dart';

enum PondHistoryPhase {
  all('All records'),
  preparation('Preparation'),
  during('During cycle');

  const PondHistoryPhase(this.label);
  final String label;
}

class PondHistoryPhaseControls extends StatelessWidget {
  const PondHistoryPhaseControls({
    super.key,
    required this.selected,
    required this.onChanged,
  });
  final PondHistoryPhase selected;
  final ValueChanged<PondHistoryPhase> onChanged;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
    child: Row(
      children: [
        for (final phase in PondHistoryPhase.values) ...[
          if (phase != PondHistoryPhase.all) const SizedBox(width: 8),
          OutlinedButton(
            key: ValueKey('pond-history-phase-${phase.name}'),
            onPressed: () => onChanged(phase),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: selected == phase
                  ? AquaColors.brandSoft
                  : Colors.white,
              foregroundColor: selected == phase
                  ? AquaColors.brand
                  : AquaColors.muted,
              side: const BorderSide(color: AquaColors.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(fontSize: 12),
            ),
            child: Text(phase.label),
          ),
        ],
      ],
    ),
  );
}

class PondPreparationHistory extends ConsumerWidget {
  const PondPreparationHistory({
    super.key,
    required this.pondId,
    required this.phase,
    this.cycleId,
  });
  final String pondId;
  final String? cycleId;
  final PondHistoryPhase phase;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    QuickInputKind kind,
    DateTime day,
    Map<String, dynamic> row,
    String? cropId,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuickInputScreen(
          kind: kind,
          initialPondId: pondId,
          initialDate: day,
          initialCycleId: cropId,
          initialRecordId: row['id'] as String?,
          returnAfterSave: true,
        ),
      ),
    );
    ref.invalidate(pondPreparationHistoryProvider(pondId));
    ref.invalidate(pondCurrentRecordHistoryProvider(pondId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = cycleId != null
        ? pondCycleRecordHistoryProvider((pondId: pondId, cropId: cycleId!))
        : phase == PondHistoryPhase.during
        ? pondCurrentRecordHistoryProvider(pondId)
        : pondPreparationHistoryProvider(pondId);
    final result = ref.watch(provider);
    return result.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error is FormatException
                    ? error.message
                    : 'Preparation history could not be loaded. Apply the latest database update and retry.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (data) {
        final stocking = DateTime.tryParse(
          data['stocking_date'] as String? ??
              (data['cycle'] as Map?)?['stocking_date'] as String? ??
              '',
        );
        final records =
            <
              ({
                DateTime day,
                String title,
                String detail,
                double? amount,
                QuickInputKind kind,
                Map<String, dynamic> row,
              })
            >[];
        void collect(
          String key,
          QuickInputKind kind,
          String dateKey,
          String Function(Map<String, dynamic>) title,
          String Function(Map<String, dynamic>) detail, {
          String? money,
        }) {
          for (final raw in data[key] as List? ?? const []) {
            final row = Map<String, dynamic>.from(raw as Map);
            final day = DateTime.tryParse(row[dateKey]?.toString() ?? '');
            if (day == null) continue;
            final prep = isPondPreparationDate(day, stocking);
            if (phase == PondHistoryPhase.preparation && !prep ||
                phase == PondHistoryPhase.during && prep) {
              continue;
            }
            records.add((
              day: day,
              title: title(row),
              detail: detail(row),
              amount: money == null ? null : (row[money] as num?)?.toDouble(),
              kind: kind,
              row: row,
            ));
          }
        }

        String quantity(Object? value) => value is num
            ? NumberFormat('#,##,##0.###', 'en_IN').format(value)
            : '—';
        collect(
          'applications',
          QuickInputKind.treatment,
          'treatment_date',
          (r) => r['display_name_snapshot'] as String? ?? 'Treatment',
          (r) =>
              '${quantity(r['quantity'])} ${r['unit'] ?? ''} · ${r['category_snapshot'] ?? 'Treatment'}',
          money: 'amount',
        );
        collect(
          'expenses',
          QuickInputKind.expenses,
          'expense_date',
          (r) =>
              r['daily_input_type'] as String? ??
              r['category'] as String? ??
              'Expense',
          (r) => r['description'] as String? ?? 'Expense',
          money: 'amount',
        );
        collect(
          'water_reports',
          QuickInputKind.water,
          'report_date',
          (_) => 'Water report',
          (r) =>
              'pH ${quantity(r['ph'])} · Salinity ${quantity(r['salinity'])}',
        );
        collect(
          'microbiology_reports',
          QuickInputKind.vibrio,
          'report_date',
          (_) => 'Microbiology report',
          (r) => '${quantity(r['total_vibrio_count'])} total colonies',
        );
        if (phase == PondHistoryPhase.during) {
          collect(
            'trays',
            QuickInputKind.tray,
            'feeding_date',
            (_) => 'Feeding Tray',
            (r) => r['notes'] as String? ?? 'Tray observation',
          );
          collect(
            'feeds',
            QuickInputKind.feed,
            'feed_date',
            (_) => 'Feed',
            (r) =>
                '${quantity(r['quantity_kg'])} kg · ${r['session_label'] ?? 'Feeding'}',
            money: 'cost_snapshot',
          );
          collect(
            'counts',
            QuickInputKind.sampling,
            'sample_date',
            (_) => 'Sampling',
            (r) => '${quantity(r['count_value'])} count/kg',
          );
          collect(
            'harvests',
            QuickInputKind.harvest,
            'harvest_date',
            (_) => 'Harvest',
            (r) => '${quantity(r['weight_kg'])} kg',
            money: 'total_price',
          );
        }
        records.sort((a, b) => b.day.compareTo(a.day));
        final canEdit = data['can_write_records'] == true;
        final cropId = data['current_crop_id'] as String?;
        final financial =
            data['can_view_financials'] == true ||
            data.containsKey('preparation_cost_rupees') &&
                data['preparation_cost_rupees'] != null;
        final total = records.fold<double>(
          0,
          (sum, r) => sum + (r.amount ?? 0),
        );
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(provider);
            await ref.read(provider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
            children: [
              if (phase != PondHistoryPhase.during) ...[
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Preparation cost recorded',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      !financial || records.isEmpty
                          ? '—'
                          : '₹${NumberFormat('#,##,##0.##', 'en_IN').format(total)}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  stocking == null
                      ? 'Included in the next cycle when stocking is recorded.'
                      : 'Included in this cycle’s costs.',
                  style: const TextStyle(fontSize: 11, color: AquaColors.muted),
                ),
                const SizedBox(height: 18),
              ],
              if (records.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Text(
                    phase == PondHistoryPhase.during
                        ? 'No records during the cycle yet.'
                        : 'No preparation records yet.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AquaColors.muted),
                  ),
                ),
              for (final (index, record) in records.indexed) ...[
                if (index == 0 || records[index - 1].day != record.day) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 6),
                    child: Text(
                      DateFormat('dd MMMM yyyy').format(record.day),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AquaColors.muted,
                      ),
                    ),
                  ),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AquaColors.line)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              record.title,
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              record.detail,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AquaColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (record.amount != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          '₹${NumberFormat('#,##,##0.##', 'en_IN').format(record.amount)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                      if (canEdit &&
                          record.row['source'] != 'DEAL_FINALIZATION' &&
                          (record.kind != QuickInputKind.expenses ||
                              record.row['daily_input_type'] != null))
                        IconButton(
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          tooltip: 'Edit ${record.title}',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _edit(
                            context,
                            ref,
                            record.kind,
                            record.day,
                            record.row,
                            cropId,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (canEdit && phase != PondHistoryPhase.during) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton(
                      onPressed: () => _edit(
                        context,
                        ref,
                        QuickInputKind.treatment,
                        storePlToday(),
                        {},
                        cropId,
                      ),
                      child: const Text('Add Treatment'),
                    ),
                    OutlinedButton(
                      onPressed: () => _edit(
                        context,
                        ref,
                        QuickInputKind.expenses,
                        storePlToday(),
                        {},
                        cropId,
                      ),
                      child: const Text('Add Expense'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
