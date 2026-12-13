import 'package:intl/intl.dart';

import 'store_product_name.dart';
import 'store_stock_history.dart';

DateTime? firstStorePurchaseDate(
  Iterable<StoreStockAddition> history,
  String productId,
) {
  DateTime? first;
  for (final row in history) {
    if (row.data['product_id'] != productId) continue;
    final day = row.purchaseDate;
    if (day != null && (first == null || day.isBefore(first))) first = day;
  }
  return first;
}

String? storePurchaseDateMessage(
  Iterable<StoreStockAddition> history, {
  required String productId,
  required String productName,
  required DateTime consumptionDate,
}) {
  final first = firstStorePurchaseDate(history, productId);
  final day = DateTime(
    consumptionDate.year,
    consumptionDate.month,
    consumptionDate.day,
  );
  if (first == null || !day.isBefore(first)) return null;
  final format = DateFormat('d MMM yyyy');
  return '$productName was added to Store on ${format.format(first)}, '
      "but You're trying to consume on ${format.format(day)}.";
}

/// Checks chosen Store days using history available on older servers as well.
/// The database additionally enforces remaining, unblocked FIFO lot balances.
void validateStorePurchaseDates(
  Iterable<StoreStockAddition> history,
  Iterable<({String productId, DateTime date, double quantity})> requests,
) {
  final grouped = <String, List<({DateTime date, double quantity})>>{};
  for (final request in requests) {
    grouped.putIfAbsent(request.productId, () => []).add((
      date: DateTime(request.date.year, request.date.month, request.date.day),
      quantity: request.quantity,
    ));
  }
  for (final group in grouped.entries) {
    final purchases = history
        .where((row) => row.data['product_id'] == group.key)
        .toList();
    final uses = group.value..sort((a, b) => a.date.compareTo(b.date));
    var requested = 0.0;
    for (final use in uses) {
      requested += use.quantity;
      final rawName = purchases.firstOrNull?.data['name'] as String?;
      final name = rawName == null
          ? 'This product'
          : formatStoreProductName(rawName);
      final message = storePurchaseDateMessage(
        purchases,
        productId: group.key,
        productName: name,
        consumptionDate: use.date,
      );
      if (message != null) throw FormatException(message);
      final eligible = purchases.where(
        (row) =>
            row.purchaseDate != null && !row.purchaseDate!.isAfter(use.date),
      );
      if (eligible.fold<double>(0, (sum, row) => sum + row.quantity) +
              .0000001 <
          requested) {
        final day = use.date.toIso8601String().substring(0, 10);
        throw FormatException(
          '$name has insufficient Store stock purchased on or before $day. '
          'Choose its purchase date or a later date, reduce the quantity, or correct the Store purchase date.',
        );
      }
    }
  }
}
