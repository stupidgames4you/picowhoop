// Tests for the persistent fire-once dedupe guard added for issue #136.
//
// NotificationCenter.emit must present a given dedupeKey to the OS at most once,
// persisted across restarts, while a fresh (e.g. next-day) key still fires and
// the existing category/quiet-hours gating is untouched. We inject a fake
// present sink (counts calls, no device) and a mocked SharedPreferences.
//
// NOTE — this suite runs with NO sqlite factory registered, so FiredKeyStore's
// atomic SQLite claim is unavailable and every test here exercises its DEGRADED
// SharedPreferences fallback. That's deliberate: the fallback is what runs when
// the DB is torn down mid-background-pass, and it must still dedupe. The atomic
// claim itself (and the legacy-list migration) is covered against a real DB in
// notification_claim_atomic_test.dart.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/data/day_label.dart';

import 'package:openstrap_edge/notify/fired_keys.dart';
import 'package:openstrap_edge/notify/notification_center.dart';
import 'package:openstrap_edge/notify/notification_event.dart';
import 'package:openstrap_edge/notify/notification_service.dart';
import 'package:openstrap_edge/notify/silent_band.dart';

/// Records every event handed to the OS layer so tests can assert call counts.
class _FakeSink {
  final List<NotificationEvent> shown = [];
  bool grant; // false simulates permission-denied (nothing actually shown)

  _FakeSink({this.grant = true});

  Future<bool> call(
    NotificationEvent e, {
    bool allowPermissionPrompt = true,
  }) async {
    if (!grant) return false;
    shown.add(e);
    return true;
  }
}

/// A sink that parks inside the present call until [release] is called, so a
/// test can hold one emit mid-critical-section and prove a second overlapping
/// emit is serialised behind it. [calls] counts entries into present.
///
/// [entered] fires the moment an emit first reaches the parked point, so tests
/// order on that signal rather than a scheduler-dependent delay.
class _GatedSink {
  int calls = 0;
  final List<String> keys = [];
  final Completer<void> _gate = Completer<void>();
  final Completer<void> _entered = Completer<void>();

  /// Completes when the first emit reaches (enters) the present call.
  Future<void> get entered => _entered.future;

  Future<bool> call(
    NotificationEvent e, {
    bool allowPermissionPrompt = true,
  }) async {
    calls++;
    keys.add(e.dedupeKey);
    if (!_entered.isCompleted) _entered.complete();
    await _gate.future;
    return true;
  }

  void release() => _gate.complete();
}

/// TODAY's label, never a hardcoded date.
///
/// These keys are date-PREFIXED, and `FiredKeyStore` prunes dated flags older
/// than [FiredKeyStore.retentionDays] (14). A literal date is therefore a time
/// bomb: it works while it is recent, then on one particular morning ages out
/// of the retention window and every dedupe assertion in this file starts
/// failing at once -- with no code change and nothing to point at.
///
/// That is exactly what happened. This suite was written around a fixed date in
/// July, passed CI on 2026-08-04 while it was 12 days old, and began failing
/// once it fell outside the window. Anchoring to `todayLabel()` keeps the keys
/// inside the retention window permanently, which is the condition the dedupe
/// guard is actually specified against.
final String _today = todayLabel();
final String _tomorrow = _dayLabelOffset(1);

