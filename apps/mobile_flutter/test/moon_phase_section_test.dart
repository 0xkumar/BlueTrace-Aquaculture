import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:aqualedger_mobile/features/farmer/compact_farmer_home.dart';
import 'package:aqualedger_mobile/features/farmer/lunar_phase_image.dart';
import 'package:aqualedger_mobile/features/farmer/moon_phase_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

bool _fontsReady = false;
Future<void> _fonts(WidgetTester t) async {
  if (_fontsReady) return;
  await t.runAsync(() async {
    final loader = FontLoader('Manrope');
    loader.addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await loader.load();
    final telugu = FontLoader('Noto Sans Telugu');
    telugu.addFont(rootBundle.load('assets/fonts/NotoSansTelugu-Bold.ttf'));
    await telugu.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  _fontsReady = true;
}

Future<GlobalKey> _mount(
  WidgetTester t, {
  required DateTime Function() clock,
  double width = 390,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(() => t.pumpWidget(const SizedBox.shrink()));
  await _fonts(t);
  final boundary = GlobalKey();
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AquaTheme.light,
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
                  child: MoonPhaseSection(clock: clock),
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
      t.element(find.byType(MoonPhaseSection)),
    ),
  );
  await t.pumpAndSettle();
  return boundary;
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_MOON'] != '1') return;
  await t.runAsync(() async {
    final render =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory(
      '../../preview/pearl-line-warning-implemented-20261211',
    );
    folder.createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  for (final (name, date, width, scale) in [
    ('with-care-reminder', DateTime(2026, 12, 17, 4, 30), 390.0, 1.0),
    ('without-care-reminder', DateTime(2026, 12, 13, 12), 390.0, 1.0),
    ('amavasya-reminder', DateTime(2026, 12, 9, 6), 390.0, 1.0),
    ('narrow-320', DateTime(2026, 12, 17, 4, 30), 320.0, 1.0),
    ('large-text-320', DateTime(2026, 12, 17, 4, 30), 320.0, 2.0),
  ]) {
    testWidgets('Production matches approved Pearl Line $name pixels', (
      t,
    ) async {
      final boundary = await _mount(
        t,
        clock: () => date,
        width: width,
        scale: scale,
      );
      await _capture(t, boundary, 'approved-$name');
      final comparison = await t.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final actual = await render.toImage(pixelRatio: 2);
        final original = await File(
          '../../preview/pearl-line-warning-near-moon-20261211/$name.png',
        ).readAsBytes();
        final codec = await ui.instantiateImageCodec(original);
        final frame = await codec.getNextFrame();
        final expected = frame.image;
        final sameDimensions =
            actual.width == expected.width && actual.height == expected.height;
        var differentBytes = -1;
        if (sameDimensions) {
          final a = (await actual.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List();
          final b = (await expected.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List();
          differentBytes = 0;
          for (var i = 0; i < a.length; i++) {
            if (a[i] != b[i]) differentBytes++;
          }
        }
        final dimensions =
            '${actual.width}x${actual.height} vs ${expected.width}x${expected.height}';
        actual.dispose();
        expected.dispose();
        codec.dispose();
        return (sameDimensions, differentBytes, dimensions);
      });
      expect(comparison!.$1, isTrue, reason: comparison.$3);
      expect(
        comparison.$2,
        0,
        reason: 'Match the actual approved native preview exactly',
      );
    });
  }

  testWidgets('Rendered illumination changes sides without an exterior ring', (
    t,
  ) async {
    for (final (date, waxing) in [
      (DateTime.utc(2026, 12, 17, 5, 42), true),
      (DateTime.utc(2026, 12, 30, 18, 59), false),
    ]) {
      await _mount(t, clock: () => date);
      final boundaryFinder = find.descendant(
        of: find.byType(LunarPhaseImage),
        matching: find.byType(RepaintBoundary),
      );
      final surface = t.renderObject<RenderRepaintBoundary>(boundaryFinder);
      final data = await t.runAsync(() async {
        final image = await surface.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!;
      });
      double brightness(int from, int to) {
        var sum = 0;
        var count = 0;
        for (var y = 20; y < 44; y++) {
          for (var x = from; x < to; x++) {
            final index = (y * 64 + x) * 4;
            sum +=
                data!.getUint8(index) +
                data.getUint8(index + 1) +
                data.getUint8(index + 2);
            count += 3;
          }
        }
        return sum / count;
      }

      expect(
        data!.getUint8(3),
        0,
        reason: 'No backdrop or ring outside the Moon',
      );
      final left = brightness(12, 28);
      final right = brightness(36, 52);
      expect(waxing ? right : left, greaterThan((waxing ? left : right) * 4));
    }
  });
  for (final (name, date) in [
    ('near-full', DateTime.utc(2026, 12, 23, 1, 28)),
    ('full', DateTime.utc(2026, 12, 24, 12)),
    ('waxing-quarter', DateTime.utc(2026, 12, 17, 5, 42)),
    ('waning-quarter', DateTime.utc(2026, 12, 30, 18, 59)),
    ('new', DateTime.utc(2026, 12, 9, 0, 30)),
    ('pournami', DateTime.utc(2026, 12, 24, 0, 30)),
    ('no-reminder', DateTime.utc(2026, 12, 13, 12)),
    ('ashtami', DateTime.utc(2026, 12, 17, 12)),
  ]) {
    testWidgets('Actual $name imagery and external section heading', (t) async {
      final key = await _mount(t, clock: () => date);
      final card = find.byKey(const ValueKey('pearl-moon-card'));
      final heading = find.byKey(const ValueKey('moon-phase-heading'));
      expect(t.getBottomLeft(heading).dy, lessThan(t.getTopLeft(card).dy));
      expect(
        find.descendant(of: card, matching: find.text('Moon Phase')),
        findsNothing,
      );
      expect(find.text('Moon & Tithi'), findsNothing);
      expect(find.textContaining('Observe carefully'), findsNothing);
      final snapshot = LunarCalendar.snapshotAt(date);
      final image = t.widget<LunarPhaseImage>(find.byType(LunarPhaseImage));
      expect(image.phaseDegrees, snapshot.today.phaseDegrees);
      expect(find.byKey(const ValueKey('moon-telugu-tithi')), findsOneWidget);
      expect(
        find.text('Today: ${DateFormat('d MMM yyyy').format(date)}'),
        findsOneWidget,
      );
      expect(find.text(snapshot.today.tithi), findsNothing);
      expect(find.text(snapshot.today.phaseName), findsNothing);
      expect(
        find.textContaining(
          '${snapshot.moultingEvent.nameTelugu} on ',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.textContaining('illuminated'), findsNothing);
      expect(find.textContaining('local time'), findsNothing);
      expect(
        find.byKey(const ValueKey('moon-moulting-reminder')),
        snapshot.showMoultingReminder ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('moon-care-warning')),
        snapshot.showMoultingReminder ? findsOneWidget : findsNothing,
      );
      if (snapshot.showMoultingReminder) {
        final reminder = t.widget<Text>(
          find.byKey(const ValueKey('moon-moulting-reminder')),
        );
        expect(reminder.semanticsLabel, "It's Moulting Time, Take proper care");
      }
      for (final day in ['Yesterday', 'Today', 'Tomorrow']) {
        expect(find.byKey(ValueKey('moon-tithi-$day')), findsOneWidget);
      }
      expect(find.text('Day after tomorrow'), findsNothing);
      for (var index = 0; index < 3; index++) {
        final day = const ['Yesterday', 'Today', 'Tomorrow'][index];
        final box = find.byKey(ValueKey('moon-tithi-$day'));
        expect(
          find.descendant(of: box, matching: find.byType(Text)),
          findsNWidgets(2),
        );
        expect(
          find.descendant(
            of: box,
            matching: find.text(snapshot.readings[index].tithiTelugu),
          ),
          findsOneWidget,
        );
        final label = t.widget<Text>(
          find.descendant(of: box, matching: find.text(day)),
        );
        expect(
          label.style!.color,
          index == 1 ? AquaColors.brand : AquaColors.muted,
        );
      }
      final yesterday = t.getRect(
        find.byKey(const ValueKey('moon-tithi-Yesterday')),
      );
      final center = t.getRect(find.byKey(const ValueKey('moon-tithi-Today')));
      final tomorrow = t.getRect(
        find.byKey(const ValueKey('moon-tithi-Tomorrow')),
      );
      expect(yesterday.center.dx, lessThan(center.center.dx));
      expect(center.center.dx, lessThan(tomorrow.center.dx));
      expect(
        t.getSize(card).height,
        lessThan(270),
        reason: 'Compact replacement for the previous 303px card',
      );
      expect(
        find.byKey(const ValueKey('moon-today-underline')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await _capture(t, key, 'card-$name-390');
    });
  }

  for (final (width, scale) in [
    (320.0, 1.0),
    (360.0, 1.0),
    (320.0, 2.0),
    (768.0, 1.0),
  ]) {
    testWidgets('Complete day labels fit $width at text scale $scale', (
      t,
    ) async {
      final key = await _mount(
        t,
        width: width,
        scale: scale,
        clock: () => DateTime.utc(2026, 12, 22, 1, 28),
      );
      expect(t.takeException(), isNull);
      final card = t.getRect(find.byKey(const ValueKey('pearl-moon-card')));
      for (final text in [
        'Yesterday',
        'Today',
        'Tomorrow',
        'చతుర్దశి',
        "It's Moulting Time,\nTake proper care",
      ]) {
        final found = find.text(text);
        expect(found, findsWidgets);
        for (final element in found.evaluate()) {
          final render = element.renderObject as RenderBox;
          final rect = render.localToGlobal(Offset.zero) & render.size;
          expect(rect.left, greaterThanOrEqualTo(card.left));
          expect(rect.right, lessThanOrEqualTo(card.right));
          expect(rect.bottom, lessThanOrEqualTo(card.bottom));
        }
      }
      for (final label in ['Yesterday', 'Today', 'Tomorrow']) {
        final box = find.byKey(ValueKey('moon-tithi-$label'));
        final texts = find.descendant(of: box, matching: find.byType(Text));
        for (final element in texts.evaluate()) {
          final text = element.widget as Text;
          final paragraph = element.renderObject! as RenderParagraph;
          final lines = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.data!.length),
          );
          expect(
            lines.map((line) => line.top).toSet(),
            hasLength(1),
            reason:
                '$label: ${text.data} must stay on one line at $width / $scale',
          );
        }
      }
      await _capture(t, key, 'card-${width.toInt()}-scale-$scale');
    });
  }

  testWidgets(
    'Minute rollover and app resume recalculate the date and tithis',
    (t) async {
      var now = DateTime.utc(2026, 12, 8, 23, 59, 58);
      await _mount(t, clock: () => now);
      expect(find.text('Today: 8 Dec 2026'), findsOneWidget);
      expect(
        find.textContaining('1 day left', findRichText: true),
        findsOneWidget,
      );
      now = DateTime.utc(2026, 12, 9);
      await t.pump(const Duration(seconds: 2));
      expect(find.text('Today: 9 Dec 2026'), findsOneWidget);
      expect(
        find.textContaining('days left', findRichText: true),
        findsNothing,
      );
      expect(find.text('Today'), findsNWidgets(2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime.utc(2026, 12, 25, 12);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.text('Today: 25 Dec 2026'), findsOneWidget);
      expect(
        find.textContaining('అష్టమి on ', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('5 days left'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Home places Moon Phase after the existing Harvest Support banner',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(() => t.pumpWidget(const SizedBox.shrink()));
      await t.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: CompactFarmerHome(
            identity: null,
            totals: null,
            loading: false,
            failed: false,
            onRefresh: () async {},
            onRetry: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      final section = find.byKey(const ValueKey('home-moon-phase-section'));
      await t.scrollUntilVisible(
        section,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('compact-home-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final harvest = t.getRect(
        find.byKey(const ValueKey('home-harvest-banner')),
      );
      final moon = t.getRect(section);
      expect(moon.top, closeTo(harvest.bottom + 16, .1));
      expect(t.takeException(), isNull);
    },
  );
}
