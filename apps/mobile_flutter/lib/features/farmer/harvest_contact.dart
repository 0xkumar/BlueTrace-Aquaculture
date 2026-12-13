import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';

const blueTraceHarvestPhone = '+919912744675';
const _harvestBackground = Color(0xFFFCFCFA);

Future<void> _callBlueTrace(BuildContext context) async {
  try {
    final opened = await launchUrl(
      Uri(scheme: 'tel', path: blueTraceHarvestPhone),
    );
    if (!opened && context.mounted) _showCallFallback(context);
  } catch (_) {
    if (context.mounted) _showCallFallback(context);
  }
}

void _showCallFallback(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Call +91 9912744675 from your phone.')),
  );
}

class HarvestContactScreen extends StatelessWidget {
  const HarvestContactScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _harvestBackground,
    appBar: AppBar(
      leading: pageBackButton(context),
      backgroundColor: _harvestBackground,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 60,
      titleSpacing: 24,
      title: const Text(
        'Harvest Support',
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -.4,
        ),
      ),
    ),
    body: const SafeArea(child: HarvestContactCard()),
  );
}

class HarvestContactCard extends StatelessWidget {
  const HarvestContactCard({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  // Match the source photo so the full image stays visible.
                  aspectRatio: 958 / 562,
                  child: Image.asset(
                    'assets/images/harvest-support-hero.webp',
                    fit: BoxFit.contain,
                    semanticLabel: 'Freshly harvested shrimp in a net',
                  ),
                ),
              ),
              const SizedBox(height: 19),
              const Text(
                'BLUE TRACE',
                style: TextStyle(
                  color: AquaColors.brand,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.7,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'We buy your shrimp.',
                style: TextStyle(
                  color: AquaColors.ink,
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 20),
              const _HarvestBenefit(
                icon: Icons.trending_up_rounded,
                title: 'Best Market Price',
              ),
              const Divider(height: 1, color: AquaColors.line),
              const _HarvestBenefit(
                icon: Icons.favorite_border_rounded,
                title: 'Farmer First Approach',
              ),
              const Divider(height: 1, color: AquaColors.line),
              const _HarvestBenefit(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Spot Payment',
              ),
              const Divider(height: 1, color: AquaColors.line),
              const _HarvestBenefit(
                icon: Icons.scale_outlined,
                title: 'Fair & Transparent Grading',
              ),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.favorite_border_rounded,
                      color: AquaColors.brand,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Best Price & Farmer Satisfaction is our Priority',
                        style: TextStyle(
                          color: AquaColors.brandStrong,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextButton(
              key: const ValueKey('harvest-market-prices'),
              onPressed: () => context.push('/farmer/today-prices'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 10),
                minimumSize: const Size(48, 44),
                foregroundColor: AquaColors.brand,
                alignment: Alignment.centerLeft,
                textStyle: const TextStyle(
                  fontFamily: 'Noto Sans',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Row(
                children: [
                  Icon(Icons.trending_up_rounded, size: 18),
                  SizedBox(width: 12),
                  Expanded(child: Text('Market Prices')),
                  Icon(Icons.arrow_forward_rounded, size: 17),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('harvest-call-blue-trace'),
              onPressed: () => _callBlueTrace(context),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: const Text('Call Buyer'),
            ),
          ],
        ),
      ),
    ],
  );
}

class _HarvestBenefit extends StatelessWidget {
  const _HarvestBenefit({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 64),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: AquaColors.surfaceLow,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AquaColors.brandStrong, size: 19),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: AquaColors.ink,
                fontSize: 16,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
