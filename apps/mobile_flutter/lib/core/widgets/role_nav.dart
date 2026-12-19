import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../features/farmer/quick_input_menu.dart';

class RoleNav extends StatelessWidget {
  const RoleNav({super.key, required this.role, required this.index});
  final String role;
  final int index;
  @override
  Widget build(BuildContext context) {
    final config = switch (role) {
      'buyer' => const [
        ('Home', Icons.home_outlined, Icons.home_rounded, '/buyer/home'),
        ('Prices', Icons.sell_outlined, Icons.sell_rounded, '/buyer/prices'),
        (
          'Deals',
          Icons.handshake_outlined,
          Icons.handshake_rounded,
          '/buyer/deals',
        ),
        (
          'Purchases',
          Icons.inventory_2_outlined,
          Icons.inventory_2_rounded,
          '/buyer/purchases',
        ),
        (
          'Profile',
          Icons.person_outline,
          Icons.person_rounded,
          '/buyer/profile',
        ),
      ],
      'hatchery' => const [
        ('Home', Icons.home_outlined, Icons.home_rounded, '/hatchery/home'),
        (
          'Availability',
          Icons.toggle_on_outlined,
          Icons.toggle_on_rounded,
          '/hatchery/availability',
        ),
        (
          'PL purchases',
          Icons.description_outlined,
          Icons.description_rounded,
          '/hatchery/agreements',
        ),
        (
          'Reviews',
          Icons.star_outline,
          Icons.star_rounded,
          '/hatchery/reviews',
        ),
        (
          'Profile',
          Icons.person_outline,
          Icons.person_rounded,
          '/hatchery/profile',
        ),
      ],
      _ => const [
        ('Home', Icons.home_outlined, Icons.home_rounded, '/farmer/home'),
        (
          'Activity',
          Icons.history_outlined,
          Icons.history_rounded,
          '/farmer/farm-activity',
        ),
        (
          'Quick Input',
          Icons.add_rounded,
          Icons.add_rounded,
          '/farmer/quick-input',
        ),
        (
          'Ask Expert',
          Icons.forum_outlined,
          Icons.forum_rounded,
          '/farmer/ask-expert',
        ),
        (
          'Profile',
          Icons.person_outline,
          Icons.person_rounded,
          '/farmer/profile',
        ),
      ],
    };
    return NavigationBar(
      height:
          76 +
          (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0.0, 2.0) * 32,
      selectedIndex: index,
      onDestinationSelected: (i) {
        if (role != 'buyer' && role != 'hatchery' && i == 2) {
          showQuickInput(context);
        } else {
          context.go(config[i].$4);
        }
      },
      destinations: [
        for (final item in config)
          NavigationDestination(
            icon: item.$1 == 'Quick Input'
                ? const _QuickAddIcon()
                : Icon(item.$2),
            selectedIcon: item.$1 == 'Quick Input'
                ? const _QuickAddIcon()
                : Icon(item.$3),
            label: item.$1,
          ),
      ],
    );
  }
}

class _QuickAddIcon extends StatelessWidget {
  const _QuickAddIcon();
  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: const BoxDecoration(
      color: AquaColors.brand,
      shape: BoxShape.circle,
    ),
    child: const Icon(Icons.add_rounded, size: 36, color: Colors.white),
  );
}
