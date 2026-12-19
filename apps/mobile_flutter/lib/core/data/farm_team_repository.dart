import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'farm_workspace.dart';

final farmTeamProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  final farm = await ref.watch(activeFarmProvider.future);
  if (farm == null) {
    throw const FormatException('Choose a farm in Farm Settings.');
  }
  if (AppConfig.demoMode) {
    return {
      'owner': true,
      'members': [
        {'id': null, 'name': 'You', 'role': 'OWNER', 'permission': 'WRITE'},
      ],
      'invitations': [],
    };
  }
  final data = await Supabase.instance.client.rpc(
    'get_farm_team',
    params: {'p_farm': farm.id},
  );
  return Map<String, dynamic>.from(data as Map);
}, retry: (_, _) => null);
