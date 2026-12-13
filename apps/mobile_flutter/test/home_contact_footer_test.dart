import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/features/farmer/compact_farmer_home.dart';
import 'package:aqualedger_mobile/features/farmer/home_contact_footer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _folder =
    Platform.environment['BLUETRACE_HOME_CAPTURE_DIR'] ??
    '../../preview/signature-footer-implemented-20261211';
bool _fontsReady = false;

Future<void> _fonts(WidgetTester t) async {
  if (_fontsReady) return;
  await t.runAsync(() async {
    for (final (family, path) in [
      ('Manrope', 'assets/fonts/Manrope-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Noto Sans Telugu', 'assets/fonts/NotoSansTelugu-Bold.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  _fontsReady = true;
}

Future<GlobalKey> _mount(
  WidgetTester t, {
  double width = 390,
  double scale = 1,
  Widget? child,
}) async {
  t.view.physicalSize = Size(width, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(() => t.pumpWidget(const SizedBox.shrink()));
  await _fonts(t);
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
              child: child ?? const HomeContactFooter(),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return boundary;
}

void main() {
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
    testWidgets('Only the original signature remains at $width / $scale', (
      t,
    ) async {
      final boundary = await _mount(t, width: width, scale: scale);
      expect(t.takeException(), isNull);
      expect(find.text('Contact Us'), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(Divider), findsNothing);
      expect(find.text('Made with'), findsOneWidget);
      expect(find.text('Blue Trace'), findsOneWidget);
      final actual = await t.runAsync(() async {
        final surface =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await surface.toImage(pixelRatio: 2);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        final png = (await image.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        final folder = Directory(_folder)..createSync(recursive: true);
        final name = '${width.toInt()}-${scale.toStringAsFixed(1)}';
        await File('${folder.path}/footer-$name.png').writeAsBytes(png);
        final codec = await ui.instantiateImageCodec(
          await File(
            '../../preview/contact-footer-original-colours-20261211/compact-$name-footer.png',
          ).readAsBytes(),
        );
        final expected = (await codec.getNextFrame()).image;
        final expectedBytes = (await expected.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        final bottomRows = expectedBytes.sublist(
          (expected.height - image.height) * expected.width * 4,
        );
        final result = (
          image.width == expected.width && image.height < expected.height,
          listEquals(bytes, bottomRows),
        );
        image.dispose();
        expected.dispose();
        codec.dispose();
        return result;
      });
      expect(actual!.$1, isTrue);
      expect(
        actual.$2,
        isTrue,
        reason:
            'Preserve the existing signature pixels while removing the contact row and divider',
      );
    });
  }

  testWidgets(
    'Home ends with only the signature below Moon Phase and above navigation',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(() => t.pumpWidget(const SizedBox.shrink()));
      await _fonts(t);
      final boundary = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: RepaintBoundary(
            key: boundary,
            child: CompactFarmerHome(
              identity: null,
              totals: null,
              loading: false,
              failed: false,
              onRefresh: () async {},
              onRetry: () {},
            ),
          ),
        ),
      );
      await t.runAsync(
        () => Future.wait([
          precacheImage(
            const AssetImage('assets/images/harvest-support-hero.webp'),
            t.element(find.byType(CompactFarmerHome)),
          ),
          precacheImage(
            const AssetImage('assets/images/moon-albedo-nasa.jpg'),
            t.element(find.byType(CompactFarmerHome)),
          ),
        ]),
      );
      await t.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('compact-home-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      final footer = find.byKey(const ValueKey('home-contact-footer'));
      await t.scrollUntilVisible(footer, 250, scrollable: scroll);
      await t.drag(scroll, const Offset(0, -600));
      await t.pumpAndSettle();
      final moon = find.byKey(const ValueKey('home-moon-phase-section'));
      expect(
        t.getTopLeft(footer).dy,
        closeTo(t.getBottomLeft(moon).dy + 8, .1),
      );
      expect(
        t.getBottomLeft(footer).dy,
        closeTo(t.getTopLeft(find.byType(NavigationBar)).dy, .1),
      );
      expect(find.text('Made with').hitTestable(), findsOneWidget);
      expect(find.text('Contact Us'), findsNothing);
      final footerContents = find.byKey(const ValueKey('home-contact-footer'));
      expect(
        find.descendant(of: footerContents, matching: find.byType(IconButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: footerContents, matching: find.byType(Divider)),
        findsNothing,
      );
      expect(t.takeException(), isNull);
      await t.runAsync(() async {
        final surface =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await surface.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final folder = Directory(_folder)..createSync(recursive: true);
        await File(
          '${folder.path}/home-bottom-390.png',
        ).writeAsBytes(png!.buffer.asUint8List());
        image.dispose();
      });
    },
  );
}
