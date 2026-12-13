import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'app_repository.dart';
import 'nursery_shifting_repository.dart';
import 'session_provider.dart';

/// Expenses already allocated to this pond after any nursery transfers.
/// Totals contain recorded costs only, without any automatic allowance.
class PondExpenses {
  const PondExpenses._({
    required this.feedCostRupees,
    required this.transportationCostRupees,
    required this.applicationsCostRupees,
    required this.otherRecordedCostRupees,
    required this.recordedTotalRupees,
  });

  factory PondExpenses.fromRecorded({
    required double feedCostRupees,
    required double transportationCostRupees,
    required double applicationsCostRupees,
    required double seedAndOtherCostRupees,
    required double recordedTotalRupees,
  }) {
    final values = [
      feedCostRupees,
      transportationCostRupees,
      applicationsCostRupees,
      seedAndOtherCostRupees,
      recordedTotalRupees,
    ];
    if (values.any((value) => !value.isFinite || value < -0.01) ||
        (feedCostRupees +
                    transportationCostRupees +
                    applicationsCostRupees +
                    seedAndOtherCostRupees -
                    recordedTotalRupees)
                .abs() >
            0.02) {
      throw const FormatException(
        'Pond expense totals could not be verified. Please try again.',
      );
    }
    double money(double value) => (value * 100).round() / 100;
    final feed = money(feedCostRupees < 0 ? 0 : feedCostRupees);
    final transport = money(
      transportationCostRupees < 0 ? 0 : transportationCostRupees,
    );
    final applications = money(
      applicationsCostRupees < 0 ? 0 : applicationsCostRupees,
    );
    final other = money(
      seedAndOtherCostRupees < 0 ? 0 : seedAndOtherCostRupees,
    );
    final total = money(feed + transport + applications + other);
    return PondExpenses._(
      feedCostRupees: feed,
      transportationCostRupees: transport,
      applicationsCostRupees: applications,
      otherRecordedCostRupees: other,
      recordedTotalRupees: total,
    );
  }

  final double feedCostRupees;
  final double transportationCostRupees;
  final double applicationsCostRupees;
  final double otherRecordedCostRupees;
  final double recordedTotalRupees;

  double get otherExpensesRupees => otherRecordedCostRupees;
  double get totalExpensesRupees => recordedTotalRupees;
}

final pondExpensesRepositoryProvider = Provider<PondExpensesRepository>((ref) {
  ref.watch(authUserIdProvider);
  return PondExpensesRepository();
});

final pondExpensesProvider = FutureProvider.autoDispose
    .family<PondExpenses, String>((ref, pondId) {
      ref.watch(authUserIdProvider);
      return ref.watch(pondExpensesRepositoryProvider).load(pondId);
    }, retry: (_, _) => null);

class PondExpensesRepository {
  PondExpensesRepository({
    bool? demo,
    this.client,
    this.timeout = const Duration(seconds: 15),
  }) : demo = demo ?? AppConfig.demoMode;

  final bool demo;
  final SupabaseClient? client;
  final Duration timeout;
  SupabaseClient get _db => client ?? Supabase.instance.client;

