import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/pico/pico_data.dart';
import 'package:openstrap_edge/ui2/pico/pico_workout.dart';
import 'package:openstrap_edge/ui2/screens/log_workout.dart' show Suggestion;

Widget host(Widget child, {double scale = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  test('every sport offered is one the app knows', () {
    for (final key in kPicoSports) {
      expect(activityByName(key)?.typeKey, key, reason: key);
    }
  });
  final start = DateTime(2020, 1, 1, 18, 5).millisecondsSinceEpoch ~/ 1000;
  final found = Suggestion(
    id: 'found',
    startTs: start,
    endTs: start + 2520,
    avgBpm: 120,
    peakBpm: 150,
  );
  final saved = <String, dynamic>{
    'id': 'saved',
    'start_ts': start,
    'end_ts': start + 2520,
    'type': 'walking',
    'duration_min': 42,
    'calories': 200,
    'strain': 10.5,
  };

  testWidgets('shows found and saved workouts', (tester) async {
    await tester.pumpWidget(
      host(
        PicoWorkoutsCard(
          data: PicoWorkoutData(found: [found], saved: [saved]),
        ),
      ),
    );
    expect(find.textContaining('Found:'), findsOneWidget);
    expect(find.textContaining('18:05 to 18:47'), findsWidgets);
    expect(find.textContaining('average heart rate 120 bpm'), findsOneWidget);
    expect(find.text('Walking'), findsOneWidget);
    expect(find.textContaining('200 kcal'), findsOneWidget);
    expect(find.textContaining('strain 50%'), findsOneWidget);
    expect(find.text('No workouts today'), findsNothing);
  });

  testWidgets('empty and failed loads are distinct', (tester) async {
    await tester.pumpWidget(
      host(const PicoWorkoutsCard(data: PicoWorkoutData())),
    );
    expect(find.text('No workouts today'), findsOneWidget);
    await tester.pumpWidget(
      host(const PicoWorkoutsCard(data: PicoWorkoutData(failed: true))),
    );
    expect(find.text('Could not load workouts.'), findsOneWidget);
    expect(find.text('No workouts today'), findsNothing);
  });

  testWidgets(
    'review moves times in five minute steps and keeps them ordered',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: PicoWorkoutReview(suggestion: found)),
      );
      expect(find.text('18:05'), findsOneWidget);
      await tester.tap(find.text('Start + 5 min'));
      await tester.pump();
      expect(find.text('18:10'), findsOneWidget);
      await tester.tap(find.text('End - 5 min'));
      await tester.pump();
      expect(find.text('18:42'), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.text('Start + 5 min'));
        await tester.pump();
      }
      expect(find.text('18:40'), findsOneWidget);
      expect(find.text('18:45'), findsNothing);
    },
  );

  testWidgets('review cannot move the end into the future', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final recent = Suggestion(
      id: 'recent',
      startTs: now - 900,
      endTs: now - 60,
    );
    await tester.pumpWidget(
      MaterialApp(home: PicoWorkoutReview(suggestion: recent)),
    );
    final before = tester
        .widget<Text>(
          find
              .text(
                hhmm(DateTime.fromMillisecondsSinceEpoch((now - 60) * 1000)),
              )
              .first,
        )
        .data;
    await tester.tap(find.text('End + 5 min'));
    await tester.pump();
    expect(find.text(before!), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('workout views fit at scale $scale', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        host(
          PicoWorkoutsCard(
            data: PicoWorkoutData(found: [found], saved: [saved]),
          ),
          scale: scale,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              textScaler: TextScaler.linear(scale),
            ),
            child: PicoWorkoutReview(suggestion: found),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
  test('strain conversion uses the stored scale', () {
    expect(strainPercent(10.5), 50);
  });
}
