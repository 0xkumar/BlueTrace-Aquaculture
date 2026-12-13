import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/domain/cycle_report.dart';
import 'report_format.dart'
    show reportBiomass, reportFcr, reportCycleResultUnavailable;

Future<Uint8List> buildCycleReportPdf(
  CycleReportResult report, {
  String? title,
}) async {
  final regular = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
  final document = pw.Document(
    title: title ?? 'BlueTrace cycle report',
    author: 'BlueTrace',
  );
  final theme = pw.ThemeData.withFont(
    base: pw.Font.ttf(regular),
    bold: pw.Font.ttf(bold),
  );
  final number = NumberFormat('#,##,##0.##', 'en_IN');
  final money = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  String amount(double? value) =>
      value == null ? 'Not recorded' : money.format(value);
  String resultLabel(double? balance, bool incomplete, bool running) =>
      incomplete || balance == null
      ? 'Records incomplete'
      : running
      ? 'Recorded balance'
      : balance < 0
      ? 'Loss'
      : balance == 0
      ? 'Break-even'
      : 'Profit';
  String resultAmount(double? balance, bool incomplete, bool running) =>
      incomplete || balance == null
      ? 'Pending'
      : amount(running ? balance : balance.abs());
  String date(DateTime value) => DateFormat('dd MMM yyyy').format(value);
  final stamp =
      '${DateFormat('dd MMM yyyy, hh:mm a').format(report.generatedAt.toUtc().add(const Duration(hours: 5, minutes: 30)))} IST';
  final brand = PdfColor.fromHex('#075E73');
  pw.Widget heading(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 14,
        fontWeight: pw.FontWeight.bold,
        color: brand,
      ),
    ),
  );
  pw.Widget table(List<String> headers, List<List<String>> rows) =>
      pw.TableHelper.fromTextArray(
        headers: headers,
        data: rows,
        headerStyle: const pw.TextStyle(
          fontWeight: pw.FontWeight.bold,
          fontSize: 9,
        ),
        headerDecoration: const pw.BoxDecoration(
          color: PdfColor.fromInt(0xffedf7f8),
        ),
        cellStyle: const pw.TextStyle(fontSize: 8, lineSpacing: 3),
        cellPadding: const pw.EdgeInsets.all(6),
        border: pw.TableBorder.all(color: PdfColors.grey300, width: .4),
        cellAlignment: pw.Alignment.centerLeft,
      );
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      theme: theme,
      maxPages: 1000,
      footer: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'BlueTrace · $stamp',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.Text(
              '${context.pageNumber} / ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ],
        ),
      ),
      build: (_) => [
        pw.Text(
          title ?? 'Cycle report',
          style: pw.TextStyle(
            fontSize: 24,
            fontWeight: pw.FontWeight.bold,
            color: brand,
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Text(report.farmName),
        pw.Text(
          '${report.cycles.length} cycles · ${report.pondCount} ponds · Generated $stamp',
          style: const pw.TextStyle(fontSize: 9),
        ),
        heading('Overview'),
        heading('1. Production Details'),
        table(
          ['Cost', 'Amount'],
          [
            for (final cost in report.productionCosts)
              [cost.label, amount(cost.amount)],
            [
              report.incompleteCosts
                  ? 'Recorded Production Cost'
                  : 'Total Production Cost',
              amount(report.costs),
            ],
          ],
        ),
        heading('2. Revenue Details'),
        table(
          ['Measure', 'Value'],
          [
            ['Harvested Biomass', reportBiomass(report.harvestKg)],
            ['FCR', reportFcr(report.fcr)],
            [
              report.incompleteSales
                  ? 'Recorded Harvest Revenue'
                  : 'Harvest Revenue',
              amount(report.sales),
            ],
          ],
        ),
        heading('3. Profit / Loss'),
        table(
          ['Result', 'Amount'],
          [
            [
              resultLabel(
                report.balance,
                report.incompleteCosts || report.incompleteSales,
                report.running > 0,
              ),
              resultAmount(
                report.balance,
                report.incompleteCosts || report.incompleteSales,
                report.running > 0,
              ),
            ],
          ],
        ),
        if (report.running > 0 ||
            report.incompleteCosts ||
            report.incompleteSales)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Text(
              report.incompleteCosts || report.incompleteSales
                  ? 'Profit or loss will appear when financial records are complete and available.'
                  : 'Recorded to date. Running cycle results are provisional.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
        heading('Feed Overview'),
        table(
          ['Feed type', 'Quantity used'],
          [
            for (final product in report.feedProducts)
              [product.name, '${number.format(product.quantity)} kg'],
            ['Total Feed Used', '${number.format(report.feedKg)} kg'],
          ],
        ),
        heading('Feed by cycle'),
        for (final cycle in report.cycles) ...[
          heading('${cycle.entry.label} Breakdown'),
          table(
            ['Feed type', 'Quantity used'],
            [
              for (final product in report.feedProductsFor(cycle.entry.id))
                [product.name, '${number.format(product.quantity)} kg'],
              [
                'Total Feed Used',
                '${number.format(cycle.archive.totalFeedUsed)} kg',
              ],
            ],
          ),
        ],
        heading('Cycles'),
        for (final cycle in report.cycles) ...[
          heading(cycle.entry.label),
          pw.Text(
            cycle.archive.cycle.isRunning ? 'Running' : 'Completed',
            style: const pw.TextStyle(fontSize: 9),
          ),
          heading('1. Production Details'),
          table(
            ['Measure', 'Value'],
            [
              for (final cost in cycle.productionCosts)
                [cost.label, amount(cost.amount)],
              [
                cycle.archive.costsComplete
                    ? 'Total Production Cost'
                    : 'Recorded Production Cost',
                amount(cycle.costs),
              ],
              ['Stocking Date', date(cycle.archive.cycle.stockingDate)],
              if (cycle.harvestDetails.isEmpty) ['Harvest Date', '-'],
              for (final harvest in cycle.harvestDetails)
                ['${harvest.label} Date', date(harvest.record.date)],
              [
                'PL Stocked',
                cycle
                        .summaryAt(report.generatedAt)
                        .totalPlStocked
                        ?.toString() ??
                    'Not recorded',
              ],
              [
                'DOC',
                cycle.summaryAt(report.generatedAt).doc == null
                    ? 'Unavailable'
                    : '${cycle.summaryAt(report.generatedAt).doc} days',
              ],
              ['FCR', reportFcr(cycle.summaryAt(report.generatedAt).fcr)],
            ],
          ),
          heading('2. Revenue Details'),
          table(
            ['Harvest', 'Date', 'Biomass', 'Count/kg', 'FCR'],
            [
              if (cycle.harvestDetails.isEmpty) ['-', '-', '-', '-', '-'],
              for (final harvest in cycle.harvestDetails)
                [
                  harvest.label,
                  date(harvest.record.date),
                  reportBiomass(harvest.record.weightKg),
                  harvest.record.countPerKg > 0
                      ? number.format(harvest.record.countPerKg)
                      : 'Not recorded',
                  reportFcr(harvest.fcr),
                ],
              [
                'Total Harvest',
                '',
                cycle.harvestDetails.isEmpty
                    ? '-'
                    : reportBiomass(cycle.archive.totalHarvestKg),
                '',
                '',
              ],
            ],
          ),
          heading('3. Revenue'),
          table(
            ['Harvest', 'Revenue'],
            [
              if (cycle.harvestDetails.isEmpty) ['-', '-'],
              for (final harvest in cycle.harvestDetails)
                [harvest.label, amount(harvest.record.totalPriceRupees)],
              [
                cycle.archive.revenueComplete
                    ? 'Total Revenue'
                    : 'Recorded Revenue',
                cycle.harvestDetails.isEmpty ? '-' : amount(cycle.sales),
              ],
            ],
          ),
          heading('4. Profit / Loss'),
          table(
            ['Result', 'Amount'],
            [
              [
                reportCycleResultUnavailable(cycle)
                    ? 'Profit / Loss'
                    : resultLabel(
                        cycle.balance,
                        !cycle.archive.costsComplete ||
                            !cycle.archive.revenueComplete,
                        cycle.archive.cycle.isRunning,
                      ),
                reportCycleResultUnavailable(cycle)
                    ? '-'
                    : resultAmount(
                        cycle.balance,
                        !cycle.archive.costsComplete ||
                            !cycle.archive.revenueComplete,
                        cycle.archive.cycle.isRunning,
                      ),
              ],
            ],
          ),
          if (!reportCycleResultUnavailable(cycle) &&
              (!cycle.archive.costsComplete || !cycle.archive.revenueComplete))
            pw.Text(
              'Profit or loss is pending complete financial records.',
              style: const pw.TextStyle(fontSize: 9),
            ),
        ],
        heading('Selection details'),
        pw.Text(
          report.selectionCriteria ??
              'Fixed cycle selection. No stored discovery filters.',
          style: const pw.TextStyle(fontSize: 9, lineSpacing: 3),
        ),
        pw.SizedBox(height: 8),
        table(
          ['Included cycle', 'Cycle ID'],
          [
            for (final c in report.cycles) [c.entry.label, c.entry.id],
          ],
        ),
        heading('Data notes and calculation rules'),
        for (final note in report.notes)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Text(
              note,
              style: const pw.TextStyle(fontSize: 9, lineSpacing: 3),
            ),
          ),
      ],
    ),
  );
  return document.save();
}
