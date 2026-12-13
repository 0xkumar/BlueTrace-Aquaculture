import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';

Future<void> showQuickInput(BuildContext context) async {
  final destination = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AquaColors.background,
    builder: (context) => const QuickInputMenu(),
  );
  if (context.mounted && destination != null) context.push(destination);
}

class QuickInputMenu extends StatelessWidget {
  const QuickInputMenu({super.key});
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .91,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quick Input',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Close Quick Input',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                _section(context, 'Daily', const [
                  ('Feed', Icons.restaurant_rounded, 'feed'),
                  ('Treatment', Icons.medical_services_outlined, 'treatment'),
                  ('Other Expenses', Icons.receipt_long_outlined, 'expenses'),
                  ('Feeding Tray', Icons.grid_view_rounded, 'tray'),
                ]),
                _section(context, 'Cultivation', const [
                  (
                    'Start Cycle',
                    Icons.add_circle_outline_rounded,
                    'start-cycle',
                  ),
                  ('Sampling', Icons.scale_outlined, 'sampling'),
                  ('Close Cycle', Icons.task_alt_rounded, 'close'),
                  ('Store', Icons.inventory_2_outlined, 'inventory'),
                ]),
                _section(context, 'Laboratory Test', const [
                  ('Add Water Report', Icons.science_outlined, 'water'),
                  ('Add Microbiology Report', Icons.biotech_outlined, 'vibrio'),
                ]),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _section(
    BuildContext context,
    String title,
    List<(String, IconData, String)> items,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 12,
            runSpacing: 14,
            children: [
              for (final item in items)
                SizedBox(
                  width: (box.maxWidth - 24) / 3,
                  child: Semantics(
                    button: true,
                    label: item.$1,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.pop(
                        context,
                        item.$3 == 'inventory'
                            ? '/farmer/inventory'
                            : '/farmer/quick-input/${item.$3}',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            Container(
                              width: 62,
                              height: 62,
                              decoration: BoxDecoration(
                                color: AquaColors.brandSoft,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Icon(
                                item.$2,
                                size: 31,
                                color: AquaColors.brand,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              item.$1,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
