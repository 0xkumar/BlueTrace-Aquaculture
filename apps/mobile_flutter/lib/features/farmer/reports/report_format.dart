import 'package:intl/intl.dart';

import '../../../core/domain/cycle_report.dart';

bool reportCycleResultUnavailable(ReportCycleResult cycle) =>
    cycle.archive.cycle.isRunning || cycle.harvests.isEmpty;

String reportNumber(double value) =>
    NumberFormat('#,##,##0.##', 'en_IN').format(value);
String reportMoney(double? value) => value == null
    ? 'Not recorded'
    : NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 0,
      ).format(value);
String reportDate(DateTime value) => DateFormat('dd MMM yyyy').format(value);
String reportStamp(DateTime value) =>
    '${DateFormat('dd MMM yyyy · hh:mm a').format(value.toUtc().add(const Duration(hours: 5, minutes: 30)))} IST';
String reportFcr(double? value) =>
    value == null ? 'Unavailable' : value.toStringAsFixed(2);
String reportBiomass(double kg) => kg.abs() >= 1000
    ? '${reportNumber(kg / 1000)} t'
    : '${reportNumber(kg)} kg';
