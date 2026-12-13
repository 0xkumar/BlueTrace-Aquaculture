// Isolated design concepts. No application, contact destinations or APK changes.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/role_nav.dart';
import 'package:aqualedger_mobile/features/farmer/moon_phase_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _folder = '../../preview/contact-footer-original-colours-20261211';
const _brandAssets = '../../preview/contact-footer-concepts-20261211/assets';
const _type = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);
const _instagram = IconData(0xf16d, fontFamily: 'Preview Brand Icons');
const _whatsapp = IconData(0xf232, fontFamily: 'Preview Brand Icons');
const _channels = [
  ('Instagram', _instagram),
  ('Email', Icons.mail_outline_rounded),
  ('WhatsApp', _whatsapp),
];

enum _Concept { pearl, softTeal, compact }

// Gmail's multicolour envelope geometry, in the logo's 24 x 24 view box.
class _GmailLogoPainter extends CustomPainter {
  const _GmailLogoPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(0, (size.height - size.width) / 2);
    canvas.scale(size.width / 24);
    void fill(Color color, Path path) =>
        canvas.drawPath(path, Paint()..color = color);
    fill(
      const Color(0xFF4285F4),
      Path()
        ..moveTo(3, 20)
        ..lineTo(7, 20)
        ..lineTo(7, 10)
        ..lineTo(2, 6.25)
        ..lineTo(2, 19)
        ..quadraticBezierTo(2, 20, 3, 20)
        ..close(),
    );
    fill(
      const Color(0xFF34A853),
      Path()
        ..moveTo(17, 20)
        ..lineTo(21, 20)
        ..quadraticBezierTo(22, 20, 22, 19)
        ..lineTo(22, 6.25)
        ..lineTo(17, 10)
        ..close(),
    );
    fill(
      const Color(0xFFFBBC04),
      Path()
        ..moveTo(17, 5.5)
        ..lineTo(17, 10)
        ..lineTo(22, 6.25)
        ..lineTo(22, 5)
        ..cubicTo(22, 3.3, 20.05, 2.3, 18.7, 3.3)
        ..close(),
    );
    fill(
      const Color(0xFFEA4335),
      Path()
        ..moveTo(7, 10)
        ..lineTo(7, 5.5)
        ..lineTo(12, 9.25)
        ..lineTo(17, 5.5)
        ..lineTo(17, 10)
        ..lineTo(12, 13.75)
        ..close(),
    );
    fill(
      const Color(0xFFC5221F),
      Path()
        ..moveTo(2, 5)
        ..lineTo(2, 6.25)
        ..lineTo(7, 10)
        ..lineTo(7, 5.5)
        ..lineTo(5.3, 3.3)
        ..cubicTo(3.95, 2.3, 2, 3.3, 2, 5)
        ..close(),
    );
  }

  @override
  bool shouldRepaint(_GmailLogoPainter oldDelegate) => false;
}

class _Signature extends StatelessWidget {
  const _Signature();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(
        'Made with',
        style: _type.copyWith(
          fontSize: 10.5,
          color: AquaColors.muted,
          height: 1.5,
        ),
      ),
      const SizedBox(width: 5),
      Icon(
        Icons.favorite_rounded,
        size: MediaQuery.textScalerOf(context).scale(12),
        color: const Color(0xFFB44750),
        semanticLabel: 'love',
      ),
      const SizedBox(width: 5),
      Text(
        'Blue Trace',
        style: _type.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: AquaColors.brand,
          height: 1.5,
        ),
      ),
    ],
  );
}

class _ContactFooter extends StatelessWidget {
  const _ContactFooter(this.concept);
  final _Concept concept;

