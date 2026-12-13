import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../domain/shared_pond_insights.dart';
import '../models/models.dart';
import 'pond_cycle_history_repository.dart';
import 'session_provider.dart';

bool isPondShareCode(String value) => RegExp(r'^[a-z0-9]{6}$').hasMatch(value);

class PondCycleSharing {
  const PondCycleSharing({required this.cropId, this.code});
  factory PondCycleSharing.fromJson(Map<String, dynamic> data) =>
      PondCycleSharing(
        cropId: data['crop_id'] as String,
        code: data['visibility'] == 'EVERYONE'
            ? data['share_code'] as String?
            : null,
      );
  final String cropId;
  final String? code;
  bool get shared => code != null;
}

/// Only the server's allowlisted farming data is used by shared pond pages.
class SharedPondCycle {
  SharedPondCycle.fromJson(Map<String, dynamic> data)
    : code = data['share_code'] as String,
      pondData = Map<String, dynamic>.from(data['pond'] as Map),
      cycleData = Map<String, dynamic>.from(data['cycle'] as Map),
      archiveData = data['archive'] is Map
          ? Map<String, dynamic>.from(data['archive'] as Map)
          : null,
      insights = data['insights'] is Map
          ? Map<String, dynamic>.from(data['insights'] as Map)
          : null;

  final String code;
  final Map<String, dynamic> pondData, cycleData;
  final Map<String, dynamic>? archiveData;
  final Map<String, dynamic>? insights;
  Map<String, dynamic>? get viewerInsights =>
      insights ??
      sharedPondInsightsFromRecords(
        pond: pondData,
        cycle: cycleData,
        history: archive.history,
      );
  PondSummary get pond => PondSummary(
    id: pondData['id'] as String,
    name: pondData['name'] as String,
    species: pondData['species'] == 'TIGER' ? Species.tiger : Species.vannamei,
    doc: (pondData['doc'] as num?)?.toInt() ?? 0,
    todayFeedKg: (pondData['today_feed_kg'] as num?)?.toDouble() ?? 0,
    latestCount: (pondData['latest_count'] as num?)?.toDouble(),
    countAgeDays: (pondData['count_age_days'] as num?)?.toInt(),
    estimatedBiomassKg: null,
    status: DataStatus.good,
    areaSquareMeters: (pondData['area_square_meters'] as num?)?.toDouble(),
    purchasedPl: (pondData['purchased_pl'] as num?)?.toInt() ?? 0,
    bonusPl: (pondData['bonus_pl'] as num?)?.toInt() ?? 0,
    checkTrayCount: (pondData['check_tray_count'] as num?)?.toInt() ?? 0,
    cultureStartDate: DateTime.parse(cycleData['stocking_date'] as String),
  );

  PondCycleArchive get archive {
    if (archiveData == null) {
      throw const FormatException('Shared cycle records are unavailable.');
    }
    return PondCycleArchive.fromJson(archiveData!, pond.id);
  }
}

final pondSharingRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return PondSharingRepository();
});

final pondCycleSharingProvider = FutureProvider.autoDispose
    .family<PondCycleSharing?, String>(
      (ref, pondId) =>
          ref.watch(pondSharingRepositoryProvider).settings(pondId),
      retry: (_, _) => null,
    );
final sharedPondSearchProvider = FutureProvider.autoDispose
    .family<SharedPondCycle?, String>(
      (ref, code) => ref.watch(pondSharingRepositoryProvider).search(code),
      retry: (_, _) => null,
    );
final sharedPondCycleProvider = FutureProvider.autoDispose
    .family<SharedPondCycle?, String>(
      (ref, code) => ref.watch(pondSharingRepositoryProvider).load(code),
      retry: (_, _) => null,
    );

class PondSharingRepository {
  PondSharingRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;
  SupabaseClient get _db => client ?? Supabase.instance.client;

  Future<PondCycleSharing?> settings(String pondId) async {
    if (demo) return null;
    final result = await _db.rpc(
      'get_pond_cycle_sharing',
      params: {'p_pond': pondId},
    );
    return result == null
        ? null
        : PondCycleSharing.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<PondCycleSharing> setVisibility(String pondId, bool shared) async {
    if (demo) {
      throw const FormatException('Sign in to BlueTrace to share a cycle.');
    }
    final result = await _db.rpc(
      'set_pond_cycle_sharing',
      params: {
        'p_pond': pondId,
        'p_visibility': shared ? 'EVERYONE' : 'PRIVATE',
      },
    );
    return PondCycleSharing.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<SharedPondCycle?> search(String code) => _read(code, detail: false);
  Future<SharedPondCycle?> load(String code) => _read(code, detail: true);

  Future<SharedPondCycle?> _read(String code, {required bool detail}) async {
    if (!isPondShareCode(code) || demo) return null;
    final result = await _db.rpc(
      detail ? 'get_shared_pond_cycle' : 'search_shared_pond_cycle',
      params: {'p_code': code},
    );
    if (result is Map && result['error'] == 'RATE_LIMITED') {
      throw const FormatException('Too many searches. Please try again later.');
    }
    return result == null
        ? null
        : SharedPondCycle.fromJson(Map<String, dynamic>.from(result as Map));
  }
}
