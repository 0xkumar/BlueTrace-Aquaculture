import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';

/// Reserved destinations until their content is implemented.
class FarmerHomePlaceholderScreen extends StatelessWidget {
  const FarmerHomePlaceholderScreen({
    super.key,
    required this.title,
    this.message,
  });

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: pageBackButton(context), title: Text(title)),
    body: message == null
        ? const SizedBox.expand()
        : SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AquaColors.muted),
                ),
              ),
            ),
          ),
  );
}