  Widget _heading() => Text(
    'Contact Us',
    style: _type.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w800,
      height: 1.5,
    ),
  );

  Widget _icon(BuildContext context, IconData icon) {
    if (icon == _instagram) {
      return ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Color(0xFFF9CE34), Color(0xFFEE2A7B), Color(0xFF6228D7)],
          stops: [0, .5, 1],
        ).createShader(bounds),
        blendMode: BlendMode.srcIn,
        child: const Icon(_instagram, size: 21, color: Colors.white),
      );
    }
    if (icon == _whatsapp) {
      return const Icon(_whatsapp, size: 21, color: Color(0xFF25D366));
    }
    return const SizedBox(
      width: 23,
      height: 21,
      child: CustomPaint(painter: _GmailLogoPainter()),
    );
  }

  Widget _pearlAction(BuildContext context, (String, IconData) channel) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(
                side: BorderSide(color: AquaColors.line),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {},
                child: Center(child: _icon(context, channel.$2)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            channel.$1,
            textAlign: TextAlign.center,
            style: _type.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AquaColors.muted,
            ),
          ),
        ],
      );

  Widget _softAction(BuildContext context, (String, IconData) channel) =>
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: AquaColors.brand,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          minimumSize: const Size(48, 48),
        ),
        onPressed: () {},
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _icon(context, channel.$2),
            const SizedBox(width: 6),
            Text(
              channel.$1,
              style: _type.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AquaColors.brand,
              ),
            ),
          ],
        ),
      );

  Widget _actions(BuildContext context, {required bool soft}) => LayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      Widget action((String, IconData) channel) =>
          soft ? _softAction(context, channel) : _pearlAction(context, channel);
      if (large) {
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 12,
          children: [
            for (final channel in _channels)
              SizedBox(
                width: soft ? box.maxWidth : 120,
                child: action(channel),
              ),
          ],
        );
      }
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final channel in _channels) Expanded(child: action(channel)),
        ],
      );
    },
  );

  Widget _compactIcons(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final channel in _channels)
        IconButton(
          tooltip: channel.$1,
          onPressed: () {},
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: _icon(context, channel.$2),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    switch (concept) {
      case _Concept.pearl:
        return ColoredBox(
          color: AquaColors.background,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              large ? 24 : 40,
              24,
              large ? 24 : 40,
              22,
            ),
            child: Column(
              children: [
                _heading(),
                const SizedBox(height: 16),
                _actions(context, soft: false),
                const SizedBox(height: 23),
                const _Signature(),
              ],
            ),
          ),
        );
      case _Concept.softTeal:
        return DecoratedBox(
          decoration: const BoxDecoration(
            color: AquaColors.brandSoft,
            border: Border(
              top: BorderSide(color: AquaColors.line),
              bottom: BorderSide(color: AquaColors.line),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading(),
                const SizedBox(height: 7),
                _actions(context, soft: true),
                const SizedBox(height: 12),
                const Center(child: _Signature()),
              ],
            ),
          ),
        );
      case _Concept.compact:
        return ColoredBox(
          color: AquaColors.background,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Column(
              children: [
                if (large) ...[
                  _heading(),
                  const SizedBox(height: 6),
                  _compactIcons(context),
                ] else
                  Row(
                    children: [
                      _heading(),
                      const Spacer(),
                      _compactIcons(context),
                    ],
                  ),
                const SizedBox(height: 6),
                const Divider(height: 1, thickness: 1),
                const SizedBox(height: 16),
                const _Signature(),
              ],
            ),
          ),
        );
    }
  }
}

bool _fontsReady = false;
Future<void> _capture(
  WidgetTester t,
  _Concept concept,
  double width,
  double scale,
) async {
  t.view.physicalSize = Size(width, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (!_fontsReady) {
    await t.runAsync(() async {
      for (final (family, path) in [
        ('Manrope', 'assets/fonts/Manrope-Variable.ttf'),
        ('Noto Sans Telugu', 'assets/fonts/NotoSansTelugu-Bold.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(path))).load();
      }
      final brands = await File(
        '$_brandAssets/fa-brands-400.ttf',
      ).readAsBytes();
      await (FontLoader(
        'Preview Brand Icons',
      )..addFont(Future.value(ByteData.sublistView(brands)))).load();
    });
    _fontsReady = true;
  }
  final footer = GlobalKey(), whole = GlobalKey();
  final theme = AquaTheme.light;
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: RepaintBoundary(
              key: whole,
              child: ColoredBox(
                color: AquaColors.background,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: MoonPhaseSection(
                        clock: () => DateTime(2026, 12, 17, 4, 30),
                      ),
                    ),
                    RepaintBoundary(
                      key: footer,
                      child: _ContactFooter(concept),
                    ),
                    NavigationBarTheme(
                      data: theme.navigationBarTheme.copyWith(
                        indicatorColor: Colors.transparent,
                        labelTextStyle: WidgetStateProperty.resolveWith(
                          (states) => _type.copyWith(
                            fontSize: 11,
                            height: 1.5,
                            fontWeight: states.contains(WidgetState.selected)
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: states.contains(WidgetState.selected)
                                ? AquaColors.brand
                                : AquaColors.muted,
                          ),
                        ),
                      ),
                      child: const RoleNav(role: 'farmer', index: 0),
                    ),
                  ],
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
  expect(t.takeException(), isNull);
  expect(find.text('Contact Us'), findsOneWidget);
  expect(find.text('Made with'), findsOneWidget);
  expect(find.text('Blue Trace'), findsOneWidget);
  await t.runAsync(() async {
    final dir = Directory(_folder)..createSync(recursive: true);
    for (final (key, suffix) in [
      (footer, 'footer'),
      if (width == 390 && scale == 1) (whole, 'context'),
    ]) {
      final surface =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await surface.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final name =
          '${concept.name}-${width.toInt()}-${scale.toStringAsFixed(1)}-$suffix.png';
      await File('${dir.path}/$name').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    }
  });
  await t.pumpWidget(const SizedBox.shrink());
}

void main() {
  for (final concept in _Concept.values) {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
      testWidgets('${concept.name} concept at $width / $scale', (t) async {
        await _capture(t, concept, width, scale);
      });
    }
  }
}
