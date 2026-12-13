import 'package:flutter/material.dart';

import 'farmer_screens.dart';

class PondHistoryBrowserScreen extends StatelessWidget {
  const PondHistoryBrowserScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const FarmerPondsScreen(historyOnly: true);
}
