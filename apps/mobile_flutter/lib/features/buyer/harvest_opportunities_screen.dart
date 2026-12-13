import '../../core/widgets/session_draft.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/config/app_config.dart';
import '../../core/data/buyer_join_repository.dart';
import '../../core/data/harvest_desk_repository.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_screens.dart';
import '../../core/widgets/form_control_design.dart';

class BuyerOpportunitiesScreen extends ConsumerStatefulWidget {
  const BuyerOpportunitiesScreen({super.key});
  @override
  ConsumerState<BuyerOpportunitiesScreen> createState() =>
      _BuyerOpportunitiesScreenState();
}

class _BuyerOpportunitiesScreenState
    extends ConsumerState<BuyerOpportunitiesScreen> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      ref.invalidate(buyerHarvestInvitesProvider);
      ref.invalidate(myBuyerJoinRequestProvider);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final approval = ref.watch(myBuyerJoinRequestProvider);
    if (approval.isLoading && !approval.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (approval.value?.approved != true) {
      return const BuyerApplicationScreen();
    }
    return AquaPage(
      title: 'Harvest opportunities',
      eyebrow: 'Private quotes · BlueTrace',
      actions: [
        IconButton(
          tooltip: 'Ask Expert',
          onPressed: () => context.push('/farmer/ask-expert'),
          icon: const Icon(Icons.forum_outlined),
        ),
        IconButton(
          tooltip: 'Refresh offers',
          onPressed: () => ref.invalidate(buyerHarvestInvitesProvider),
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'My application',
          onPressed: () => context.push('/buyer/application'),
          icon: const Icon(Icons.person_outline),
        ),
      ],
      child: ref
          .watch(buyerHarvestInvitesProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) =>
                Center(child: Text('Could not load invitations: $e')),
            data: (rows) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (AppConfig.demoMode)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'DEMO · Sample invitations. Messages stay on this device; they are not sent to an admin.',
                    ),
                  ),
                const Text(
                  'Only BlueTrace can read your quotes and messages. When an offer closes, invited buyers can see the confirmed price, never the selected buyer’s identity.',
                ),
                const SizedBox(height: 16),
                if (rows.isEmpty)
                  const EmptyState(
                    title: 'No harvest invitations yet',
                    detail:
                        'BlueTrace will invite you when a suitable harvest is available.',
                  ),
                for (final row in rows)
                  _OpportunityCard(key: ValueKey(row['id']), row: row),
              ],
            ),
          ),
    );
  }
}

class _OpportunityCard extends ConsumerStatefulWidget {
  const _OpportunityCard({super.key, required this.row});
  final HarvestRow row;
  @override
  ConsumerState<_OpportunityCard> createState() => _OpportunityCardState();
}

class _OpportunityCardState extends ConsumerState<_OpportunityCard>
    with SessionDraftMixin<_OpportunityCard> {
  @override
  String get sessionDraftKey => 'buyer/offer/$id';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'message': message,
    'price': price,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<bool>(
      'expanded',
      () => expanded,
      (value) => expanded = value,
    ),
  ];

  final message = TextEditingController(), price = TextEditingController();
  bool busy = false, expanded = false;
  String? error;
  Timer? timer;
  String get id => widget.row['id'] as String;
  @override
  void dispose() {
    timer?.cancel();
    message.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> send() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final amount = price.text.trim().isEmpty
          ? null
          : double.tryParse(price.text.trim());
      if (price.text.trim().isNotEmpty && amount == null) {
        throw const FormatException('Enter a numeric price per kg.');
      }
      await submitSessionDraft(
        () => ref.read(harvestDeskProvider).send(id, message.text, amount),
      );
      clearSessionDraft();
      message.clear();
      price.clear();
      ref.invalidate(harvestMessagesProvider(id));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = Map<String, dynamic>.from(widget.row['harvest_opportunities']);
    final open = o['status'] == 'OPEN';
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        initiallyExpanded: false,
        onExpansionChanged: (v) {
          setState(() => expanded = v);
          timer?.cancel();
          if (v) {
            timer = Timer.periodic(
              const Duration(seconds: 5),
              (_) => ref.invalidate(harvestMessagesProvider(id)),
            );
          }
        },
        title: Text('${o['farm_name']} · ${o['pond_name']}'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${o['species']} · ${o['count_per_kg']} shrimp/kg · ~${o['estimated_biomass_kg']} kg',
              ),
              const SizedBox(height: 8),
              StatusChip(
                open
                    ? 'Open'
                    : o['status'] == 'COMPLETED'
                    ? 'Completed'
                    : 'Cancelled',
                tone: open ? 'warning' : 'success',
              ),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Harvest: ${o['harvest_date']}\n${o['location'] ?? ''}\n${o['details'] ?? ''}',
            ),
          ),
          const SizedBox(height: 12),
          if (o['winning_price_per_kg'] != null)
            Text(
              'Confirmed price: ₹${o['winning_price_per_kg']}/kg',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          if (widget.row['outcome'] == 'SELECTED')
            const Text(
              'Your offer was selected. BlueTrace will coordinate collection.',
            ),
          if (widget.row['outcome'] == 'NOT_SELECTED')
            const Text(
              'This offer has been completed. Thank you for your interest.',
            ),
          const Divider(height: 32),
          const Text(
            'Private conversation with BlueTrace',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (expanded)
            ref
                .watch(harvestMessagesProvider(id))
                .when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text('Could not load messages: $e'),
                  data: (messages) => Column(
                    children: [
                      if (messages.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Ask a question or send your best price per kg. Include payment and transport terms.',
                          ),
                        ),
                      for (final m in messages)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: m['sender_role'] == 'ADMIN'
                                ? AquaColors.brandSoft
                                : AquaColors.background,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m['sender_role'] == 'ADMIN'
                                    ? 'BlueTrace'
                                    : 'You',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text('${m['body']}'),
                              if (m['price_per_kg'] != null)
                                Text('Quote: ₹${m['price_per_kg']}/kg'),
                              Text(
                                '${m['created_at']}'
                                    .replaceFirst('T', ' ')
                                    .substring(0, 16),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
          if (open) ...[
            const SizedBox(height: 12),
            TextField(
              style: FormControlDesign.value,
              controller: message,
              maxLength: 2000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Message to BlueTrace',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              style: FormControlDesign.value,
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Your quote (optional)',
                prefixText: '₹ ',
                suffixText: '/ kg',
              ),
            ),
            if (error != null)
              Text(error!, style: const TextStyle(color: AquaColors.danger)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : send,
              icon: const Icon(Icons.send_outlined),
              label: Text(busy ? 'Sending…' : 'Send privately'),
            ),
          ] else
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('This conversation is closed.'),
            ),
        ],
      ),
    );
  }
}
