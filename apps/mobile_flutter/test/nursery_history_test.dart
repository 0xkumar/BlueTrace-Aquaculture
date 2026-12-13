import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_nursery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

NurseryTransfer _transfer({
  String id = 'one',
  String source = 'pond-a',
  String target = 'pond-b',
  DateTime? day,
  bool measured = true,
}) => NurseryTransfer(
  id: id,
  sourcePondId: source,
  destinationPondId: target,
  sourcePondName: source == 'pond-a' ? 'Nursery A' : 'Grow-out Pond B',
  destinationPondName: target == 'pond-b' ? 'Grow-out Pond B' : 'Pond C',
  shiftDate: day ?? DateTime(2026, 10, 22),
  createdAt: day ?? DateTime(2026, 10, 22),
  plShifted: 100000,
  inheritedFeedKg: 180.5,
  shiftedWeightKg: measured ? 250 : null,
  shrimpSizeValue: measured ? 2.5 : null,
  shrimpSizeUnit: measured ? 'g' : null,
  costCarriedRupees: measured ? 24500 : null,
  docOnShiftDate: measured ? 25 : null,
);

void main() {
  Future<GlobalKey> pump(
    WidgetTester tester,
    List<NurseryTransfer> records, {
    String pond = 'pond-b',
    double width = 390,
    double scale = 1,
    bool fonts = false,
  }) async {
    tester.view.physicalSize = Size(width, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (fonts) {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final w in ['Regular', 'Bold']) {
          font.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/NotoSans-$w.ttf',
                ).readAsBytes(),
              ),
            ),
          );
        }
        await font.load();
        await (FontLoader('MaterialIcons')..addFont(
              Future.value(
                ByteData.sublistView(
                  await File(
                    '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                  ).readAsBytes(),
                ),
              ),
            ))
            .load();
      });
    }
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            appBar: AppBar(title: const Text('Nursery Shifting')),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pond History · Grow-out Pond B',
                    style: TextStyle(fontSize: 13, color: AquaColors.muted),
                  ),
                  const SizedBox(height: 14),
                  PondNurseryHistoryCards(pondId: pond, records: records),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return key;
  }

  testWidgets(
    'incoming diagram labels this pond and shows saved measures and cost',
    (tester) async {
      await pump(tester, [_transfer()]);
      for (final value in [
        'Received from nursery',
        'Nursery A',
        'Grow-out Pond B',
        'Destination · This pond',
        '1,00,000',
        '250 kg',
        '2.5 g / shrimp',
        '180.5 kg',
        'DOC 25',
        'Cost carried in',
      ]) {
        expect(
          value == 'DOC 25' ? find.textContaining(value) : find.text(value),
          findsOneWidget,
        );
      }
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    },
  );
  testWidgets(
    'outgoing labels and newest transfer first; unknown measurements stay missing',
    (tester) async {
      await pump(tester, [
        _transfer(id: 'old', measured: false),
        _transfer(
          id: 'new',
          source: 'pond-b',
          target: 'pond-c',
          day: DateTime(2026, 10, 25),
        ),
      ]);
      expect(
        tester
            .getTopLeft(
              find.byKey(const ValueKey('nursery-history-transfer-new')),
            )
            .dy,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey('nursery-history-transfer-old')),
              )
              .dy,
        ),
      );
      expect(find.text('Source · This pond'), findsOneWidget);
      expect(find.text('Cost carried out'), findsOneWidget);
      expect(find.text('Cost carried in'), findsNothing);
      expect(find.textContaining('DOC —'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
    },
  );
  testWidgets('narrow large text diagram and values remain readable', (
    tester,
  ) async {
    await pump(tester, [_transfer()], width: 320, scale: 1.6);
    expect(find.text('Nursery A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('historic source crop sets DOC instead of current pond crop', () {
    final record = NurseryTransfer.fromRow(
      {
        'id': 'old',
        'source_pond_id': 'a',
        'destination_pond_id': 'b',
        'shift_date': '2025-05-25',
        'pl_shifted': 100,
        'created_at': '2025-05-25T12:00:00Z',
        'source_name_snapshot': 'Nursery A',
        'destination_name_snapshot': 'Pond B',
        'source_crop': {
          'stocking_date': '2025-05-01',
          'culture_origin_date': '2025-04-20',
        },
      },
      cropOrigins: {'a': DateTime(2026, 1, 1)},
    );
    expect(record.docOnShiftDate, 35);
    expect(record.shiftedWeightKg, isNull);
    expect(record.costCarriedRupees, isNull);
  });
  if (Platform.environment['BLUETRACE_CAPTURE_HISTORY_REFINEMENTS'] == '1') {
    for (final large in [false, true]) {
      testWidgets('capture nursery history ${large ? 'large' : 'standard'}', (
        tester,
      ) async {
        final key = await pump(
          tester,
          [
            _transfer(
              source: 'pond-b',
              target: 'pond-c',
              id: 'out',
              day: DateTime(2026, 10, 25),
            ),
            _transfer(),
          ],
          width: large ? 320 : 390,
          scale: large ? 1.4 : 1,
          fonts: true,
        );
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 2);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          final path = File(
            '../../preview/pond-history-refinements-implemented/nursery-history${large ? '-large' : ''}.png',
          );
          await path.parent.create(recursive: true);
          await path.writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
      });
    }
  }
}
