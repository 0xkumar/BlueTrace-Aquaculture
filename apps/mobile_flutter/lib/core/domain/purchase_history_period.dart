enum PurchaseHistoryPeriod {
  all('All'),
  oneMonth('1 Month', 1),
  threeMonths('3 Months', 3),
  sixMonths('6 Months', 6),
  customDate('Custom Date');

  const PurchaseHistoryPeriod(this.label, [this.months]);

  final String label;
  final int? months;

  DateTime? startDate(DateTime today, {DateTime? customDate}) {
    if (this == all) return null;
    if (this == PurchaseHistoryPeriod.customDate) {
      return customDate == null
          ? null
          : DateTime(customDate.year, customDate.month, customDate.day);
    }
    final month = DateTime(today.year, today.month - months!);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(
      month.year,
      month.month,
      today.day > lastDay ? lastDay : today.day,
    );
  }
}
