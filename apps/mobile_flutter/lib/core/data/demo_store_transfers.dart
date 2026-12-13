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
List<Map<String, dynamic>> demoStoreTransfers(SharedPreferences prefs) {
  List<Map<String, dynamic>> saved(String name) =>
      (prefs.getStringList('aqualedger.demo.$name.v1') ?? const <String>[])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();
  final transfers = saved('nursery_transfers');
  final ponds = saved('ponds');
  final cycles = saved('pond_crop_cycles');
  final feeds = saved('feed');
  final treatments = saved('applications');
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
    var repricePl =
        cycle?['store_pl_repriced'] == true ||
        pond?['store_pl_repriced'] == true;
    var plCost = repricePl
        ? value(cycle ?? pond ?? {}, 'total_pl_price_rupees')
        : 0.0;
    var complete = share != null && share >= 0 && share <= 1 && start != null;
    if (demoOpeningFeedUnpriced(
      cycle ?? pond ?? {},
      feeds.where((row) => belongs(row, 'feed_date')),
      through: transfer['shift_date'] as String,
    )) {
      complete = false;
    }
    for (final row in feeds.where((row) => belongs(row, 'feed_date'))) {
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
      if (prior['pl_costs_repriced'] == true) repricePl = true;
      if (prior['store_costs_complete'] != true) complete = false;
    }
    final ratio = share != null && share >= 0 && share <= 1 ? share : 0.0;
    transfer['feed_cost_rupees'] = money(feedCost * ratio);
    transfer['application_cost_rupees'] = money(treatmentCost * ratio);
    if (repricePl) {
      transfer['pl_cost_rupees'] = money(plCost * ratio);
      transfer['pl_costs_repriced'] = true;
    }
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

  for (final transfer in transfers) {
    resolve(transfer);
  }
  return transfers;
}
