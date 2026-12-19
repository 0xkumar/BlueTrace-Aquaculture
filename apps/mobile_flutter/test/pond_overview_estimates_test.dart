import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pond_overview_screen_test.dart' as fixtures;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'compact header and overview display the saved Insights value pairs',
    (t) async {
      await fixtures.pumpOverview(
        t,
        pond: fixtures.overviewPond(
          doc: 85,
          purchasedPl: 100000,
          bonusPl: 25000,
        ),
        insights: fixtures.overviewInsights(
          biomass: 1250,
          population: 100000,
          survival: 80,
          fcr: 1.20,
          totalFeed: 1500,
        ),
      );
      final header = fixtures.overviewSection('header');
      for (final text in [
        'Area 1.00 acre',
        'PL 1,25,000',
        'Species Vannamei',
      ]) {
        expect(fixtures.overviewText(text, within: header), findsOneWidget);
      }
      expect(t.getSize(header).height, lessThan(180));
      final farm = find.text('Lakshmi Aqua Farm');
      final running = find.text('Running');
      expect(t.getTopLeft(running).dx, greaterThan(t.getTopLeft(farm).dx));
      expect(
        (t.getCenter(running).dy - t.getCenter(farm).dy).abs(),
        lessThan(3),
      );
      final doc = t.widget<Text>(find.text('DOC 85'));
      expect(doc.style!.fontSize, 16);
      expect(doc.style!.fontWeight, FontWeight.w800);
      expect(find.text('80 Count | 12.5g'), findsOneWidget);
      expect(find.textContaining('1,00,000'), findsOneWidget);
      expect(find.textContaining('80.0%'), findsOneWidget);
      expect(find.text('1,250 kg'), findsOneWidget);
      expect(find.text('1.20'), findsOneWidget);
      for (final (key, label) in [
        ('total-feed', 'Total Feed'),
        ('today-feed', 'Today Feed'),
        ('fcr', 'Est FCR'),
        ('biomass', 'Est Biomass'),
        ('weight', 'Shrimp Count'),
        ('survival', 'Est Survival'),
      ]) {
        expect(fixtures.overviewSection(key), findsOneWidget);
        expect(find.text(label), findsOneWidget);
        final tile = t.widget<DecoratedBox>(
          fixtures.overviewSection('$key-tile'),
        );
        final decoration = tile.decoration as BoxDecoration;
        final feedRow = ['total-feed', 'today-feed', 'fcr'].contains(key);
        expect(
          decoration.color,
          feedRow ? const Color(0xFFEEF3F8) : const Color(0xFFE8F3EF),
        );
        expect(decoration.borderRadius, BorderRadius.circular(12));
        expect(
          (decoration.border! as Border).top,
          BorderSide(
            color: feedRow ? const Color(0xFFC2D1DF) : const Color(0xFFBAD6CB),
          ),
        );
      }
      expect(find.text('View insights'), findsNothing);
      expect(find.text('View what’s missing'), findsNothing);
      expect(find.text('Density'), findsNothing);
      expect(find.text('Pond Insights'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final width in [320.0, 360.0, 390.0, 430.0, 600.0]) {
    testWidgets('all six metrics share columns and value baselines at $width', (
      t,
    ) async {
      await fixtures.pumpOverview(
        t,
        size: Size(width, 1000),
        insights: fixtures.overviewInsights(
          biomass: 1250,
          population: 100000,
          survival: 80,
          fcr: 1.20,
          totalFeed: 1500,
        ),
      );
      const keys = [
        'total-feed',
        'today-feed',
        'fcr',
        'biomass',
        'weight',
        'survival',
      ];
      final rects = [
        for (final key in keys) t.getRect(fixtures.overviewSection(key)),
      ];
      for (var column = 0; column < 3; column++) {
        expect(rects[column].left, closeTo(rects[column + 3].left, .1));
        expect(rects[column].right, closeTo(rects[column + 3].right, .1));
        expect(rects[column].width, closeTo(rects[0].width, .1));
      }
      for (final row in [0, 3]) {
        final baselines = <double>[];
        final labelRects = <Rect>[];
        for (var i = row; i < row + 3; i++) {
          labelRects.add(
            t.getRect(fixtures.overviewSection('${keys[i]}-label')),
          );
          final value = fixtures.overviewSection('${keys[i]}-value');
          final paragraph = t.renderObject<RenderParagraph>(
            find.descendant(of: value, matching: find.byType(RichText)).first,
          );
          final painter = TextPainter(
            text: paragraph.text,
            textDirection: paragraph.textDirection,
            textScaler: paragraph.textScaler,
            strutStyle: paragraph.strutStyle,
            textHeightBehavior: paragraph.textHeightBehavior,
          )..layout(maxWidth: paragraph.size.width);
          baselines.add(
            paragraph.localToGlobal(Offset.zero).dy +
                painter.computeLineMetrics().first.baseline,
          );
          painter.dispose();
        }
        for (var column = 1; column < 3; column++) {
          expect(labelRects[column].top, closeTo(labelRects[0].top, .1));
          expect(labelRects[column].bottom, closeTo(labelRects[0].bottom, .1));
          expect(baselines[column], closeTo(baselines[0], .1));
        }
      }
      expect(t.takeException(), isNull);
    });
  }

  for (final layout in [(320.0, 1.0), (390.0, 1.0), (320.0, 2.0)]) {
    for (final caseData in [
      (name: 'newly stocked DOC 0', doc: 0, weight: .01, population: 237500),
      (
        name: 'early DOC 1',
        doc: 1,
        weight: .0841587604009784,
        population: 237500,
      ),
      (name: 'large population', doc: 85, weight: 12.5, population: 10000000),
      (
        name: 'very long figures',
        doc: 85,
        weight: 12.5,
        population: 1000000000,
      ),
    ]) {
      testWidgets('${caseData.name} keeps three columns at $layout', (t) async {
        await fixtures.pumpOverview(
          t,
          size: Size(layout.$1, 1000),
          textScale: layout.$2,
          pond: fixtures.overviewPond(doc: caseData.doc),
          insights: fixtures.overviewInsights(
            weight: caseData.weight,
            method: caseData.doc < 31 ? 'DENSITY_DOC' : 'COUNT',
            biomass: caseData.population == 1000000000 ? 987654321.1 : 1250,
            population: caseData.population,
            survival: 95,
            fcr: 1.20,
            totalFeed: caseData.population == 1000000000 ? 987654321.1 : 15,
          ),
        );
        const keys = [
          'total-feed',
          'today-feed',
          'fcr',
          'biomass',
          'weight',
          'survival',
        ];
        final tiles = [
          for (final key in keys)
            t.getRect(fixtures.overviewSection('$key-tile')),
        ];
        for (final row in [0, 3]) {
          for (var col = 0; col < 3; col++) {
            expect(tiles[row + col].top, closeTo(tiles[row].top, .1));
            expect(tiles[row + col].bottom, closeTo(tiles[row].bottom, .1));
            if (col > 0) {
              expect(
                tiles[row + col].left,
                greaterThan(tiles[row + col - 1].right),
              );
            }
            expect(tiles[col].left, closeTo(tiles[col + 3].left, .1));
          }
        }
        for (final key in keys) {
          final value = fixtures.overviewSection('$key-value');
          final slot = t.getRect(value);
          final paragraphs = find.descendant(
            of: value,
            matching: find.byType(RichText),
          );
          for (final element in paragraphs.evaluate()) {
            final paragraph = element.renderObject! as RenderParagraph;
            final bounds = MatrixUtils.transformRect(
              paragraph.getTransformTo(null),
              Offset.zero & paragraph.size,
            );
            expect(paragraph.didExceedMaxLines, isFalse, reason: key);
            expect(
              bounds.left,
              greaterThanOrEqualTo(slot.left - .1),
              reason: key,
            );
            expect(
              bounds.right,
              lessThanOrEqualTo(slot.right + .1),
              reason: key,
            );
            expect(
              bounds.bottom,
              lessThanOrEqualTo(slot.bottom + .1),
              reason: key,
            );
          }
        }
        if (caseData.doc == 0) {
          expect(
            fixtures.overviewText(
              '1,00,000',
              within: fixtures.overviewSection('weight'),
            ),
            findsOneWidget,
          );
          expect(find.text('Count | 0.01g'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'retained FCR is displayed unchanged with its own calculation date',
    (t) async {
      await fixtures.pumpOverview(
        t,
        pond: fixtures.overviewPond(doc: 85, countAgeDays: 8),
        insights: fixtures.overviewInsights(
          biomass: 1250,
          population: 100000,
          survival: 80,
          fcr: .93,
          frozen: true,
          totalFeed: 1500,
          basisDate: DateTime(2026, 10, 20),
          fcrDate: DateTime(2026, 10, 18),
        ),
      );
      expect(find.text('0.93'), findsOneWidget);
      expect(find.text('1.20'), findsNothing);
      expect(find.text('Estimates as of 20 Oct 2026'), findsOneWidget);
      expect(
        find.text('FCR retained from 18 Oct 2026 · Update shrimp count'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown previous feed keeps FCR empty without hiding available biomass',
    (t) async {
      await fixtures.pumpOverview(
        t,
        pond: fixtures.overviewPond(doc: 85),
        insights: fixtures.overviewInsights(
          biomass: 1250,
          population: 100000,
          survival: 80,
          fcr: null,
          totalFeed: 48.6,
          complete: false,
        ),
      );
      expect(
        fixtures.overviewText('—', within: fixtures.overviewSection('fcr')),
        findsOneWidget,
      );
      expect(find.text('1,250 kg'), findsOneWidget);
      expect(find.text('Previous feed unknown'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'authoritative Insights feed remains available when the auxiliary breakdown fails',
    (t) async {
      await fixtures.pumpOverview(
        t,
        insights: fixtures.overviewInsights(
          totalFeed: 1100,
          biomass: 2000,
          fcr: .55,
        ),
        feedLoader: () =>
            Future.error(StateError('auxiliary feed unavailable')),
      );
      expect(find.text('1,100 kg'), findsOneWidget);
      expect(find.text('Feed total unavailable'), findsNothing);
      expect(find.text('0.55'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'missing biology does not invent values, percentages or a calculation date',
    (t) async {
      await fixtures.pumpOverview(
        t,
        pond: fixtures.overviewPond(doc: 85, count: null),
        insights: fixtures.overviewInsights(
          weight: null,
          method: null,
          totalFeed: 1500,
        ),
      );
      for (final key in ['weight', 'survival', 'biomass', 'fcr']) {
        expect(
          fixtures.overviewText('—', within: fixtures.overviewSection(key)),
          findsOneWidget,
        );
      }
      expect(find.text('Not enough data for estimates'), findsOneWidget);
      expect(find.textContaining('Estimates as of'), findsNothing);
      expect(find.text('0.00'), findsNothing);
      expect(find.text('0.0%'), findsNothing);
      expect(find.text('Add shrimp count'), findsOneWidget);
      expect(find.text('1,500 kg'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'survival percentage requires the saved population, matching Pond Insights',
    (t) async {
      await fixtures.pumpOverview(
        t,
        insights: fixtures.overviewInsights(survival: 80),
      );
      expect(
        fixtures.overviewText(
          '—',
          within: fixtures.overviewSection('survival'),
        ),
        findsOneWidget,
      );
      expect(find.text('80.0%'), findsNothing);
    },
  );

  testWidgets(
    'recorded zero values are shown instead of missing placeholders',
    (t) async {
      await fixtures.pumpOverview(
        t,
        insights: fixtures.overviewInsights(
          biomass: 0,
          population: 0,
          survival: 0,
          fcr: 0,
          totalFeed: 0,
        ),
      );
      expect(find.text('0 | 0.0%'), findsOneWidget);
      expect(find.text('0.00'), findsOneWidget);
      expect(
        fixtures.overviewText(
          '0 kg',
          within: fixtures.overviewSection('biomass'),
        ),
        findsOneWidget,
      );
      expect(
        fixtures.overviewText(
          '0 kg',
          within: fixtures.overviewSection('total-feed'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  for (final layout in [(320.0, 1.0), (320.0, 2.0), (600.0, 1.0)]) {
    testWidgets('count and survival value pairs fit at $layout', (t) async {
      await fixtures.pumpOverview(
        t,
        size: Size(layout.$1, 844),
        textScale: layout.$2,
        insights: fixtures.overviewInsights(
          biomass: 1250,
          population: 100000,
          survival: 80,
          fcr: 1.20,
        ),
      );
      for (final key in ['weight', 'survival', 'biomass', 'fcr']) {
        await t.ensureVisible(fixtures.overviewSection(key));
        await t.pumpAndSettle();
      }
      final countTexts = find.descendant(
        of: fixtures.overviewSection('weight'),
        matching: find.byType(Text),
      );
      final countDisplay = countTexts
          .evaluate()
          .map((element) {
            final text = element.widget as Text;
            return text.data ?? text.textSpan!.toPlainText();
          })
          .join(' ');
      expect(countDisplay, contains('80 Count'));
      expect(countDisplay, contains('12.5g'));
      expect(find.textContaining('1,00,000'), findsOneWidget);
      expect(find.textContaining('80.0%'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
