import 'session_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';

const expertTopics = [
  'General',
  'Pond preparation',
  'Water quality',
  'Feed & growth',
  'Health & biosecurity',
  'Harvest',
];

class SafetyEvent {
  const SafetyEvent(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get title => data['title'] as String;
  String get summary => data['summary'] as String? ?? '';
  List<String> get dos => List<String>.from(data['dos'] as List? ?? []);
  List<String> get donts => List<String>.from(data['donts'] as List? ?? []);
}

final expertRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return ExpertRepository();
});
final safetyEventsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(expertRepositoryProvider).events(),
  retry: (retryCount, error) => null,
);

class ExpertRepository {
  ExpertRepository({bool? demo}) : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  static const accountKey = 'aqualedger.demo.account-phone.v1';

  Future<List<SafetyEvent>> events() async {
    if (demo) return [];
    final rows = await Supabase.instance.client
        .from('safety_events')
        .select('id,title,summary,dos,donts')
        .eq('published', true)
        .order('sort_order')
        .order('title');
    return rows.map(SafetyEvent.new).toList();
  }
}
