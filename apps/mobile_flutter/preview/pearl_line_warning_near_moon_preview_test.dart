// Preview only. Production widget and APK are unchanged.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:aqualedger_mobile/features/farmer/lunar_phase_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

const _moonText = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);
const _folder = '../../preview/pearl-line-warning-near-moon-20261211';
bool _fontsReady = false;

Future<void> _capture(
  WidgetTester t,
  String name,
  DateTime now, {
  double width = 390,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (!_fontsReady) {
    await t.runAsync(() async {
      for (final (family, asset) in [
        ('Manrope', 'assets/fonts/Manrope-Variable.ttf'),
        ('Noto Sans Telugu', 'assets/fonts/NotoSansTelugu-Bold.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Moon Phase',
                        style: _moonText.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _PearlLineCard(snapshot: snapshot),
                    ],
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
    find.byKey(const ValueKey('preview-care-warning')),
    snapshot.showMoultingReminder ? findsOneWidget : findsNothing,
  );
  expect(find.text(snapshot.today.tithi), findsNothing);
  await t.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_folder)..createSync(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
  await t.pumpWidget(const SizedBox.shrink());
}

void main() {
  final care = DateTime(2026, 12, 17, 4, 30);
  final regular = DateTime(2026, 12, 13, 12);
  for (final (name, now, width, scale) in [
    ('with-care-reminder', care, 390.0, 1.0),
    ('without-care-reminder', regular, 390.0, 1.0),
    ('amavasya-reminder', DateTime(2026, 12, 9, 6), 390.0, 1.0),
    ('narrow-320', care, 320.0, 1.0),
    ('large-text-320', care, 320.0, 2.0),
  ]) {
    testWidgets('Date, warning and Telugu rail preview $name', (t) async {
      await _capture(t, name, now, width: width, scale: scale);
    });
  }
}

class _PearlLineCard extends StatelessWidget {
  const _PearlLineCard({required this.snapshot});
  final LunarSnapshot snapshot;

  Widget _titleAndReminder() => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Today: ${DateFormat('d MMM yyyy').format(snapshot.today.at)}',
          style: _moonText.copyWith(
            fontSize: 11,
            height: 1.5,
            color: AquaColors.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: box.maxWidth < 200 ? 10 : 23,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            Text(
              snapshot.today.tithiTelugu,
              locale: const Locale('te'),
              style: const TextStyle(
                fontFamily: 'Noto Sans Telugu',
                fontSize: 24,
                height: 1.45,
                fontWeight: FontWeight.w700,
                color: AquaColors.brand,
              ),
            ),
            if (snapshot.showMoultingReminder)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.warning_amber_rounded,
                        key: ValueKey('preview-care-warning'),
                        color: AquaColors.warning,
                        size: 11,
                        semanticLabel: 'Moulting care reminder',
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      "It's Moulting Time,\nTake proper care",
                      style: _moonText.copyWith(
                        color: AquaColors.muted,
                        fontSize: 8.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final moon = LunarPhaseImage(
      phaseDegrees: snapshot.today.phaseDegrees,
      semanticLabel: 'Moon image for ${snapshot.today.tithi}',
      size: large ? 56 : 64,
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [moon, const SizedBox(height: 12), _titleAndReminder()],
      );
    }
    return Row(
      children: [
        Expanded(child: _titleAndReminder()),
        const SizedBox(width: 16),
        moon,
      ],
    );
  }

  Widget _event(BuildContext context) {
    final event = snapshot.moultingEvent;
    final detail = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: event.nameTelugu,
            style: const TextStyle(
              fontFamily: 'Noto Sans Telugu',
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
              color: AquaColors.brand,
            ),
          ),
          TextSpan(text: ' on ${DateFormat('d MMM').format(event.at)}'),
        ],
      ),
      key: const ValueKey('moon-moulting-date'),
      style: _moonText.copyWith(
        fontSize: 12,
        height: 1.7,
        color: AquaColors.muted,
      ),
    );
    final count = Text(
      event.daysLeft == 0
          ? 'Today'
          : '${event.daysLeft} ${event.daysLeft == 1 ? 'day' : 'days'} left',
      style: _moonText.copyWith(
        fontSize: 13,
        height: 1.5,
        color: AquaColors.brand,
        fontWeight: FontWeight.w800,
      ),
    );
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return KeyedSubtree(
      key: const ValueKey('moon-event-countdown'),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [detail, const SizedBox(height: 6), count],
            )
          : Row(
              children: [
                Expanded(child: detail),
                const SizedBox(width: 12),
                count,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('pearl-moon-card'),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AquaColors.line),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 17, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context),
          const SizedBox(height: 18),
          _TithiRail(snapshot: snapshot),
          const SizedBox(height: 14),
          const Divider(height: 1, thickness: 1),
          const SizedBox(height: 11),
          _event(context),
        ],
      ),
    ),
  );
}

class _TithiRail extends StatelessWidget {
  const _TithiRail({required this.snapshot});
  final LunarSnapshot snapshot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final vertical = box.maxWidth < 290 || scale > 1.3;
      Widget day(int index) {
        final current = index == 1;
        final labelText = const ['Yesterday', 'Today', 'Tomorrow'][index];
        final label = Text(
          labelText,
          style: _moonText.copyWith(
            fontSize: 11.5,
            height: 1.5,
            fontWeight: current ? FontWeight.w800 : FontWeight.w500,
            color: current ? AquaColors.brand : AquaColors.muted,
          ),
        );
        final tithi = Text(
          snapshot.readings[index].tithiTelugu,
          style: _moonText.copyWith(
            fontFamily: 'Noto Sans Telugu',
            fontSize: 12.5,
            height: 1.7,
            fontWeight: current ? FontWeight.w800 : FontWeight.w600,
            color: current ? AquaColors.brand : AquaColors.ink,
          ),
        );
        final content = vertical
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: scale > 1.3
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 3), tithi],
                      )
                    : Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 12),
                          Flexible(child: tithi),
                        ],
                      ),
              )
            : Column(
                children: [
                  label,
                  const SizedBox(height: 5),
                  tithi,
                  const SizedBox(height: 7),
                  Container(
                    key: current
                        ? const ValueKey('moon-today-underline')
                        : null,
                    width: 18,
                    height: 2,
                    color: current ? AquaColors.brand : Colors.transparent,
                  ),
                ],
              );
        return KeyedSubtree(
          key: ValueKey('moon-tithi-$labelText'),
          child: content,
        );
      }

      if (vertical) {
        return Column(
          children: [for (var index = 0; index < 3; index++) day(index)],
        );
      }
      return IntrinsicHeight(
        child: Row(
          children: [
            for (var index = 0; index < 3; index++) Expanded(child: day(index)),
          ],
        ),
      );
    },
  );
}
