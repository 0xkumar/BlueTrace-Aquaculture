import 'package:flutter/material.dart';
import '../../app/theme.dart';

class EmptyStoreProductNotice extends StatelessWidget {
  const EmptyStoreProductNotice({super.key, required this.onAdd, this.linkKey});

  final VoidCallback? onAdd;
  final Key? linkKey;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontFamily: 'Noto Sans',
      fontSize: 12,
      height: 1.45,
      color: AquaColors.muted,
    );
    return Text.rich(
      TextSpan(
        text: 'No Product is Available in Store. ',
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Semantics(
              link: true,
              child: TextButton(
                key: linkKey,
                onPressed: onAdd,
                style: TextButton.styleFrom(
                  foregroundColor: AquaColors.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: style.copyWith(
                    color: AquaColors.brand,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: AquaColors.brand,
                  ),
                ),
                child: const Text(
                  'Add to Store',
                  textScaler: TextScaler.noScaling,
                  semanticsLabel: 'Open Store Home',
                ),
              ),
            ),
          ),
        ],
      ),
      style: style,
    );
  }
}
