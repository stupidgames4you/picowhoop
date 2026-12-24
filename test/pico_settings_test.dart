import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:openstrap_edge/ui2/pico/pico_settings.dart';
import 'package:openstrap_edge/ui2/theme.dart';

Widget frame(Widget child, double scale) => MaterialApp(
  theme: buildTheme(Brightness.dark),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      textScaler: TextScaler.linear(scale),
    ),
    child: child,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final scale in [1.0, 2.0]) {
    for (final screen in <Widget>[const PicoSettings(), const PicoAboutYou()]) {
      testWidgets('${screen.runtimeType} fits at $scale', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(frame(screen, scale));
        await tester.pump();
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -600),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('delete asks first and keep closes it', (tester) async {
    await tester.pumpWidget(frame(const PicoSettings(), 1));
    await tester.pump();
    await tester.ensureVisible(find.text('Delete everything'));
    await tester.tap(find.text('Delete everything'));
    await tester.pumpAndSettle();
    expect(find.text('Delete everything?'), findsOneWidget);
    await tester.tap(find.text('Keep my data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete everything?'), findsNothing);
  });
  testWidgets('bad weight leaves the stored weight alone', (tester) async {
    var stored = <String, dynamic>{'weight_kg': 70.0};
    await tester.pumpWidget(
      frame(
        PicoAboutYou(
          initial: stored,
          onSave: (fields) async {
            stored = fields;
          },
        ),
        1,
      ),
    );
    await tester.enterText(find.byType(TextField).at(2), '500');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('Nothing was saved.'), findsOneWidget);
    expect(stored['weight_kg'], 70.0);
  });
  for (final tab in ['Today', 'Trends']) {
    testWidgets('band opens Sync from $tab', (tester) async {
      final before = PicoSettings.syncRequest.value;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(c).push(
                  MaterialPageRoute<void>(builder: (_) => const PicoSettings()),
                ),
                child: Text(tab),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WHOOP band'));
      await tester.pumpAndSettle();
      expect(PicoSettings.syncRequest.value, before + 1);
      expect(find.text(tab), findsOneWidget);
    });
  }
  testWidgets('settings has no old rows', (tester) async {
    await tester.pumpWidget(frame(const PicoSettings(), 1));
    await tester.pump();
    for (final label in [
      'Profile and settings',
      'Notifications',
      'Devices',
      'Your data',
      'All health numbers',
      'Workouts',
    ]) {
      expect(find.text(label), findsNothing);
    }
  });
}
