import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_location.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:latlong2/latlong.dart';
import 'package:aqualedger_mobile/features/farmer/add_pond_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pond_edit_screen_test.dart'
    show EditRepositoryFixture, editContext, pumpEditor;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final point = PondLocation(16.512, 81.471);
  final boundary = PondBoundary(const [
    LatLng(16.512, 81.471),
    LatLng(16.512, 81.472),
    LatLng(16.513, 81.472),
  ]);
  Future<void> returnPin(WidgetTester t, Type form, PondBoundary? value) async {
    final button = find.byKey(const ValueKey('draw-pond'));
    await t.ensureVisible(button);
    await t.tap(button);
    // Return the map result before its tiles build. The map itself is exercised
    // with in-memory tiles by pond_location_screen_test.dart.
    Navigator.of(t.element(find.byType(form))).pop(value);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Create Pond requires a boundary and saves it without changing entered size/depth',
    (t) async {
      t.view.physicalSize = const Size(390, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            quickInputRepositoryProvider.overrideWithValue(
              QuickInputRepository(demo: true),
            ),
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            seedFarmsProvider.overrideWith(
              (ref) async => const [FarmChoice('farm', 'Blue Farm')],
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const AddPondScreen(),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('pond-name')), 'North Pond');
      await t.enterText(find.byKey(const ValueKey('pond-area')), '1.25');
      await t.enterText(find.byKey(const ValueKey('pond-depth')), '5');
      t.testTextInput.hide();
      await t.tap(find.byKey(const ValueKey('create-pond')));
      await t.pumpAndSettle();
      expect(find.text('Draw and confirm the pond boundary.'), findsOneWidget);
      expect(await QuickInputRepository(demo: true).ponds(), isEmpty);
      await returnPin(t, AddPondScreen, boundary);
      expect(find.text('Pond boundary saved'), findsOneWidget);
      expect(find.text('Draw and confirm the pond boundary.'), findsNothing);
      await t.tap(find.byKey(const ValueKey('create-pond')));
      await t.pumpAndSettle();
      expect(find.text('Pond Created Successfully'), findsOneWidget);
      final saved = (await QuickInputRepository(
        demo: true,
      ).ponds()).single.data;
      expect(
        PondBoundary.locationFromRow(saved)!.sameOutline(boundary),
        isTrue,
      );
      expect(saved['area'], 1.25);
      expect(saved['depth'], 5);
      expect(saved['boundary_geojson'], isNull);
      expect(t.takeException(), isNull);
    },
  );

  PondEditContext contextWithPin() {
    final current = editContext();
    return PondEditContext.fromJson({
      'pond': {
        ...current.pond,
        ...point.fields,
        'map_boundary_geojson': boundary.toGeoJson(),
      },
      'cycle': current.cycle,
    });
  }

  testWidgets(
    'Edit Pond keeps saved boundary on cancel and only sends an explicit outline change',
    (t) async {
      final repo = EditRepositoryFixture(savedContext: contextWithPin());
      await pumpEditor(t, repo, pond: true);
      expect(find.text('Pond boundary saved'), findsOneWidget);
      await returnPin(t, EditPondScreen, null);
      expect(find.text('Pond boundary saved'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('save-pond-edit')));
      await t.pumpAndSettle();
      expect(repo.pondEdits.last.mapBoundary, isNull);
      final revised = PondBoundary(const [
        LatLng(16.6, 81.6),
        LatLng(16.6, 81.601),
        LatLng(16.601, 81.601),
      ]);
      await returnPin(t, EditPondScreen, revised);
      await t.tap(find.byKey(const ValueKey('save-pond-edit')));
      await t.pumpAndSettle();
      expect(repo.pondEdits.last.mapBoundary, revised);
      expect(repo.pondEdits.last.area, .65);
      expect(repo.pondEdits.last.depth, 1.5);
      expect(find.text('Pond boundary saved'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