String _dayLabelOffset(int days) {
  final today = DateTime.now();
  final d = DateTime(today.year, today.month, today.day + days, 12);
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

NotificationEvent _ev(
  String dedupeKey, {
  NotifCategory category = NotifCategory.device,
  NotifPriority priority = NotifPriority.critical,
  String? date,
}) => NotificationEvent(
  dedupeKey: dedupeKey,
  category: category,
  osId: NotificationService.idLowBattery,
  priority: priority,
  title: 't',
  body: 'b',
  date: date ?? _today,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final center = NotificationCenter.instance;
  late Future<bool> Function(NotificationEvent, {bool allowPermissionPrompt})
  original;

  setUp(() {
    // Quiet hours off + all categories on, so gating never interferes with the
    // dedupe-focused tests (the gating tests set their own values).
    SharedPreferences.setMockInitialValues({'notif_quiet_enabled': false});
    original = center.presentSink;
    final now = DateTime.now();
    center.clock = () => DateTime(now.year, now.month, now.day, 12);
  });

  tearDown(() {
    center.presentSink = original;
    center.clock = DateTime.now;
  });

  group('daily band alert guard', () {
    test('same day presents once and survives a new sink', () async {
      final first = _FakeSink();
      center.presentSink = first.call;
      expect(await center.emit(_ev('$_today:battery')), isTrue);
      expect(
        await const FiredKeyStore().hasFired(bandAlertDayKey(center.clock())),
        isTrue,
      );
      final restarted = _FakeSink();
      center.presentSink = restarted.call;
      expect(await center.emit(_ev('$_today:another')), isFalse);
      expect(first.shown.length, 1);
      expect(restarted.shown, isEmpty);
    });

    test('next day may present again', () async {
      final sink = _FakeSink();
      center.presentSink = sink.call;
      expect(await center.emit(_ev('$_today:battery')), isTrue);
      final today = DateTime.now();
      final d = DateTime(today.year, today.month, today.day + 1, 12);
      center.clock = () => DateTime(d.year, d.month, d.day, 12);
      expect(
        await center.emit(_ev('$_tomorrow:battery', date: _tomorrow)),
        isTrue,
      );
      expect(sink.shown.length, 2);
    });

    test('permission denial leaves the day free', () async {
      center.presentSink = _FakeSink(grant: false).call;
      expect(await center.emit(_ev('$_today:battery')), isFalse);
      final granted = _FakeSink();
      center.presentSink = granted.call;
      expect(await center.emit(_ev('$_today:battery')), isTrue);
      expect(granted.shown.length, 1);
    });

    test('overlapping emits with different keys show once', () async {
      final sink = _GatedSink();
      center.presentSink = sink.call;
      final first = center.emit(_ev('$_today:a'));
      final second = center.emit(_ev('$_today:b'));
      await sink.entered;
      expect(sink.calls, 1);
      sink.release();
      final results = await Future.wait([first, second]);
      expect(results.where((shown) => shown).length, 1);
      expect(sink.calls, 1);
    });

    test('overlapping emits of the same key show once', () async {
      final sink = _GatedSink();
      center.presentSink = sink.call;
      final event = _ev('$_today:battery');
      final first = center.emit(event);
      final second = center.emit(event);
      await sink.entered;
      expect(sink.calls, 1);
      sink.release();
      final results = await Future.wait([first, second]);
      expect(results.where((shown) => shown).length, 1);
      expect(sink.calls, 1);
    });

    test('removed health and workout alerts are refused', () async {
      final sink = _FakeSink();
      center.presentSink = sink.call;
      expect(
        await center.emit(
          _ev('$_today:stress', category: NotifCategory.health),
        ),
        isFalse,
      );
      expect(
        await center.emit(
          _ev('$_today:workout', category: NotifCategory.reminders),
        ),
        isFalse,
      );
      expect(sink.shown, isEmpty);
    });
  });

  group('FiredKeyStore per-key + retention (degraded mode)', () {
    // A local YYYY-MM-DD offset from today, for retention-window assertions.
    // dayLabelOf, not raw toIso8601String: day labels are LOCAL everywhere, and
    // the store's own cutoff is computed the same way.
    String dayOffset(int days) =>
        dayLabelOf(DateTime.now().add(Duration(days: days)));

    test('hasFired reflects recordFired', () async {
      SharedPreferences.setMockInitialValues({});
      const store = FiredKeyStore();
      expect(await store.hasFired('a'), isFalse);
      await store.recordFired('a');
      expect(await store.hasFired('a'), isTrue);
    });

    test(
      'independent per-key flags — a record never clobbers another key',
      () async {
        SharedPreferences.setMockInitialValues({});
        const store = FiredKeyStore();
        await store.recordFired('${dayOffset(0)}:a');
        await store.recordFired('${dayOffset(0)}:b');
        await store.recordFired(
          '${dayOffset(0)}:a',
        ); // repeat — idempotent no-op
        expect(await store.hasFired('${dayOffset(0)}:a'), isTrue);
        expect(await store.hasFired('${dayOffset(0)}:b'), isTrue);
      },
    );

    test(
      'prune drops date-prefixed flags older than the retention window',
      () async {
        // Seed a clearly-stale dated flag directly (bypassing recordFired, whose
        // own prune would eat it immediately), plus a within-window one.
        final stale =
            '${dayOffset(-(FiredKeyStore.retentionDays + 5))}:low_read';
        final fresh = '${dayOffset(-1)}:low_read';
        SharedPreferences.setMockInitialValues({
          'notif_fired:$stale': true,
          'notif_fired:$fresh': true,
        });
        const store = FiredKeyStore();
        // Any record triggers a prune pass.
        await store.recordFired('${dayOffset(0)}:trigger');
        expect(await store.hasFired(stale), isFalse); // pruned
        expect(await store.hasFired(fresh), isTrue); // retained
      },
    );

    test(
      'prune leaves undated keys (e.g. alarm_fired:<epoch>) untouched',
      () async {
        SharedPreferences.setMockInitialValues({
          'notif_fired:alarm_fired:12345': true,
        });
        const store = FiredKeyStore();
        await store.recordFired('${dayOffset(0)}:trigger');
        expect(await store.hasFired('alarm_fired:12345'), isTrue);
      },
    );
  });
}
