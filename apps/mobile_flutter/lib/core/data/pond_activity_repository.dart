import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/pond_activity.dart';

final pondActivityRepositoryProvider = Provider(
  (_) => PondActivityRepository(),
);

class PondActivityRepository {
  PondActivityRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;

  Future<PondActivityPage> load(
    String farm, {
    PondActivity? before,
    int pageSize = 60,
  }) async {
    // There is no historical reconstruction from old demo or audit records.
    if (demo) return const PondActivityPage([], hasMore: false);
    final size = pageSize.clamp(1, 100);
    final data = await (client ?? Supabase.instance.client).rpc(
      'get_pond_activity',
      params: {
        'p_farm': farm,
        'p_before_at': before?.occurredAt.toIso8601String(),
        'p_before_key': before?.key,
        'p_limit': size + 1,
      },
    );
    final rows = (data as List)
        .map(
          (row) => PondActivity.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
    return PondActivityPage(
      rows.take(size).toList(),
      hasMore: rows.length > size,
    );
  }
}
