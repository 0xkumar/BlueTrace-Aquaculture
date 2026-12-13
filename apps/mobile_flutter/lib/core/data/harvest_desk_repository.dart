import 'session_provider.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import 'buyer_join_repository.dart';

typedef HarvestRow = Map<String, dynamic>;
const opportunityColumns =
    'id,farm_name,pond_name,location,species,count_per_kg,estimated_biomass_kg,harvest_date,details,status,winning_price_per_kg,created_at,closed_at';
final harvestDeskProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return HarvestDeskRepository();
});
final buyerHarvestInvitesProvider = FutureProvider(
  (ref) => ref.watch(harvestDeskProvider).invitations(),
);
final harvestMessagesProvider = FutureProvider.autoDispose
    .family<List<HarvestRow>, String>(
      (ref, id) => ref.watch(harvestDeskProvider).messages(id),
    );

class HarvestDeskRepository {
  HarvestDeskRepository({bool? demo}) : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  static const _key = 'bluetrace.demo.harvest.messages.v1';
  Future<void> _approved() async {
    if (demo &&
        (await BuyerJoinRepository(demo: true).current())?.approved != true) {
      throw const FormatException('Buyer approval is required.');
    }
  }

  Future<List<HarvestRow>> invitations() async {
    await _approved();
    if (demo) {
      return [
        {
          'id': 'demo-invite',
          'outcome': 'INVITED',
          'harvest_opportunities': {
            'id': 'demo-harvest',
            'farm_name': 'Demo Coastal Farm',
            'pond_name': 'North pond',
            'location': 'Andhra Pradesh',
            'species': 'VANNAMEI',
            'count_per_kg': 50,
            'estimated_biomass_kg': 2500,
            'harvest_date': DateTime.now()
                .add(const Duration(days: 3))
                .toIso8601String()
                .substring(0, 10),
            'details':
                'DEMO · Discuss transport and payment terms with BlueTrace before quoting.',
            'status': 'OPEN',
          },
        },
        {
          'id': 'demo-closed',
          'outcome': 'NOT_SELECTED',
          'harvest_opportunities': {
            'id': 'demo-harvest-closed',
            'farm_name': 'Demo Coastal Farm',
            'pond_name': 'South pond',
            'location': 'Andhra Pradesh',
            'species': 'VANNAMEI',
            'count_per_kg': 40,
            'estimated_biomass_kg': 1800,
            'harvest_date': '2026-09-19',
            'details': 'DEMO · Completed example. Buyer identity is private.',
            'status': 'COMPLETED',
            'winning_price_per_kg': 420,
          },
        },
      ];
    }
    final rows = await Supabase.instance.client
        .from('harvest_invites')
        .select('id,outcome,harvest_opportunities($opportunityColumns)');
    return List<HarvestRow>.from(rows);
  }

  Future<List<HarvestRow>> messages(String id) async {
    await _approved();
    if (demo) {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      return raw == null
          ? []
          : List<HarvestRow>.from(
              (jsonDecode(raw) as List).map(
                (e) => Map<String, dynamic>.from(e),
              ),
            ).where((e) => e['invite_id'] == id).toList();
    }
    return List<HarvestRow>.from(
      await Supabase.instance.client
          .from('harvest_messages')
          .select()
          .eq('invite_id', id)
          .order('created_at'),
    );
  }

  Future<void> send(String invite, String body, double? price) async {
    await _approved();
    if (body.trim().isEmpty ||
        body.trim().length > 2000 ||
        (price != null && (!price.isFinite || price <= 0 || price > 1000000))) {
      throw const FormatException(
        'Enter a message and a valid positive price per kg.',
      );
    }
    if (!demo) {
      await Supabase.instance.client.rpc(
        'send_harvest_message',
        params: {
          'p_invite_id': invite,
          'p_body': body.trim(),
          'p_price': price,
        },
      );
      return;
    }
    if (invite != 'demo-invite') {
      throw const FormatException('This offer is closed.');
    }
    final prefs = await SharedPreferences.getInstance();
    final rows = jsonDecode(prefs.getString(_key) ?? '[]') as List;
    rows.add({
      'id': const Uuid().v4(),
      'invite_id': invite,
      'sender_role': 'BUYER',
      'body': body.trim(),
      'price_per_kg': price,
      'created_at': DateTime.now().toIso8601String(),
    });
    if (!await prefs.setString(_key, jsonEncode(rows))) {
      throw const FormatException('Could not save. Retry.');
    }
  }
}
