import 'package:flutter/material.dart';

import '../../app/theme.dart';

const _type = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);

/// The small Made with love Blue Trace signature at the bottom of Home.
class HomeContactFooter extends StatelessWidget {
  const HomeContactFooter({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
    key: ValueKey('home-contact-footer'),
    color: AquaColors.background,
    child: Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 22),
      child: Center(child: _Signature()),
    ),
  );
}

class _Signature extends StatelessWidget {
  const _Signature();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(
        'Made with',
        style: _type.copyWith(
          fontSize: 10.5,
          color: AquaColors.muted,
          height: 1.5,
        ),
      ),
      const SizedBox(width: 5),
      Icon(
        Icons.favorite_rounded,
        size: MediaQuery.textScalerOf(context).scale(12),
        color: const Color(0xFFB44750),
        semanticLabel: 'love',
      ),
      const SizedBox(width: 5),
      Text(
        'Blue Trace',
        style: _type.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: AquaColors.brand,
          height: 1.5,
        ),
      ),
    ],
  );
}
