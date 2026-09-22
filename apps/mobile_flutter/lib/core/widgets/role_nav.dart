import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class RoleNav extends StatelessWidget {
  const RoleNav({super.key, required this.role, required this.index});
  final String role;
  final int index;
  @override
  Widget build(BuildContext context) {
    final config = switch (role) {
      'buyer' => const [
        ('Home', Icons.home_rounded, '/buyer/home'),
        ('Prices', Icons.sell_outlined, '/buyer/prices'),
        ('Deals', Icons.handshake_outlined, '/buyer/deals'),
        ('Purchases', Icons.inventory_2_outlined, '/buyer/purchases'),
        ('Profile', Icons.person_outline, '/buyer/profile'),
      ],
      'hatchery' => const [
        ('Home', Icons.home_rounded, '/hatchery/home'),
        ('Availability', Icons.toggle_on_outlined, '/hatchery/availability'),
        ('PL purchases', Icons.description_outlined, '/hatchery/agreements'),
        ('Reviews', Icons.star_outline, '/hatchery/reviews'),
        ('Profile', Icons.person_outline, '/hatchery/profile'),
      ],
      _ => const [
        ('Home', Icons.home_rounded, '/farmer/home'),
        ('Market', Icons.storefront_outlined, '/farmer/market'),
        ('Calculator', Icons.calculate_outlined, '/farmer/calculator'),
        ('Activity', Icons.notifications_none, '/farmer/activity'),
        ('Profile', Icons.person_outline, '/farmer/profile'),
      ],
    };
    return NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (i) => context.go(config[i].$3),
      destinations: [
        for (final item in config)
          NavigationDestination(icon: Icon(item.$2), label: item.$1),
      ],
    );
  }
}
