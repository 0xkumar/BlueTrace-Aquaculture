// Preview-only design exploration. Does not alter any app screen or route.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/role_nav.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _muted = TextStyle(
  fontFamily: 'Noto Sans',
  fontSize: 12,
  height: 1.4,
  color: AquaColors.muted,
);

class _SimplePondsConcept extends StatelessWidget {
  const _SimplePondsConcept();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 0),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 12, 0),
            child: Row(
              children: [
                IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.arrow_back, size: 22),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 44),
                  padding: const EdgeInsets.only(right: 12),
                ),
                const Expanded(
                  child: Text(
                    'Your Ponds',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AquaColors.ink,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    'Add Pond',
                    style: CompactRecordControls.label.copyWith(
                      color: AquaColors.brand,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Text('5 ponds across 2 farms', style: _muted),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: SizedBox(
              height: 42,
              child: TextField(
                readOnly: true,
                style: CompactRecordControls.value,
                decoration: CompactRecordControls.input('Search pond or farm')
                    .copyWith(
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: AquaColors.muted,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 38,
                        minHeight: 42,
                      ),
                      filled: true,
                      fillColor: AquaColors.background,
                    ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Row(
              children: [
                for (final filter in [
                  'All 5',
                  'Running 2',
                  'Ready 1',
                  'Closed 2',
                ]) ...[
                  Expanded(child: _Filter(filter, selected: filter == 'All 5')),
                  if (filter != 'Closed 2') const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: const [
                _FarmHeader('Blue Farm', '3 ponds'),
                _RunningPond(
                  name: 'Test 1',
                  doc: 67,
                  due: true,
                  feed: '42 kg',
                  count: '75 / kg',
                  biomass: '1.8 t',
                ),
                _RunningPond(
                  name: 'Test 2',
                  doc: 48,
                  due: false,
                  feed: '32 kg',
                  count: '90 / kg',
                  biomass: '1.3 t',
                ),
                _ReadyPond(),
                SizedBox(height: 17),
                _FarmHeader('Coastal Farm', '2 ponds'),
                _ClosedPond('Pond 1', '3.0 acres'),
                _ClosedPond('Pond 2', '2.1 acres'),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Filter extends StatelessWidget {
  const _Filter(this.label, {required this.selected});
  final String label;
  final bool selected;
  @override
  Widget build(BuildContext context) => Container(
    height: 32,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: selected ? AquaColors.brand : Colors.white,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: selected ? AquaColors.brand : AquaColors.line),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        color: selected ? Colors.white : AquaColors.muted,
      ),
    ),
  );
}

class _FarmHeader extends StatelessWidget {
  const _FarmHeader(this.name, this.count);
  final String name, count;
  @override
  Widget build(BuildContext context) => Container(
    color: AquaColors.background,
    padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
    child: Row(
      children: [
        const Icon(
          Icons.location_on_outlined,
          color: AquaColors.brand,
          size: 15,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            name,
            style: CompactRecordControls.label.copyWith(
              color: AquaColors.brandStrong,
            ),
          ),
        ),
        Text(count, style: _muted),
      ],
    ),
  );
}

class _RunningPond extends StatelessWidget {
  const _RunningPond({
    required this.name,
    required this.doc,
    required this.due,
    required this.feed,
    required this.count,
    required this.biomass,
  });
  final String name, feed, count, biomass;
  final int doc;
  final bool due;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 18),
    padding: const EdgeInsets.symmetric(vertical: 13),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              name,
              style: CompactRecordControls.label.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Text('DOC $doc', style: _muted),
            const Spacer(),
            _Status(due ? 'Count due' : 'Data current', due: due),
            const SizedBox(width: 5),
            const Icon(Icons.chevron_right, size: 19, color: AquaColors.muted),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          children: [
          _InlineMetric('Today feed', feed),
            const SizedBox(width: 12),
            _InlineMetric('Count', count),
            const SizedBox(width: 12),
            _InlineMetric('Est. biomass', biomass),
          ],
        ),
      ],
    ),
  );
}

class _InlineMetric extends StatelessWidget {
  const _InlineMetric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => RichText(
    text: TextSpan(
      style: _muted.copyWith(fontSize: 11.5),
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: value,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AquaColors.ink,
          ),
        ),
      ],
    ),
  );
}

class _Status extends StatelessWidget {
  const _Status(this.label, {this.due = false, this.neutral = false});
  final String label;
  final bool due, neutral;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(
      color: neutral
          ? AquaColors.surfaceLow
          : due
          ? AquaColors.warningSoft
          : AquaColors.successSoft,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 10,
        height: 1.25,
        fontWeight: FontWeight.w500,
        color: neutral
            ? AquaColors.muted
            : due
            ? AquaColors.warning
            : AquaColors.success,
      ),
    ),
  );
}

class _ReadyPond extends StatelessWidget {
  const _ReadyPond();
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 18),
    padding: const EdgeInsets.symmetric(vertical: 13),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Test 3',
                style: CompactRecordControls.label.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              const Text('Ready for stocking · 2.0 acres', style: _muted),
            ],
          ),
        ),
        Text(
          'Start Cycle',
          style: CompactRecordControls.label.copyWith(color: AquaColors.brand),
        ),
        const SizedBox(width: 5),
        const Icon(Icons.arrow_forward, size: 16, color: AquaColors.brand),
      ],
    ),
  );
}

class _ClosedPond extends StatelessWidget {
  const _ClosedPond(this.name, this.area);
  final String name, area;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 18),
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AquaColors.line)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Text(
              name,
              style: CompactRecordControls.label.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Text(area, style: _muted),
            const Spacer(),
            const _Status('Closed', neutral: true),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Icon(Icons.history, size: 15, color: AquaColors.muted),
            const SizedBox(width: 5),
            Text(
              'View history',
              style: CompactRecordControls.value.copyWith(fontSize: 12),
            ),
            const Spacer(),
            Text(
              'Start Cycle',
              style: CompactRecordControls.label.copyWith(
                fontSize: 12,
                color: AquaColors.brand,
              ),
            ),
            const SizedBox(width: 5),
            const Icon(Icons.arrow_forward, size: 15, color: AquaColors.brand),
          ],
        ),
      ],
    ),
  );
}


void main() {
  testWidgets(
    'capture Your Ponds simple list design B',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
                ).readAsBytes(),
              ),
            ),
          );
        }
        await fonts.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytes(),
              ),
            ),
          );
        await icons.load();
      });
      final capture = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: capture,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AquaTheme.light,
            home: const _SimplePondsConcept(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Pond 2').hitTestable(), findsOneWidget);
      await tester.runAsync(() async {
        final image =
            await (capture.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('../../preview/your-ponds-design')
          ..createSync(recursive: true);
        await File(
          '${dir.path}/b-simple-list.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    },
    skip: Platform.environment['BLUETRACE_CAPTURE_YOUR_PONDS_B'] != '1',
  );
}
