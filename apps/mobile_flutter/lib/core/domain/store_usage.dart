import 'store_feed_catalog.dart';
import 'store_product_name.dart';
import 'quick_input.dart';

const storeUsageCategories = [
  'All',
  'Feed',
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'Other',
];

String storeQuantity(num value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
double _money(num value) => (value * 100).round() / 100;

/// Membership comes from the selected cycle month, never the pond's latest crop
/// or the dates of its usage. Older, unassigned cycles remain accessible.
class StoreUsageBatch {
  StoreUsageBatch(this.month, this.cycles);
  final DateTime? month;
  final List<Map<String, dynamic>> cycles;
  String get key => month == null
      ? 'unassigned'
      : '${month!.year}-${month!.month.toString().padLeft(2, '0')}';
  int get running => cycles.where((c) => c['closed_at'] == null).length;
  int get closed => cycles.length - running;
  double get expenses => _sum('total_cost');
  double get revenue => _sum('revenue');
  double get profit => _money(revenue - expenses);
  bool get hasUnpriced => cycles.any((c) => c['has_unpriced'] == true);
  bool get hasUnpricedHarvest =>
      cycles.any((c) => c['has_unpriced_harvest'] == true);
  bool get hasOverlappingHarvests =>
      cycles.any((c) => c['has_overlapping_harvests'] == true);
  double _sum(String field) => _money(
    cycles.fold<double>(0, (sum, c) => sum + (c[field] as num).toDouble()),
  );

  static List<StoreUsageBatch> group(List<Map<String, dynamic>> cycles) {
    final groups = <DateTime?, List<Map<String, dynamic>>>{};
    for (final cycle in cycles) {
      final raw = cycle['batch_month'] as String?;
      final date = raw == null ? null : DateTime.tryParse(raw);
      if (raw != null && date == null) {
        throw const FormatException('The batch month could not be verified.');
      }
      for (final field in ['total_cost', 'revenue']) {
        final value = cycle[field];
        if (value is! num || !value.isFinite) {
          throw const FormatException('Batch economics could not be verified.');
        }
      }
      final month = date == null ? null : DateTime(date.year, date.month);
      (groups[month] ??= []).add(cycle);
    }
    final batches = groups.entries.map((entry) {
      final rows = entry.value.toList()
        ..sort((a, b) {
          final name = (a['pond_name'] as String).compareTo(b['pond_name']);
          if (name != 0) return name;
          final date = (a['stocking_date'] as String).compareTo(
            b['stocking_date'],
          );
          return date != 0 ? date : (a['id'] as String).compareTo(b['id']);
        });
      return StoreUsageBatch(entry.key, List.unmodifiable(rows));
    }).toList();
    batches.sort((a, b) {
      if (a.month == null) return b.month == null ? 0 : 1;
      if (b.month == null) return -1;
      return b.month!.compareTo(a.month!);
    });
    return batches;
  }
}

class StoreCropReport {
  StoreCropReport(this.data) {
    if (endDate.isBefore(startDate) || originDate.isAfter(startDate)) {
      throw const FormatException('The culture dates could not be verified.');
    }
  }
  final Map<String, dynamic> data;
  String get pondName => data['pond_name'];
  DateTime get startDate => DateTime.parse(data['stocking_date']);
  DateTime get originDate =>
      DateTime.parse(data['culture_origin_date'] ?? data['stocking_date']);
  DateTime get endDate => DateTime.parse(data['end_date']);
  List<Map<String, dynamic>> get rows => (data['rows'] as List)
      .map((r) => Map<String, dynamic>.from(r as Map))
      .toList();
  double expense(String category) =>
      (data['expenses']?[category] as num? ?? 0).toDouble();
  double transfer(String category) =>
      (data['transfers']?[category] as num? ?? 0).toDouble();
  String category(Map<String, dynamic> r) =>
      r['category'] as String? ?? (r['source'] == 'Feed' ? 'Feed' : 'Other');
  List<Map<String, dynamic>> inCategory(String value) =>
      rows.where((r) => category(r) == value).toList();
  bool get hasUnpriced =>
      data['has_unpriced_inherited_costs'] == true || rows.any(unpriced);
  double productCost(String value) => _money(
    inCategory(
      value,
    ).fold<double>(0, (sum, r) => sum + (r['cost'] as num? ?? 0)),
  );
  Map<String, double> get costs => {
    'Feed': _money(productCost('Feed') + transfer('Feed')),
    'PL': _money(expense('PL') + transfer('PL')),
    'Transportation': _money(
      expense('Transportation') + transfer('Transportation'),
    ),
    for (final c in storeUsageCategories.skip(2)) c: productCost(c),
    'Other expenses': _money(
      expense('Other expenses') + transfer('Other expenses'),
    ),
    if (transfer('Treatments') != 0)
      'Nursery treatment adjustment': transfer('Treatments'),
  };
  double get total => _money(costs.values.fold<double>(0, (sum, v) => sum + v));
  bool get hasTransfers =>
      (data['transfers'] as Map? ?? {}).values.any((v) => (v as num) != 0);

  List<StoreProductTotal> products(String value) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in inCategory(value)) {
      (groups[storeProductName(r)] ??= []).add(r);
    }
    return (groups.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
        .map((e) => StoreProductTotal(e.key, e.value))
        .toList();
  }

  List<StoreUsageWeek> weeks(String value) {
    final groups = <int, List<Map<String, dynamic>>>{};
    for (final r in inCategory(value)) {
      final date = DateTime.parse(r['activity_date']);
      final day = daysOfCulture(date, startDate);
      if (day < 0 || _calendar(date).isAfter(_calendar(endDate))) continue;
      (groups[day ~/ 7] ??= []).add(r);
    }
    final keys = groups.keys.toList()..sort();
    return keys.map((index) {
      final start = _calendar(startDate).add(Duration(days: index * 7));
      return StoreUsageWeek(
        index + 1,
        start,
        List.generate(7, (day) {
          final date = start.add(Duration(days: day));
          return StoreUsageDay(
            date,
            daysOfCulture(date, originDate),
            groups[index]!
                .where(
                  (r) => _calendar(DateTime.parse(r['activity_date'])) == date,
                )
                .toList(),
          );
        }),
      );
    }).toList();
  }
}