  Future<PondExpenses> load(String pondId) async {
    try {
      return await (demo ? _demo(pondId) : _live(pondId)).timeout(timeout);
    } on TimeoutException {
      throw const FormatException(
        'Pond expenses are taking too long to load. Please try again.',
      );
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const FormatException(
          'You do not have permission to view this pond’s expenses.',
        );
      }
      if (const {
        'PGRST202',
        'PGRST204',
        'PGRST205',
        '42P01',
        '42703',
      }.contains(error.code)) {
        throw const FormatException(
          'Pond expenses are unavailable because the app and database are out of sync. Please contact support.',
        );
      }
      rethrow;
    }
  }

  static double _number(Object? value) {
    final result = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value)
        : null;
    if (result == null || !result.isFinite) {
      throw const FormatException(
        'Pond expense totals could not be verified. Please try again.',
      );
    }
    return result;
  }

  Future<PondExpenses> _live(String pondId) async {
    // Read this first: it is the authorization boundary for financial data.
    final response = await _db.rpc(
      'get_pond_cycle_financials',
      params: {'p_pond': pondId},
    );
    if (response is! List || response.length != 1 || response.single is! Map) {
      throw const FormatException(
        'Pond expense totals could not be verified. Please try again.',
      );
    }
    final financial = Map<String, dynamic>.from(response.single as Map);
    final feed = _number(financial['feed_cost']);
    final applications = _number(financial['application_cost']);
    final seedTransportOther = _number(financial['other_expenses']);
    final total = _number(financial['total_expenditure']);

    if (financial['transportation_cost'] != null) {
      final transportation = _number(financial['transportation_cost']);
      return PondExpenses.fromRecorded(
        feedCostRupees: feed,
        transportationCostRupees: transportation,
        applicationsCostRupees: applications,
        seedAndOtherCostRupees: seedTransportOther - transportation,
        recordedTotalRupees: total,
      );
    }

    final rows = await Future.wait([
      _allRows(
        (start, end) => _db
            .from('manual_expenses')
            .select('amount')
            .eq('pond_id', pondId)
            .ilike('category', '%transport%')
            .order('id')
            .range(start, end),
      ),
      _allRows(
        (start, end) => _db
            .from('pond_nursery_transfer_allocations')
            .select('source_pond_id,destination_pond_id,transport_cost_rupees')
            .or('source_pond_id.eq.$pondId,destination_pond_id.eq.$pondId')
            .order('transfer_id')
            .range(start, end),
      ),
    ]);
    var transportation = rows[0].fold<double>(
      0,
      (sum, row) => sum + _number(row['amount']),
    );
    for (final row in rows[1]) {
      final amount = _number(row['transport_cost_rupees']);
      // Match get_pond_financials: its totals cover all records belonging to
      // this pond UUID, including any historical crop allocations.
      if (row['destination_pond_id'] == pondId) transportation += amount;
      if (row['source_pond_id'] == pondId) transportation -= amount;
    }
    return PondExpenses.fromRecorded(
      feedCostRupees: feed,
      transportationCostRupees: transportation,
      applicationsCostRupees: applications,
      seedAndOtherCostRupees: seedTransportOther - transportation,
      recordedTotalRupees: total,
    );
  }

  Future<List<Map<String, dynamic>>> _allRows(
    Future<dynamic> Function(int start, int end) request,
  ) async {
    const size = 500;
    final rows = <Map<String, dynamic>>[];
    for (var start = 0; ; start += size) {
      final raw = await request(start, start + size - 1);
      final batch = (raw as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      rows.addAll(batch);
      if (batch.length < size) return rows;
    }
  }

  Future<PondExpenses> _demo(String pondId) async {
    final history = await DemoAppRepository().pondHistory(pondId);
    final financial = history.financials;
    if (financial == null) {
      throw const FormatException('The pond could not be found.');
    }
    var transportation = financial.expenses
        .where(
          (expense) => expense.category.toLowerCase().contains('transport'),
        )
        .fold<double>(0, (sum, expense) => sum + expense.amountRupees);
    final prefs = await SharedPreferences.getInstance();
    for (final raw
        in prefs.getStringList(NurseryShiftingRepository.demoKey) ??
            const <String>[]) {
      final row = jsonDecode(raw) as Map<String, dynamic>;
      if (row['source_pond_id'] != pondId &&
          row['destination_pond_id'] != pondId) {
        continue;
      }
      final shiftDate = DateTime.parse(row['shift_date'] as String);
      final cropStart = history.currentCropStartDate;
      if (cropStart != null && shiftDate.isBefore(cropStart)) continue;
      final amount = _number(row['transport_cost_rupees']);
      if (row['destination_pond_id'] == pondId) transportation += amount;
      if (row['source_pond_id'] == pondId) transportation -= amount;
    }
    final start = history.currentCropStartDate;
    final currentFeedCost =
        history.feedEntries
            .where((e) => start == null || !e.date.isBefore(start))
            .fold<double>(0, (sum, e) => sum + (e.costRupees ?? 0)) +
        financial.feedCostTransferRupees;
    final currentApplicationCost =
        history.applications
            .where((e) => start == null || !e.date.isBefore(start))
            .fold<double>(0, (sum, e) => sum + (e.amount ?? 0)) +
        financial.applicationCostTransferRupees;
    final seedTransportOther =
        financial.seedAndTransportRupees + financial.otherManualExpensesRupees;
    return PondExpenses.fromRecorded(
      feedCostRupees: currentFeedCost,
      transportationCostRupees: transportation,
      applicationsCostRupees: currentApplicationCost,
      seedAndOtherCostRupees: seedTransportOther - transportation,
      recordedTotalRupees:
          currentFeedCost + currentApplicationCost + seedTransportOther,
    );
  }
}
