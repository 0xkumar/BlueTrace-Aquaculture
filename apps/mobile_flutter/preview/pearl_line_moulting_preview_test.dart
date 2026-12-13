// Approval mockups only. No production calendar, widget or APK is changed.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'moon_phase_design_options.dart';

const _folder = '../../preview/pearl-line-moulting-refinement-20261211';
const _copy = "It's Moulting Time, Take proper care";
const _type = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);

class _Footer extends StatelessWidget {
  const _Footer({required this.name, required this.at, required this.now});
  final String name;
  final DateTime at, now;

  @override
  Widget build(BuildContext context) {
    final days = DateTime.utc(
      at.year,
      at.month,
      at.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final detail = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: name,
            style: const TextStyle(
              fontFamily: 'Noto Sans Telugu',
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
              color: AquaColors.brand,
            ),
          ),
          TextSpan(text: ' on ${DateFormat('d MMM').format(at)}'),
        ],
      ),
      style: _type.copyWith(fontSize: 12, height: 1.7, color: AquaColors.muted),
    );
    final count = Text(
      days == 0 ? 'Today' : '$days ${days == 1 ? 'day' : 'days'} left',
      style: _type.copyWith(
        fontSize: 13,
        height: 1.5,
        color: AquaColors.brand,
        fontWeight: FontWeight.w800,
      ),
    );
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [detail, const SizedBox(height: 6), count],
      );
    }
    return Row(
      children: [
        Expanded(child: detail),
        const SizedBox(width: 12),
        count,
      ],
    );
  }
}

// Derive the fixture's entry date using the existing lunar model, keeping
// the dates consistent with the pictured moon. This is not app functionality.
DateTime _tithiEntry(DateTime start, int number) {
  var left = start;
  for (var hour = 0; hour < 32 * 24; hour++) {
    var right = left.add(const Duration(hours: 1));
    if (LunarCalendar.readingAt(right).tithiNumber == number) {
      while (right.difference(left).inSeconds > 1) {
        final middle = left.add(
          Duration(microseconds: right.difference(left).inMicroseconds ~/ 2),
        );
        if (LunarCalendar.readingAt(middle).tithiNumber == number) {
          right = middle;
        } else {
          left = middle;
        }
      }
      return right;
    }
    left = right;
  }
  throw StateError('No matching tithi in the fixture range');
}

bool _fontsReady = false;
Future<void> _capture(
  WidgetTester t, {
  required String file,
  required String eventName,
  required DateTime now,
  required DateTime eventAt,
  double width = 390,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (!_fontsReady) {
    await t.runAsync(() async {
      for (final (family, font) in [
        ('Manrope', 'Manrope-Variable.ttf'),
        ('Noto Sans Telugu', 'NotoSansTelugu-Bold.ttf'),
      ]) {
        await (FontLoader(
          family,
        )..addFont(rootBundle.load('assets/fonts/$font'))).load();
      }
    });
    _fontsReady = true;
  }
  final snapshot = LunarCalendar.snapshotAt(now);
  final boundary = GlobalKey();
  await t.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      debugShowCheckedModeBanner: false,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: RepaintBoundary(
              key: boundary,
              child: ColoredBox(
                color: AquaColors.background,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MoonConceptPreview(
                    concept: MoonConcept.pearlLine,
                    snapshot: snapshot,
                    reminderText: _copy,
                    eventPreview: _Footer(
                      name: eventName,
                      at: eventAt,
                      now: now,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.runAsync(
    () => precacheImage(
      const AssetImage('assets/images/moon-albedo-nasa.jpg'),
      t.element(find.byType(Scaffold)),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  expect(
    find.text(_copy),
    snapshot.showMoultingReminder ? findsOneWidget : findsNothing,
  );
  expect(find.textContaining('Observe carefully'), findsNothing);
  expect(
    find.textContaining('$eventName on ', findRichText: true),
    findsOneWidget,
  );
  await t.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_folder)..createSync(recursive: true);
    await File(
      '${dir.path}/$file.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
  await t.pumpWidget(const SizedBox.shrink());
}

void main() {
  final ashtamiNow = DateTime.utc(2026, 12, 15, 23);
  final ashtamiAt = _tithiEntry(ashtamiNow, 8);
  final navamiNow = DateTime.utc(2026, 12, 16, 23);
  final navamiAt = _tithiEntry(navamiNow, 9);
  final fullNow = DateTime.utc(2026, 12, 23, 1, 28);
  final fullAt = LunarCalendar.phaseAfter(fullNow, fullMoon: true);
  final newNow = DateTime.utc(2026, 12, 8, 12);
  final newAt = LunarCalendar.phaseAfter(newNow, fullMoon: false);
  for (final (file, name, now, at, width, scale) in [
    ('pearl-line-ashtami', 'అష్టమి', ashtamiNow, ashtamiAt, 390.0, 1.0),
    ('pearl-line-navami', 'నవమి', navamiNow, navamiAt, 390.0, 1.0),
    ('pearl-line-pournami', 'పౌర్ణమి', fullNow, fullAt, 390.0, 1.0),
    ('pearl-line-amavasya', 'అమావాస్య', newNow, newAt, 390.0, 1.0),
    ('pearl-line-320', 'అష్టమి', ashtamiNow, ashtamiAt, 320.0, 1.0),
    ('pearl-line-large-text', 'అష్టమి', ashtamiNow, ashtamiAt, 320.0, 2.0),
  ]) {
    testWidgets('Pearl Line new wording and $name footer at $width / $scale', (
      t,
    ) async {
      await _capture(
        t,
        file: file,
        eventName: name,
        now: now,
        eventAt: at,
        width: width,
        scale: scale,
      );
    });
  }
}
