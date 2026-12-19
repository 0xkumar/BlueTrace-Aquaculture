import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

bool demoOpeningFeedUnpriced(
  Map<String, dynamic> cycle,
  Iterable<Map<String, dynamic>> feeds, {
  String? through,
}) {
  final opening = (cycle['previous_feed_kg'] as num?)?.toDouble() ?? 0;
  if (opening <= 0) return false;
  var cutoff =
      (cycle['previous_feed_through'] ?? cycle['stocking_date']) as String?;
  if (cutoff == null) return true;
  if (through != null && through.compareTo(cutoff) < 0) cutoff = through;
  final covered = feeds
      .where(
        (row) =>
            row['inventory_product_id'] != null &&
            row['cost_snapshot'] != null &&
            (row['feed_date'] as String).compareTo(cutoff!) <= 0,
      )
      .fold<double>(0, (sum, row) => sum + (row['quantity_kg'] as num? ?? 0));
  return covered < opening;
}

/// Revalues demo transfer costs from Store activity without rewriting saved
/// activity prices. Incoming transfers are resolved before their descendants.
double demoConservedAllocation({
  required double pool,
  required int originalPl,
  required int shiftedPl,
  required String field,
  required int places,
  Iterable<Map<String, dynamic>> previous = const [],
}) {
  final denominator = BigInt.from(originalPl);
  final scale = BigInt.from(10).pow(places);
  final prior = previous.lastOrNull?['_allocation_exact'] as Map?;
  final exactBefore = BigInt.parse(prior?[field] as String? ?? '0');
  final units = BigInt.parse(pool.toStringAsFixed(places).replaceAll('.', ''));
  final exactAfter = exactBefore + units * BigInt.from(shiftedPl);
  BigInt rounded(BigInt value) =>
      (value * BigInt.two + denominator) ~/ (BigInt.two * denominator);
  return (rounded(exactAfter) - rounded(exactBefore)).toDouble() /
      scale.toDouble();
}

