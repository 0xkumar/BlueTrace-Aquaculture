import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';

const kinds = [
  QuickInputKind.sampling,
  QuickInputKind.harvest,
  QuickInputKind.vibrio,
];
DateTime get today {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime(india.year, india.month, india.day);
}

Finder field(String name) => find.byKey(ValueKey('quick-record-$name'));
Finder save(QuickInputKind kind) =>
    find.byKey(ValueKey('save-daily-${kind.name}'));
String primaryField(QuickInputKind kind) => switch (kind) {
  QuickInputKind.sampling => 'count per kg',
  QuickInputKind.harvest => 'harvest weight',
  _ => 'yellow colonies',
};
Future<void> mount(
  WidgetTester tester,
  QuickInputKind kind, {
  DateTime Function()? now,
  QuickPond? pond,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        home: Scaffold(
          body: QuickRecordForm(
            pond: pond ?? testRecordPond(),
            kind: kind,
            now: now,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, QuickInputKind kind) async {
  final values = switch (kind) {
    QuickInputKind.sampling => {
      'count per kg': '80',
      'notes': 'Healthy sample',
    },
    QuickInputKind.harvest => {
      'harvest weight': '125',
      'count per kg': '40',
      'price per kg': '250',
    },
    _ => {'yellow colonies': '20', 'green colonies': '5'},
  };
  for (final entry in values.entries) {
    await tester.ensureVisible(field(entry.key));
    await tester.pumpAndSettle();
    await tester.enterText(field(entry.key), entry.value);
  }
  await tester.pumpAndSettle();
}

Future<List<Map<String, dynamic>>> rows(QuickInputKind kind) async {
  final key = switch (kind) {
    QuickInputKind.sampling => 'aqualedger.demo.counts.v1',
    QuickInputKind.harvest => 'aqualedger.demo.pond_harvest_records.v1',
    _ => 'aqualedger.demo.pond_vibrio_reports.v1',
  };
  return ((await SharedPreferences.getInstance()).getStringList(key) ?? [])
      .map((raw) => Map<String, dynamic>.from(jsonDecode(raw)))
      .toList();
}

Future<void> chooseDay(
  WidgetTester tester,
  QuickInputKind kind,
  DateTime day,
) async {
  final dateField = find.byKey(ValueKey('quick-record-date-${kind.name}'));
  await tester.drag(find.byType(ListView), const Offset(0, 2000));
  await tester.pumpAndSettle();
  await tester.tap(dateField);
  await tester.pumpAndSettle();
  if (day.month != today.month) {
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(ValueKey('record-date-${seedDate(day)}')));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> assertBlank(WidgetTester tester, QuickInputKind kind) async {
  await tester.drag(find.byType(ListView), const Offset(0, 2000));
  await tester.pumpAndSettle();
  expect(find.text(DateFormat('dd MMMM yyyy').format(today)), findsOneWidget);
  expect(
    tester.widget<TextField>(field(primaryField(kind))).controller!.text,
    isEmpty,
  );
  expect(tester.widget<TextField>(field(primaryField(kind))).enabled, isTrue);
  expect(tester.widget<FilledButton>(save(kind)).onPressed, isNotNull);
}

void main() {
  setUp(seedRecordPond);
  for (final kind in kinds) {
    testWidgets(
      '${kind.name} retains today, prevents duplicate Save and restores after reopening',
      (tester) async {
        await mount(tester, kind);
        await fill(tester, kind);
        await tester.tap(save(kind));
        await tester.pumpAndSettle();
        expect(await rows(kind), hasLength(1));
        final value = tester
            .widget<TextField>(field(primaryField(kind)))
            .controller!
            .text;
        expect(value, isNotEmpty);
        expect(
          tester.widget<TextField>(field(primaryField(kind))).enabled,
          isFalse,
        );
        expect(tester.widget<FilledButton>(save(kind)).onPressed, isNotNull);
        expect(await rows(kind), hasLength(1));
        await tester.pumpWidget(const SizedBox());
        await mount(tester, kind);
        expect(
          tester.widget<TextField>(field(primaryField(kind))).controller!.text,
          value,
        );
        expect(tester.widget<FilledButton>(save(kind)).onPressed, isNotNull);
        expect(
          find.byKey(ValueKey('daily-record-saved-${kind.name}')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '${kind.name} backdated Save clears input and returns to today',
      (tester) async {
        await mount(tester, kind);
        final yesterday = today.subtract(const Duration(days: 1));
        await chooseDay(tester, kind, yesterday);
        await fill(tester, kind);
        await tester.tap(save(kind));
        await tester.pumpAndSettle();
        final dateKey = kind == QuickInputKind.sampling
            ? 'sample_date'
            : kind == QuickInputKind.harvest
            ? 'harvest_date'
            : 'report_date';
        expect((await rows(kind)).single[dateKey], seedDate(yesterday));
        await assertBlank(tester, kind);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '${kind.name} changing a completed draft date preserves measurements',
      (tester) async {
        await mount(tester, kind);
        await fill(tester, kind);
        final value = tester
            .widget<TextField>(field(primaryField(kind)))
            .controller!
            .text;
        final yesterday = today.subtract(const Duration(days: 1));
        await chooseDay(tester, kind, yesterday);
        expect(
          tester.widget<TextField>(field(primaryField(kind))).controller!.text,
          value,
        );
        await tester.tap(save(kind));
        await tester.pumpAndSettle();
        expect(await rows(kind), hasLength(1));
        await assertBlank(tester, kind);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('${kind.name} midnight replaces saved today with the new day', (
      tester,
    ) async {
      var clock = DateTime.utc(today.year, today.month, today.day, 18, 29, 59);
      await mount(tester, kind, now: () => clock);
      await fill(tester, kind);
      await tester.tap(save(kind));
      await tester.pumpAndSettle();
      clock = clock.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(
        find.text(
          DateFormat('dd MMMM yyyy').format(today.add(const Duration(days: 1))),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(field(primaryField(kind))).controller!.text,
        isEmpty,
      );
      expect(await rows(kind), hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Edit sampling changes the same daily measurement', (
    tester,
  ) async {
    await mount(tester, QuickInputKind.sampling);
    await fill(tester, QuickInputKind.sampling);
    await tester.tap(save(QuickInputKind.sampling));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-daily-sampling')));
    await tester.pumpAndSettle();
    await tester.enterText(field('count per kg'), '90');
    await tester.tap(save(QuickInputKind.sampling));
    await tester.pumpAndSettle();
    expect((await rows(QuickInputKind.sampling)).single['count_value'], 90);
    expect(
      tester.widget<TextField>(field('count per kg')).controller!.text,
      '90',
    );
    expect(tester.takeException(), isNull);
  });
  for (final kind in [QuickInputKind.vibrio]) {
    testWidgets(
      '${kind.name} edits the saved report without creating another',
      (tester) async {
        await mount(tester, kind);
        await fill(tester, kind);
        await tester.tap(save(kind));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('save-daily-vibrio')));
        await tester.pumpAndSettle();
        await fill(tester, kind);
        if (kind == QuickInputKind.harvest) {
          await tester.drag(find.byType(ListView), const Offset(0, 2000));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Full harvest'));
        }
        await tester.tap(save(kind));
        await tester.pumpAndSettle();
        expect(await rows(kind), hasLength(1));
        expect(
          (await rows(kind)).map((row) => row['id']).toSet(),
          hasLength(1),
        );
        await tester.pumpWidget(const SizedBox());
        await mount(tester, kind);
        if (kind == QuickInputKind.harvest) {
          expect(
            tester
                .widget<SegmentedButton<bool>>(
                  find.byType(SegmentedButton<bool>),
                )
                .selected,
            {false},
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
