import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/widgets/common.dart';

const blueTraceHarvestPhone = '+919912744675';

class HarvestContactCard extends StatelessWidget {
  const HarvestContactCard({super.key});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(
            Icons.support_agent_rounded,
            size: 44,
            color: AquaColors.brand,
          ),
          const SizedBox(height: 16),
          Text(
            'Planning your harvest?',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          const Text(
            'Contact us to get the best price for your shrimp. BlueTrace will collect quotes from approved buyers and coordinate the next steps with you.',
          ),
          const SizedBox(height: 20),
          const Text(
            'Keep these details ready',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            '• Farm and pond name\n• Shrimp species and count (shrimp/kg)\n• Estimated biomass (kg)\n• Preferred harvest date',
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(Icons.call_outlined),
            label: const Text('Call BlueTrace'),
            onPressed: () async {
              try {
                final opened = await launchUrl(
                  Uri(scheme: 'tel', path: blueTraceHarvestPhone),
                );
                if (!opened && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Call +91 9912744675 from your phone.'),
                    ),
                  );
                }
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Call +91 9912744675 from your phone.'),
                    ),
                  );
                }
              }
            },
          ),
          const SizedBox(height: 8),
          const Center(child: SelectableText('+91 9912744675')),
          const SizedBox(height: 12),
          const Text(
            'Buyer quotes and contact details are managed privately by BlueTrace.',
            style: TextStyle(color: AquaColors.muted),
          ),
        ],
      ),
    ),
  );
}

class HarvestContactScreen extends StatelessWidget {
  const HarvestContactScreen({super.key});
  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Harvest support',
    eyebrow: 'BlueTrace is here to help',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: const [HarvestContactCard()],
    ),
  );
}