List<Map<String, dynamic>> demoStoreTransfers(SharedPreferences prefs) {
  List<Map<String, dynamic>> saved(String name) =>
      (prefs.getStringList('aqualedger.demo.$name.v1') ?? const <String>[])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();
  final transfers = saved('nursery_transfers');
  final ordered = [...transfers]
    ..sort((a, b) {
      for (final key in ['shift_date', 'created_at', 'id']) {
        final order = (a[key]?.toString() ?? '').compareTo(
          b[key]?.toString() ?? '',
        );
        if (order != 0) return order;
      }
      return 0;
    });
  final ponds = saved('ponds');
  final cycles = saved('pond_crop_cycles');
  final feeds = saved('feed');
  final treatments = saved('applications');
  final expenses = saved('daily_other_expenses');
  final resolved = <Map<String, dynamic>>[];
  final resolving = <Map<String, dynamic>>{};

  double value(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;
  double money(double amount) => double.parse(amount.toStringAsFixed(2));
  bool incoming(Map<String, dynamic> row, Map<String, dynamic> target) =>
      row['destination_pond_id'] == target['source_pond_id'] &&
      (target['source_crop_id'] == null ||
          row['destination_crop_id'] == null ||
          row['destination_crop_id'] == target['source_crop_id']) &&
      (row['shift_date'] as String).compareTo(target['shift_date'] as String) <=
          0;

  void resolve(Map<String, dynamic> transfer) {
    if (resolved.contains(transfer)) return;
    if (!resolving.add(transfer)) {
      throw const FormatException(
        'The saved nursery transfers contain a cycle.',
      );
    }
    final sourceCrop = transfer['source_crop_id'];
    final cycle = cycles.where((row) => row['id'] == sourceCrop).firstOrNull;
    final pond = ponds
        .where((row) => row['id'] == transfer['source_pond_id'])
        .firstOrNull;
    final start =
        (cycle?['stocking_date'] as String?) ??
        (pond?['current_crop_id'] == sourceCrop || sourceCrop == null
            ? (pond?['stocking_date'] as String?)
            : null) ??
        (transfer['crop_started_on'] as String?);
    final original = value(transfer, 'source_original_stocked_pl');
    final share = original > 0
        ? value(transfer, 'pl_shifted') / original
        : transfer['share_percent'] is num
        ? value(transfer, 'share_percent') / 100
        : null;
    bool belongs(Map<String, dynamic> row, String key) {
      if (row['pond_id'] != transfer['source_pond_id']) return false;
      if (row['crop_id'] != null &&
          sourceCrop != null &&
          row['crop_id'] != sourceCrop) {
        return false;
      }
      final date = (row[key] as String?)?.substring(0, 10);
      return date != null &&
          (start == null || date.compareTo(start) >= 0) &&
          date.compareTo(transfer['shift_date'] as String) <= 0;
    }

    var feedCost = 0.0;
    var treatmentCost = 0.0;
    // A physical pond may now contain a later crop. Its opening balances and
    // purchase prices cannot be used to rewrite an unidentified old crop.
    final pondIsSource =
        pond != null &&
        sourceCrop != null &&
        pond['current_crop_id'] == sourceCrop &&
        pond['stocking_date'] != null &&
        (pond['stocking_date'] as String).compareTo(
              transfer['shift_date'] as String,
            ) <=
            0;
    final source = cycle ?? (pondIsSource ? pond : null) ?? <String, dynamic>{};
    var plCost = value(source, 'total_pl_price_rupees');
    var transportCost = value(source, 'transportation_other_expenses_rupees');
    var otherCost = 0.0;
    final opening = value(source, 'previous_feed_kg');
    final cutoff = source['previous_feed_through'] as String?;
    var feedKg =
        cutoff == null ||
            (transfer['shift_date'] as String).compareTo(cutoff) >= 0
        ? opening
        : 0.0;
    final sourceFeeds = feeds.where((row) => belongs(row, 'feed_date'));
    var complete = share != null && share >= 0 && share <= 1 && start != null;
    if (demoOpeningFeedUnpriced(
      source,
      feeds.where((row) => belongs(row, 'feed_date')),
      through: transfer['shift_date'] as String,
    )) {
      complete = false;
    }
    for (final row in sourceFeeds) {
      if (source['previous_feed_kg'] == null ||
          cutoff == null ||
          (transfer['shift_date'] as String).compareTo(cutoff) < 0 ||
          (row['feed_date'] as String).compareTo(cutoff) > 0) {
        feedKg += value(row, 'quantity_kg');
      }
      if (row['inventory_product_id'] == null || row['cost_snapshot'] == null) {
        if (value(row, 'quantity_kg') > 0) complete = false;
      } else {
        feedCost += value(row, 'cost_snapshot');
      }
    }
    for (final row in treatments.where(
      (row) => belongs(
        row,
        row['treatment_date'] == null ? 'application_date' : 'treatment_date',
      ),
    )) {
      if (row['inventory_product_id'] == null || row['amount'] == null) {
        complete = false;
      } else {
        treatmentCost += value(row, 'amount');
      }
    }
    for (final row in expenses) {
      if (row['deleted'] != true &&
          row['pond_id'] == transfer['source_pond_id'] &&
          (row['expense_date'] as String).compareTo(
                transfer['shift_date'] as String,
              ) <=
              0 &&
          (row['crop_id'] == sourceCrop ||
              (row['crop_id'] == null && belongs(row, 'expense_date')))) {
        otherCost += value(row, 'amount');
      }
    }
    for (final prior in transfers.where((row) => incoming(row, transfer))) {
      // Legacy rows may omit crop identities. An ambiguous return transfer
      // must not hide operational history or reuse an unverified old price.
      if (resolving.contains(prior)) {
        complete = false;
        continue;
      }
      resolve(prior);
      feedCost += value(prior, 'feed_cost_rupees');
      treatmentCost += value(prior, 'application_cost_rupees');
      plCost += value(prior, 'pl_cost_rupees');
      transportCost += value(prior, 'transport_cost_rupees');
      otherCost += value(prior, 'other_cost_rupees');
      feedKg += value(prior, 'inherited_feed_kg');
      if (prior['store_costs_complete'] != true) complete = false;
    }
    final previous = (original > 0 ? ordered : <Map<String, dynamic>>[])
        .takeWhile((row) => !identical(row, transfer))
        .where(
          (row) =>
              row['source_pond_id'] == transfer['source_pond_id'] &&
              row['source_crop_id'] == sourceCrop,
        )
        .toList();
    for (final sibling in previous) {
      resolve(sibling);
    }
    final exact = <String, String>{};
    void allocate(String field, double pool, int places) {
      if (original > 0) {
        transfer[field] = demoConservedAllocation(
          pool: pool,
          originalPl: original.toInt(),
          shiftedPl: value(transfer, 'pl_shifted').toInt(),
          field: field,
          places: places,
          previous: previous,
        );
        final before = previous.lastOrNull?['_allocation_exact'] as Map?;
        final units = BigInt.parse(
          pool.toStringAsFixed(places).replaceAll('.', ''),
        );
        exact[field] =
            (BigInt.parse(before?[field] as String? ?? '0') +
                    units * BigInt.from(value(transfer, 'pl_shifted').toInt()))
                .toString();
      } else {
        transfer[field] = double.parse(
          (pool * (share ?? 0)).toStringAsFixed(places),
        );
      }
    }

    allocate('feed_cost_rupees', feedCost, 2);
    allocate('application_cost_rupees', treatmentCost, 2);
    if (source.isNotEmpty) {
      allocate('pl_cost_rupees', plCost, 2);
      allocate('transport_cost_rupees', transportCost, 2);
      allocate('other_cost_rupees', otherCost, 2);
      transfer['pl_costs_repriced'] = true;
    }
    if (source.isNotEmpty &&
        (transfer['integrity_version'] == 2 ||
            sourceFeeds.isNotEmpty ||
            opening > 0)) {
      allocate('inherited_feed_kg', feedKg, 3);
    }
    transfer['_allocation_exact'] = exact;
    transfer['store_costs_complete'] = complete;
    transfer['cost_carried_rupees'] = money(
      value(transfer, 'feed_cost_rupees') +
          value(transfer, 'application_cost_rupees') +
          value(transfer, 'pl_cost_rupees') +
          value(transfer, 'transport_cost_rupees') +
          value(transfer, 'other_cost_rupees'),
    );
    resolving.remove(transfer);
    resolved.add(transfer);
  }

  for (final transfer in ordered) {
    resolve(transfer);
  }
  return transfers;
}
