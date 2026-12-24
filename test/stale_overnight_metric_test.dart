import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';

void main() {
  test(
    'a September overnight is never shown as a current Today sleep ring',
    () {
      final septemberSleep = {'value': 438, 'confidence': .9, 'tier': 'HIGH'};
      final today = {
        'status': {
          'today_day': '2026-10-15',
          'overnight_day': '2026-09-19',
          'overnight_state': 'missing',
          'showing_prior_overnight': true,
        },
      };

      final metric = overnightMetric(today, septemberSleep);

      expect(metric.value, isNull);
      expect(
        metric.note,
        contains('Nothing from last night has reached the app'),
      );
    },
  );
}
