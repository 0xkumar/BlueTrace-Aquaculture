import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/widgets/aqua_dropdown.dart';

/// Presentation scoped to the approved shared-pond layout.
abstract final class SharedPondDesign {
  static const secondary = AquaColors.muted;
  static const tonal = Color(0xFFEDF5F6);
  static const body = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: secondary,
  );
  static const value = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: AquaColors.ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const small = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 12,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: secondary,
  );
  static const section = TextStyle(
    fontFamily: 'Noto Sans',
    fontSize: 17,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: AquaColors.ink,
  );

  static String number(num? value, {int decimals = 1}) =>
      value == null || !value.isFinite
      ? '—'
      : (NumberFormat.decimalPattern('en_IN')
              ..minimumFractionDigits = 0
              ..maximumFractionDigits = decimals)
            .format(value);

  static String date(Object? value) {
    final parsed = value is DateTime
        ? value
        : DateTime.tryParse(value?.toString() ?? '');
    return parsed == null
        ? 'Not recorded'
        : DateFormat('dd MMM yyyy').format(parsed);
  }
}

class SharedPondCard extends StatelessWidget {
  const SharedPondCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class SharedPondIdentity extends StatelessWidget {
  const SharedPondIdentity({super.key, required this.pond, required this.code});
  final PondSummary pond;
  final String code;

  @override
  Widget build(BuildContext context) {
    final area = pond.areaSquareMeters;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AquaColors.brand,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Stack(
              children: [
                const Positioned(
                  right: -32,
                  top: 35,
                  width: 180,
                  height: 145,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: CustomPaint(painter: _PondWaterPainter()),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'SHARED CYCLE',
                              style: SharedPondDesign.small.copyWith(
                                color: const Color(0xFFD1E8ED),
                                fontSize: 10,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AquaColors.successSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.check,
                                  size: 12,
                                  color: Color(0xFF075636),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Running',
                                  style: SharedPondDesign.small.copyWith(
                                    fontSize: 11,
                                    color: const Color(0xFF075636),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Text(
                        pond.name,
                        style: SharedPondDesign.value.copyWith(
                          fontSize: 29,
                          height: 1.25,
                          letterSpacing: -.75,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${pond.species == Species.tiger ? 'Tiger' : 'Vannamei'}${area == null ? '' : ' · ${(area / 4046.8564224).toStringAsFixed(2)} acre'}',
                        style: SharedPondDesign.body.copyWith(
                          fontSize: 13,
                          color: const Color(0xFFD9EDF1),
                        ),
                      ),
                      const SizedBox(height: 13),
                      const Divider(height: 1, color: Color(0x33FFFFFF)),
                      const SizedBox(height: 11),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.calendar_today_outlined,
                                size: 15,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'DOC ${pond.doc}',
                                style: SharedPondDesign.small.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Cycle ID $code',
                            style: SharedPondDesign.small.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.visibility_outlined,
                  size: 14,
                  color: SharedPondDesign.secondary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'View only · Shared by pond owner',
                    style: SharedPondDesign.small.copyWith(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PondWaterPainter extends CustomPainter {
  const _PondWaterPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x21B7E4E8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var line = 0; line < 5; line++) {
      final y = 26.0 + line * 21;
      final path = Path()..moveTo(-10, y);
      for (var x = -10.0; x < size.width; x += 80) {
        path.cubicTo(x + 25, y - 23, x + 55, y + 23, x + 80, y);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PondWaterPainter oldDelegate) => false;
}

class SharedPondTabs extends StatelessWidget {
  const SharedPondTabs({
    super.key,
    required this.selected,
    required this.onChanged,
  });
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 12 : 20,
      ),
      child: Row(
        children: [
          for (final (index, label) in [
            'Overview',
            'Insights',
            'Records',
          ].indexed)
            Expanded(
              child: Semantics(
                selected: selected == index,
                child: InkWell(
                  key: ValueKey('shared-tab-$index'),
                  onTap: () => onChanged(index),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: selected == index
                              ? AquaColors.brand
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: SharedPondDesign.body.copyWith(
                        color: selected == index
                            ? AquaColors.brand
                            : SharedPondDesign.secondary,
                        fontWeight: selected == index
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class SharedPondTabsHeader extends SliverPersistentHeaderDelegate {
  SharedPondTabsHeader({
    required this.height,
    required this.selected,
    required this.onChanged,
    this.record,
    this.recordCount,
    this.onRecordChanged,
    this.filterHeight = 0,
    this.totalFeedKg,
    this.totalFeedHeight = 0,
  });
  final SharedPondRecord? record;
  final String? recordCount;
  final ValueChanged<SharedPondRecord>? onRecordChanged;
  final double filterHeight;
  final double? totalFeedKg;
  final double totalFeedHeight;
  final double height;
  final int selected;
  final ValueChanged<int> onChanged;

  static double heightFor(BuildContext context) {
    final painter =
        TextPainter(
          text: TextSpan(
            text: 'Overview',
            style: SharedPondDesign.body.copyWith(
              fontWeight: FontWeight.w600,
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(
          maxWidth:
              (MediaQuery.sizeOf(context).width -
                      (MediaQuery.textScalerOf(context).scale(1) > 1.2
                          ? 24
                          : 40)) /
                  3 -
              4,
        );
    final result = painter.height + 22;
    painter.dispose();
    return result < 48 ? 48 : result;
  }

  static double filterHeightFor(
    BuildContext context,
    SharedPondRecord record,
    String? count,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final counter = TextPainter(
      text: TextSpan(text: count ?? '', style: SharedPondDesign.small),
      textScaler: scaler,
      textDirection: direction,
    )..layout();
    final width =
        (MediaQuery.sizeOf(context).width - 40 - counter.width - 14 - 28).clamp(
          40.0,
          double.infinity,
        );
    final label = TextPainter(
      text: TextSpan(
        text: record.label,
        style: SharedPondDesign.value.copyWith(fontSize: 16),
      ),
      textScaler: scaler,
      textDirection: direction,
    )..layout(maxWidth: width);
    final measured = label.height > counter.height
        ? label.height
        : counter.height;
    counter.dispose();
    label.dispose();
    return (measured > 48 ? measured : 48) + 8;
  }

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Material(
    color: AquaColors.background,
    child: Column(
      children: [
        SizedBox(
          height: height - filterHeight - totalFeedHeight,
          child: SharedPondTabs(selected: selected, onChanged: onChanged),
        ),
        if (totalFeedKg != null)
          SizedBox(
            height: totalFeedHeight,
            child: SharedPondTotalFeed(kilograms: totalFeedKg!),
          ),
        if (record != null)
          SizedBox(
            height: filterHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: SharedPondRecordPicker(
                value: record!,
                count: recordCount,
                onChanged: onRecordChanged!,
              ),
            ),
          ),
      ],
    ),
  );
  @override
  bool shouldRebuild(covariant SharedPondTabsHeader oldDelegate) =>
      selected != oldDelegate.selected ||
      height != oldDelegate.height ||
      record != oldDelegate.record ||
      recordCount != oldDelegate.recordCount ||
      totalFeedKg != oldDelegate.totalFeedKg;
}

class SharedPondTotalFeed extends StatelessWidget {
  const SharedPondTotalFeed({super.key, required this.kilograms});
  final double kilograms;

  static TextSpan amount(double kilograms) => TextSpan(
    children: [
      TextSpan(text: SharedPondDesign.number(kilograms, decimals: 2)),
      const TextSpan(text: ' kg', style: SharedPondDesign.small),
    ],
    style: SharedPondDesign.value.copyWith(fontSize: 22, height: 1.3),
  );

  static double heightFor(BuildContext context, double kilograms) {
    final width = (MediaQuery.sizeOf(context).width - 52).clamp(
      40.0,
      double.infinity,
    );
    double measure(InlineSpan text, double maxWidth) {
      final painter = TextPainter(
        text: text,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: maxWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final label = measure(
      TextSpan(
        text: 'Total Feed',
        style: SharedPondDesign.value.copyWith(fontSize: 16),
      ),
      width * .4,
    );
    final value = measure(amount(kilograms), width * .6);
    return ((label > value ? label : value) + 21)
        .clamp(56.0, double.infinity)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AquaColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(
                'Total Feed',
                key: const ValueKey('shared-total-feed'),
                style: SharedPondDesign.value.copyWith(fontSize: 16),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Text.rich(
                amount(kilograms),
                key: const ValueKey('shared-total-feed-amount'),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SharedPondFacts extends StatelessWidget {
  const SharedPondFacts({super.key, required this.rows});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => SharedPondCard(
    child: Column(
      children: [
        for (final (index, row) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(
              border: index == 0
                  ? null
                  : const Border(top: BorderSide(color: Color(0xFFE3EAEA))),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(row.$1, style: SharedPondDesign.body)),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    row.$2,
                    textAlign: TextAlign.right,
                    style: SharedPondDesign.value.copyWith(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class SharedPondMetrics extends StatelessWidget {
  const SharedPondMetrics({
    super.key,
    required this.first,
    required this.second,
  });
  final (String, String, String) first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final cardWidth = (constraints.maxWidth - 12) / 2;
      bool fits((String, String, String) data) {
        final painter = TextPainter(
          text: _Metric.amount(data),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final fits = painter.width <= cardWidth - 28;
        painter.dispose();
        return fits;
      }

      final firstCard = _Metric(
        data: first,
        icon: Icons.monitor_weight_outlined,
      );
      final secondCard = _Metric(data: second, icon: Icons.set_meal_outlined);
      if (!fits(first) || !fits(second)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [firstCard, const SizedBox(height: 12), secondCard],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: firstCard),
            const SizedBox(width: 12),
            Expanded(child: secondCard),
          ],
        ),
      );
    },
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.data, required this.icon});
  final (String, String, String) data;
  final IconData icon;

  static TextSpan amount((String, String, String) data) => TextSpan(
    style: SharedPondDesign.value.copyWith(
      fontSize: 26,
      height: 1.3,
      letterSpacing: -.65,
    ),
    children: [
      TextSpan(text: data.$2),
      if (data.$2 != '—' && data.$3.isNotEmpty)
        TextSpan(text: ' ${data.$3}', style: SharedPondDesign.body),
    ],
  );

  @override
  Widget build(BuildContext context) => SharedPondCard(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AquaColors.brand),
        const SizedBox(height: 6),
        Text(data.$1, style: SharedPondDesign.body.copyWith(fontSize: 13)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(amount(data), maxLines: 1),
        ),
      ],
    ),
  );
}

class SharedPondFeedSummary extends StatelessWidget {
  const SharedPondFeedSummary({
    super.key,
    required this.todayKg,
    required this.totalKg,
  });
  final double todayKg, totalKg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
    decoration: BoxDecoration(
      color: const Color(0xFFEDF6F7),
      border: Border.all(color: const Color(0xFFC6DCE0)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Today’s recorded feed',
                    style: SharedPondDesign.body.copyWith(
                      fontSize: 13,
                      color: const Color(0xFF355D66),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: SharedPondDesign.number(todayKg)),
                        TextSpan(
                          text: ' kg',
                          style: SharedPondDesign.body.copyWith(fontSize: 15),
                        ),
                      ],
                    ),
                    style: SharedPondDesign.value.copyWith(
                      fontSize: 37,
                      height: 1.25,
                      color: AquaColors.brandStrong,
                      letterSpacing: -.8,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFF6FBFC),
                border: Border.all(color: const Color(0xFFC5DEE3)),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                size: 20,
                color: AquaColors.brand,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, color: Color(0xFFCBDFE2)),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              flex: 3,
              child: Text(
                'Total feed used this cycle',
                style: SharedPondDesign.body.copyWith(
                  fontSize: 13,
                  color: const Color(0xFF355D66),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 2,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: SharedPondDesign.number(totalKg)),
                    const TextSpan(text: ' kg', style: SharedPondDesign.small),
                  ],
                ),
                textAlign: TextAlign.right,
                style: SharedPondDesign.value.copyWith(fontSize: 17),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class SharedPondFooter extends StatelessWidget {
  const SharedPondFooter({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      children: [
        const Divider(height: 1, color: AquaColors.line),
        const SizedBox(height: 17),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Shared with  ',
                style: SharedPondDesign.small.copyWith(fontSize: 11),
              ),
              TextSpan(
                text: 'BlueTrace',
                style: SharedPondDesign.small.copyWith(
                  color: AquaColors.brand,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

enum SharedPondRecord {
  feed('Feed'),
  treatments('Treatments'),
  trays('Check trays'),
  sampling('Sampling'),
  water('Water'),
  microbiology('Microbiology'),
  harvests('Harvests');

  const SharedPondRecord(this.label);
  final String label;
}

class SharedPondRecordPicker extends StatelessWidget {
  const SharedPondRecordPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.count,
  });
  final SharedPondRecord value;
  final ValueChanged<SharedPondRecord> onChanged;
  final String? count;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: Theme(
          data: Theme.of(context).copyWith(
            popupMenuTheme: PopupMenuThemeData(
              color: Colors.white,
              surfaceTintColor: Colors.transparent,
              elevation: 4,
              shadowColor: const Color(0x20102427),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AquaColors.line),
              ),
            ),
          ),
          child: AquaDropdownButton<SharedPondRecord>(
            key: const ValueKey('shared-record-type'),
            value: value,
            menuMinWidth: 214,
            menuMaxHeight: 360,
            style: SharedPondDesign.value.copyWith(fontSize: 16),
            selectedItemBuilder: (_) => [
              for (final record in SharedPondRecord.values) Text(record.label),
            ],
            items: [
              for (final record in SharedPondRecord.values)
                DropdownMenuItem(value: record, child: Text(record.label)),
            ],
            onChanged: (record) {
              if (record != null) onChanged(record);
            },
          ),
        ),
      ),
      if (count != null) ...[
        const SizedBox(width: 14),
        Text(
          count!,
          key: const ValueKey('shared-record-count'),
          style: SharedPondDesign.small,
        ),
      ],
    ],
  );
}
