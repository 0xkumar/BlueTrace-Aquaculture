import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/nursery_shifting_repository.dart';

/// One transfer tells the same story from either pond's history.
class PondNurseryHistoryCards extends StatelessWidget {
  const PondNurseryHistoryCards({
    super.key,
    required this.pondId,
    required this.records,
  });
  final String pondId;
  final List<NurseryTransfer> records;

  @override
  Widget build(BuildContext context) {
    final sorted = [...records]
      ..sort((a, b) {
        final order = b.shiftDate.compareTo(a.shiftDate);
        return order != 0 ? order : b.createdAt.compareTo(a.createdAt);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final transfer in sorted)
          _TransferCard(transfer: transfer, pondId: pondId),
      ],
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.transfer, required this.pondId});
  final NurseryTransfer transfer;
  final String pondId;
  @override
  Widget build(BuildContext context) {
    final incoming = transfer.isIncomingFor(pondId);
    return Container(
      key: ValueKey('nursery-history-transfer-${transfer.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AquaColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            incoming ? 'Received from nursery' : 'Shifted to another pond',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AquaColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${DateFormat('d MMM yyyy').format(transfer.shiftDate)}  ·  ${transfer.docOnShiftDate == null ? 'DOC —' : 'DOC ${transfer.docOnShiftDate}'}',
            style: const TextStyle(fontSize: 12, color: AquaColors.muted),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _PondEndpoint(
                  name: transfer.sourcePondName,
                  label: incoming ? 'Source pond' : 'Source · This pond',
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: AquaColors.brand,
                  size: 22,
                ),
              ),
              Expanded(
                child: _PondEndpoint(
                  name: transfer.destinationPondName,
                  label: incoming
                      ? 'Destination · This pond'
                      : 'Destination pond',
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          _TransferValue(
            'PL shifted',
            NumberFormat.decimalPattern('en_IN').format(transfer.plShifted),
            strong: true,
          ),
          _TransferValue(
            'PL weight shifted',
            transfer.shiftedWeightKg == null
                ? '—'
                : '${_number(transfer.shiftedWeightKg!)} kg',
          ),
          if (transfer.shrimpSizeValue != null)
            _TransferValue(
              'Shrimp size',
              '${_number(transfer.shrimpSizeValue!)} ${transfer.shrimpSizeUnit == 'g' ? 'g / shrimp' : 'shrimp/kg'}',
            ),
          _TransferValue(
            incoming ? 'Feed carried in' : 'Feed carried out',
            '${_number(transfer.inheritedFeedKg)} kg',
          ),
          if (transfer.costCarriedRupees != null)
            _TransferValue(
              incoming ? 'Cost carried in' : 'Cost carried out',
              NumberFormat.currency(
                locale: 'en_IN',
                symbol: '₹',
                decimalDigits: 2,
              ).format(transfer.costCarriedRupees),
              strong: true,
            ),
        ],
      ),
    );
  }
}

class _PondEndpoint extends StatelessWidget {
  const _PondEndpoint({required this.name, required this.label});
  final String name, label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 10, color: AquaColors.muted),
      ),
      const SizedBox(height: 4),
      Text(
        name,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AquaColors.ink,
        ),
      ),
    ],
  );
}

class _TransferValue extends StatelessWidget {
  const _TransferValue(this.label, this.value, {this.strong = false});
  final String label, value;
  final bool strong;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: strong ? AquaColors.ink : AquaColors.muted,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 4,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              color: AquaColors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

String _number(num value) => NumberFormat('#,##0.####', 'en_IN').format(value);
