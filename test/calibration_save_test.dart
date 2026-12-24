// Save on Profile & calibration says what happened, both ways.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/profile/calibration.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:provider/provider.dart';

class _App extends AppState {
  _App() : super.forTesting();
  bool broken = false;
  final saved = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> updateProfile(
      Map<String, dynamic> fields) async {
    if (broken) throw StateError('disk full');
    saved.add(fields);
    return fields;
  }
}

void main() {
  testWidgets('a save confirms, and a failed one admits it', (t) async {
    t.view.physicalSize = const Size(390 * 2, 2400 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final app = _App();
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const CalibrationScreen(),
      ),
    ));
    final fields = find.byType(TextField);
    final saves = find.text('Save');

    await t.enterText(fields.at(0), '52');
    await t.tap(saves.at(0));
    await t.pumpAndSettle();
    expect(app.saved, [
      {'resting_hr': 52}
    ]);
    expect(find.text('Resting HR saved: 52 bpm.'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();

    app.broken = true;
    await t.enterText(fields.at(1), '9000');
    await t.tap(saves.at(1));
    await t.pumpAndSettle();
    expect(find.textContaining('Could not save that'), findsOneWidget);
    expect(find.textContaining('Step goal saved'), findsNothing);
    expect(app.saved, hasLength(1));
    expect(t.takeException(), isNull);
  });
}
