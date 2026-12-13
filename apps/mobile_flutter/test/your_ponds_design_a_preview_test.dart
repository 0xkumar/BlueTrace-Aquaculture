// Design preview only. This isolated capture does not change any app page.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/role_nav.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _small = TextStyle(
  fontSize: 11,
  height: 1.4,
  color: AquaColors.muted,
  fontWeight: FontWeight.w400,
);

class _YourPondsConceptA extends StatelessWidget {
  const _YourPondsConceptA({this.closed = false});
  final bool closed;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () {},
        icon: const Icon(Icons.arrow_back, size: 22),
      ),
      titleSpacing: 0,
      title: const Text(
        'Your Ponds',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {},
          icon: const Icon(Icons.add, size: 18),
          label: Text('Add pond', style: CompactRecordControls.label),
        ),
        const SizedBox(width: 7),
      ],
    ),
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 0),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      children: [
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AquaColors.line),
          ),
          child: Row(
            children: [
              const Icon(Icons.search, size: 20, color: AquaColors.muted),
              const SizedBox(width: 8),
              Text(
                'Find a pond',
                style: CompactRecordControls.value.copyWith(
                  color: AquaColors.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _Filter('All', 5, selected: !closed),
            const SizedBox(width: 6),
            const _Filter('Running', 2),
            const SizedBox(width: 6),
            const _Filter('Ready', 1),
            const SizedBox(width: 6),
            _Filter('Closed', 2, selected: closed),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Icon(
              Icons.location_on_outlined,
              size: 15,
              color: AquaColors.brand,
            ),
            const SizedBox(width: 5),
            Text(
              closed ? 'Coastal Farm' : 'Blue Farm',
              style: CompactRecordControls.label.copyWith(
                color: AquaColors.brandStrong,
              ),
            ),
            const Spacer(),
            Text(closed ? '2 closed ponds' : '3 ponds', style: _small),
          ],
        ),
        const SizedBox(height: 10),
        if (closed) ...[
          const _ClosedPond(name: 'Pond 1', dates: '3 Jun – 6 Oct 2026'),
          const SizedBox(height: 10),
          const _ClosedPond(name: 'Pond 2', dates: '12 May – 25 Sep 2026'),
          const SizedBox(height: 16),
          const Text(
            'Your previous crop records stay available in pond history.',
            style: _small,
          ),
        ] else ...[
          const _RunningPond(
            name: 'Test 1',
            doc: 67,
            status: 'Count due · 10 days old',
            warning: true,
            feed: '42.0 kg',
            count: '75 / kg',
            biomass: '1.8 t est.',
          ),
          const SizedBox(height: 10),
          const _RunningPond(
            name: 'Test 2',
            doc: 48,
            status: 'Data current · updated today',
            feed: '32.0 kg',
            count: '90 / kg',
            biomass: '1.3 t est.',
          ),
          const SizedBox(height: 10),
          const _ReadyPond(),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AquaColors.line),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.history, size: 19, color: AquaColors.muted),
                const SizedBox(width: 8),
                Text('Coastal Farm', style: CompactRecordControls.label),
                const SizedBox(width: 7),
                const Text('2 closed', style: _small),
                const Spacer(),
                const Text('View history', style: _small),
                const SizedBox(width: 7),
                const Icon(
                  Icons.keyboard_arrow_down,
                  size: 19,
                  color: AquaColors.muted,
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _Filter extends StatelessWidget {
  const _Filter(this.name, this.count, {this.selected = false});
  final String name;
  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? AquaColors.brand : Colors.white,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: selected ? AquaColors.brand : AquaColors.line,
        ),
      ),
      child: Text(
        '$name $count',
        style: CompactRecordControls.value.copyWith(
          fontSize: 11,
          color: selected ? Colors.white : AquaColors.muted,
        ),
      ),
    ),
  );
}

class _RunningPond extends StatelessWidget {
  const _RunningPond({
    required this.name,
    required this.doc,
    required this.status,
    required this.feed,
    required this.count,
    required this.biomass,
    this.warning = false,
  });
  final String name, status, feed, count, biomass;
  final int doc;
  final bool warning;

  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              name,
              style: CompactRecordControls.label.copyWith(fontSize: 14),
            ),
            const SizedBox(width: 8),
            const _StateLabel('Running', AquaColors.success),
            const Spacer(),
            Text('DOC $doc', style: CompactRecordControls.label),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            const Text('Vannamei', style: _small),
            const Text('  ·  ', style: _small),
            Expanded(
              child: Text(
                status,
                style: _small.copyWith(
                  color: warning ? AquaColors.warning : AquaColors.muted,
                ),
              ),
            ),
            if (warning)
              const Icon(
                Icons.info_outline,
                size: 14,
                color: AquaColors.warning,
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _Metric('Today feed', feed),
            _Metric('Latest count', count),
            _Metric('Biomass', biomass),
          ],
        ),
        const SizedBox(height: 11),
        const Divider(height: 1, thickness: 1, color: AquaColors.line),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _Action(
                warning ? 'Update records' : '+ Add feed',
                filled: false,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(child: _Action('Open pond')),
          ],
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _small),
        const SizedBox(height: 2),
        Text(value, style: CompactRecordControls.label),
      ],
    ),
  );
}

class _ReadyPond extends StatelessWidget {
  const _ReadyPond();

  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Test 3',
              style: CompactRecordControls.label.copyWith(fontSize: 14),
            ),
            const SizedBox(width: 8),
            const _StateLabel('Ready to stock', AquaColors.brand),
            const Spacer(),
            const Text('2.0 acres', style: _small),
          ],
        ),
        const SizedBox(height: 5),
        const Text('Add stocking details to begin this crop.', style: _small),
        const SizedBox(height: 12),
        const _Action('+ Start Cycle', filled: false),
      ],
    ),
  );
}

class _ClosedPond extends StatelessWidget {
  const _ClosedPond({required this.name, required this.dates});
  final String name, dates;

  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              name,
              style: CompactRecordControls.label.copyWith(fontSize: 14),
            ),
            const SizedBox(width: 8),
            const _StateLabel('Closed', AquaColors.muted),
          ],
        ),
        const SizedBox(height: 6),
        Text('Previous cycle: $dates', style: _small),
        const SizedBox(height: 15),
        const Row(
          children: [
            Expanded(child: _Action('View history', filled: false)),
            SizedBox(width: 10),
            Expanded(child: _Action('Start Cycle')),
          ],
        ),
      ],
    ),
  );
}

class _StateLabel extends StatelessWidget {
  const _StateLabel(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: _small.copyWith(fontSize: 10, color: color)),
  );
}

class _Action extends StatelessWidget {
  const _Action(this.text, {this.filled = true});
  final String text;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: filled ? AquaColors.brand : Colors.white,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: filled ? AquaColors.brand : AquaColors.line),
    ),
    child: Text(
      text,
      style: CompactRecordControls.label.copyWith(
        color: filled ? Colors.white : AquaColors.brand,
      ),
    ),
  );
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AquaColors.line),
    ),
    child: child,
  );
}

Future<void> _fonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final text = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      text.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await text.load();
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
}

void main() {
  for (final closed in [false, true]) {
    testWidgets(
      'capture Your Ponds compact card design ${closed ? 'closed' : 'all'}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _fonts(tester);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AquaTheme.light,
              home: _YourPondsConceptA(closed: closed),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('../../preview/your-ponds-design')
            ..createSync(recursive: true);
          final name = closed ? 'a-closed-ponds' : 'a-compact-cards';
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_YOUR_PONDS_A'] != '1',
    );
  }
}
