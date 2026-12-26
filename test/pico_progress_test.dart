import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/pico/pico_parts.dart';

void main() {
  Widget app(Widget w) => MaterialApp(home: Scaffold(body: w));

  testWidgets('the top sign names the step, then says how it ended', (t) async {
    await t.pumpWidget(app(const PicoUpdating(active: true, step: 'Copying')));
    expect(find.text('Copying'), findsOneWidget);
    await t.pumpWidget(app(const PicoUpdating(active: false, failed: true)));
    await t.pump(const Duration(milliseconds: 1500));
    expect(find.text('Not finished'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('Not finished'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an action shows a bar while running and none after', (t) async {
    await t.pumpWidget(
      app(const PicoStatus(PicoState.working, 'Writing your copy', value: .4)),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.pumpWidget(app(const PicoStatus(PicoState.done, 'Copy saved')));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Copy saved'), findsOneWidget);
  });
}
