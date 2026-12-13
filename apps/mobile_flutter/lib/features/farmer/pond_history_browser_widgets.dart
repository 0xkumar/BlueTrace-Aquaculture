import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';

const historySecondaryInk = Color(0xFF344E54);

PreferredSizeWidget pondHistoryBrowserAppBar(
  BuildContext context,
  String title,
) => AppBar(
  leading: pageBackButton(context),
  titleSpacing: 0,
  title: Text(
    title,
    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
  ),
);

class HistoryStatusBadge extends StatelessWidget {
  const HistoryStatusBadge({
    super.key,
    required this.label,
    required this.running,
  });
  final String label;
  final bool running;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(
      color: running ? AquaColors.successSoft : AquaColors.surfaceHigh,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Icon(
            running ? Icons.circle : Icons.check_rounded,
            size: running ? 6 : 12,
            color: running ? AquaColors.success : historySecondaryInk,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w400,
            color: running ? AquaColors.success : historySecondaryInk,
          ),
        ),
      ],
    ),
  );
}

class HistoryFilterBar extends StatelessWidget {
  const HistoryFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });
  final List<({String value, String label, int count})> options;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 7,
    runSpacing: 6,
    children: [
      for (final option in options)
        ChoiceChip(
          key: ValueKey('history-filter-${option.value}'),
          selected: selected == option.value,
          showCheckmark: false,
          label: Text('${option.label} · ${option.count}'),
          labelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: selected == option.value
                ? AquaColors.brand
                : historySecondaryInk,
          ),
          selectedColor: AquaColors.brandSoft,
          backgroundColor: Colors.white,
          side: BorderSide(
            color: selected == option.value
                ? AquaColors.brand
                : AquaColors.line,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          padding: EdgeInsets.zero,
          onSelected: (_) => onChanged(option.value),
        ),
    ],
  );
}
