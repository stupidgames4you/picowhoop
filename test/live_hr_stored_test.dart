// The heart-rate card when beats are not live, and its longer ranges.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/sync/paired_device.dart' show PairedDevice;
import 'package:openstrap_edge/ui2/live_hr.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:provider/provider.dart';

Future<void> _pump(WidgetTester t, AppState app, LiveHrCard card) async {
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SingleChildScrollView(child: card)),
    ),
  ));
  await t.pumpAndSettle();
}

AppState _paired() {
  final app = AppState.forTesting();
  addTearDown(app.dispose);
  app.paired = PairedDevice('r1', 's1', generation: 'gen4');
  app.device.connection = 'connected';
  return app;
}

void _beat(AppState app, int hr, int at) => app.debugFeedEngineState(
    '',
    DeviceState()
      ..connection = 'connected'
      ..liveHr = hr
      ..liveHrAt = at);

void main() {
  test('a stored reading names its day unless it is today', () {
    final now = DateTime(2026, 5, 20, 9);
    expect(storedHrWhen(DateTime(2026, 5, 20, 7, 5), now), 'at 07:05');
    expect(storedHrWhen(DateTime(2026, 5, 19, 23, 59), now),
        'on Tuesday, 19 May at 23:59');
  });

  testWidgets('the stored reading is read again when live beats stop',
      (t) async {
    final app = _paired();
    final sec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    var hr = 55, reads = 0;
    final card = LiveHrCard(
      readStored: () async {
        reads++;
        return {'rec_ts': sec, 'hr': hr};
      },
      readWindow: (_) async => const [],
    );
    await _pump(t, app, card);
    expect(find.text('55'), findsOneWidget);
    expect(find.text('SAVED'), findsOneWidget);

    _beat(app, 90, DateTime.now().millisecondsSinceEpoch);
    await t.pumpAndSettle();
    expect(find.text('90'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);

    hr = 88;
    app.debugFeedEngineState('', DeviceState()..connection = 'disconnected');
    await t.pumpAndSettle();
    expect(find.text('90'), findsNothing);
    expect(find.text('88'), findsOneWidget);
    expect(reads, 2);
  });

  testWidgets('a failed read says so, and can be tried again', (t) async {
    final app = _paired();
    var broken = true;
    await _pump(
      t,
      app,
      LiveHrCard(
        readStored: () async {
          if (broken) throw StateError('locked');
          return {'rec_ts': 1_700_000_000, 'hr': 58};
        },
        readWindow: (_) async => throw StateError('locked'),
      ),
    );
    expect(find.text('Could not read saved heart rate'), findsOneWidget);

    broken = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('58'), findsOneWidget);
    expect(find.textContaining('Could not read stored heart rate'),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the hour chart takes in beats that arrive after it loaded',
      (t) async {
    final app = _paired();
    final now = DateTime.now().millisecondsSinceEpoch;
    _beat(app, 70, now - 3000);
    _beat(app, 71, now - 2000);
    _beat(app, 72, now - 1000);
    await _pump(
      t,
      app,
      LiveHrCard(
        readStored: () async => null,
        readWindow: (_) async => [
          for (var i = 0; i < 10; i++) (at: now - 600000 + i * 1000, hr: 60),
        ],
      ),
    );
    await t.tap(find.text('1h'));
    await t.pumpAndSettle();
    expect(find.textContaining('Showing 13 band HR samples'), findsOneWidget);
    expect(find.text('60–72 bpm'), findsOneWidget);

    _beat(app, 99, now);
    await t.pumpAndSettle();
    expect(find.textContaining('Showing 14 band HR samples'), findsOneWidget);
    expect(find.text('60–99 bpm'), findsOneWidget);
  });
}