DateTime _calendar(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
bool unpriced(Map<String, dynamic> r) =>
    r['cost'] == null || r['has_unpriced'] == true;
String storeProductName(Map<String, dynamic> r) {
  final brand = (r['brand'] as String? ?? '').trim();
  final number = storeUsageFeedCode(r);
  return r['source'] == 'Feed' && brand.isNotEmpty && number != null
      ? '${formatStoreProductName(brand)} $number'
      : formatStoreProductName((r['name'] as String).replaceAll(' · ', ' '));
}

String? storeUsageFeedCode(Map<String, dynamic> row) {
  final code = row['feed_code'] ?? row['feed_number'];
  if (code != null) return code.toString();
  if (row['from_inventory'] == true) {
    return RegExp(
      r' · Feed (.+)$',
    ).firstMatch(row['name'] as String? ?? '')?.group(1);
  }
  return null;
}

class StoreProductTotal {
  StoreProductTotal(this.name, this.rows);
  final String name;
  final List<Map<String, dynamic>> rows;
  bool get hasUnpriced => rows.any(unpriced);
  bool get hasUnknownQuantity => rows.any((r) => r['quantity'] == null);
  double get cost =>
      _money(rows.fold<double>(0, (sum, r) => sum + (r['cost'] as num? ?? 0)));
  String get quantity {
    final units = <String, double>{};
    for (final r in rows) {
      if (r['quantity'] == null) continue;
      final unit = r['unit'] as String? ?? 'kg';
      units[unit] = (units[unit] ?? 0) + (r['quantity'] as num).toDouble();
    }
    final text = units.entries
        .map((e) => '${storeQuantity(e.value)} ${e.key}')
        .join('\n');
    return text.isEmpty
        ? '—'
        : '$text${hasUnknownQuantity ? '\n+ unrecorded' : ''}';
  }
}

class StoreUsageDay extends StoreProductTotal {
  StoreUsageDay(this.date, this.doc, List<Map<String, dynamic>> rows)
    : super('', rows);
  final DateTime date;
  final int doc;
  String get productNames {
    final feedGroups = <String, Set<String>>{};
    final other = <String>{};
    for (final r in rows) {
      final brand = formatStoreProductName(r['brand'] as String? ?? '');
      if (r['source'] == 'Feed' &&
          brand.isNotEmpty &&
          storeUsageFeedCode(r) != null) {
        (feedGroups[brand] ??= {}).add(storeUsageFeedCode(r)!);
      } else {
        other.add(storeProductName(r));
      }
    }
    final names = <String>[];
    for (final e in feedGroups.entries) {
      final sizes = e.value.toList()
        ..sort((a, b) => compareStoreFeedCodes(e.key, a, b));
      names.add(
        sizes.length == 1
            ? '${e.key} ${sizes.single}'
            : '${e.key} (${sizes.join(' + ')})',
      );
    }
    names.addAll(other);
    names.sort();
    return names.isEmpty ? '—' : names.join('\n');
  }
}

class StoreUsageWeek {
  StoreUsageWeek(this.number, this.start, this.days);
  final int number;
  final DateTime start;
  final List<StoreUsageDay> days;
  DateTime get end => start.add(const Duration(days: 6));
  double get cost => _money(days.fold<double>(0, (sum, d) => sum + d.cost));
  bool get hasUnpriced => days.any((d) => d.hasUnpriced);
}
