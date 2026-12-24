import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
// The platform instance must be restored after the mocked Android scheduler.
// ignore: depend_on_referenced_packages
import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:openstrap_edge/notify/notification_center.dart';
import 'package:openstrap_edge/notify/device_alerts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:openstrap_edge/notify/notification_event.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:openstrap_edge/notify/notification_service.dart';
import 'package:openstrap_edge/notify/silent_band.dart';

class _DeviceSink implements DeviceAlertSink {
  final shown = <NotificationEvent>[];
  @override
  Future<bool> show(NotificationEvent event) async {
    shown.add(event);
    return true;
  }

  @override
  Future<void> cancel(int id) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);
  tearDown(() => NotificationCenter.instance.clock = DateTime.now);

  test(
    'only the two band alerts are allowed and only silence can be scheduled',
    () {
      expect(NotificationService.bandAlertIds, {
        NotificationService.idLowBattery,
        NotificationService.idBandSilent,
      });
      expect(NotificationService.schedulableIds, {
        NotificationService.idBandSilent,
      });
      for (final id in [
        NotificationService.idCharging,
        NotificationService.idWindDown,
        NotificationService.idWaterBase,
        NotificationService.idMedsBase,
        -1,
      ]) {
        expect(NotificationService.maySchedule(id), isFalse);
      }
    },
  );

  test('silent time uses 24 elapsed hours and respects quiet hours', () {
    final zone = tz.getLocation('Europe/London');
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 2, 1, 12)),
      tz.TZDateTime(zone, 2026, 2, 2, 12),
    );
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 2, 1, 23)),
      tz.TZDateTime(zone, 2026, 2, 3, 8),
    );
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 2, 1, 3)),
      tz.TZDateTime(zone, 2026, 2, 2, 8),
    );
  });

  test('silent time respects the exact 08:00 and 22:00 boundaries', () {
    final zone = tz.getLocation('Europe/Paris');
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 2, 1, 8)),
      tz.TZDateTime(zone, 2026, 2, 2, 8),
    );
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 2, 1, 22)),
      tz.TZDateTime(zone, 2026, 2, 3, 8),
    );
  });

  test('quiet-hour adjustment uses local calendar dates across DST', () {
    final zone = tz.getLocation('Europe/Paris');
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 3, 28, 1)),
      tz.TZDateTime(zone, 2026, 3, 29, 8),
    );
    expect(
      silentBandInstant(tz.TZDateTime(zone, 2026, 10, 24, 23)),
      tz.TZDateTime(zone, 2026, 10, 26, 8),
    );
  });
  test('migration retries a failed cancel and only runs once', () async {
    SharedPreferences.setMockInitialValues({
      'notif_device': false,
      'notif_water': true,
    });
    final svc = NotificationService.instance;
    var calls = 0;
    svc.debugCancelAll = () async => ++calls > 1;
    try {
      expect(await svc.migrateNotifications(), isFalse);
      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(NotificationService.migrationKey), isNull);
      expect(prefs.getBool('notif_water'), isTrue);
      expect(await svc.migrateNotifications(), isTrue);
      expect(await svc.migrateNotifications(), isTrue);
      prefs = await SharedPreferences.getInstance();
      expect(calls, 2);
      expect(prefs.getBool('notif_water'), isFalse);
      expect(prefs.getBool('notif_device'), isFalse);
    } finally {
      svc.debugCancelAll = null;
    }
  });

  test('battery hours, daily limit, next day, and device switch', () async {
    SharedPreferences.setMockInitialValues({});
    final center = NotificationCenter.instance;
    final original = center.presentSink;
    final today = DateTime.now();
    var hour = 7;
    var minute = 59;
    var day = 0;
    var calls = 0;
    center.clock = () =>
        DateTime(today.year, today.month, today.day + day, hour, minute);
    center.presentSink = (e, {bool allowPermissionPrompt = true}) async {
      calls++;
      return true;
    };
    final event = NotificationEvent(
      dedupeKey: 'battery',
      category: NotifCategory.device,
      title: 'Low battery',
      body: '',
      date: 'today',
      osId: NotificationService.idLowBattery,
    );
    try {
      expect(await center.emit(event), isFalse);
      hour = 22;
      minute = 0;
      expect(await center.emit(event), isFalse);
      hour = 8;
      expect(await center.emit(event), isTrue);
      expect(await center.emit(event), isFalse);
      day = 1;
      hour = 12;
      expect(await center.emit(event), isTrue);
      day = 2;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('notif_device', false);
      expect(await center.emit(event), isFalse);
      expect(calls, 2);
    } finally {
      center.clock = DateTime.now;
      center.presentSink = original;
    }
  });

  test('charging emits nothing even with a low battery', () async {
    final sink = _DeviceSink();
    SharedPreferences.setMockInitialValues({});
    final alerts = DeviceAlerts(sink: sink);
    alerts.onDeviceState(
      batteryPct: 5,
      charging: true,
      chargingTs: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    await alerts.settled;
    expect(sink.shown, isEmpty);
  });

  group('silent scheduling', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final svc = NotificationService.instance;
    FlutterLocalNotificationsPlatform? oldPlatform;
    final calls = <MethodCall>[];

    setUp(() {
      SharedPreferences.setMockInitialValues({
        NotificationService.migrationKey: true,
      });
      try {
        oldPlatform = FlutterLocalNotificationsPlatform.instance;
      } catch (_) {
        oldPlatform = null;
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      svc.debugRequestPermission = () async => true;
      svc.debugProbePermission = () async => true;
      svc.invalidatePermissionCache();
      tz.setLocalLocation(tz.UTC);
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      if (oldPlatform != null) {
        FlutterLocalNotificationsPlatform.instance = oldPlatform!;
      }
      debugDefaultTargetPlatformOverride = null;
      svc.debugRequestPermission = null;
      svc.debugProbePermission = null;
      svc.invalidatePermissionCache();
      NotificationCenter.instance.clock = DateTime.now;
      NotificationCenter.instance.presentSink = svc.presentEvent;
    });

    test('show and one-shot refuse other ids and categories', () async {
      final forbiddenIds = <int>{
        -1,
        0,
        9999,
        NotificationService.idCharging,
        NotificationService.idWindDown,
        NotificationService.idWeeklyRecap,
        NotificationService.idJournalLog,
        NotificationService.idMorningBrief,
        NotificationService.idEveningBrief,
        NotificationService.idAlarmLatchFailed,
        NotificationService.idAlarmNightCheck,
        NotificationService.idStillness,
        NotificationService.idCheckIn,
        for (var i = 0; i < NotificationService.maxMedSlots; i++)
          NotificationService.idMedsBase + i,
        for (var i = 0; i < NotificationService.maxWaterSlots; i++)
          NotificationService.idWaterBase + i,
      };
      for (final id in forbiddenIds) {
        for (final category in NotifCategory.values) {
          final event = NotificationEvent(
            dedupeKey: 'test',
            category: category,
            title: 'test',
            body: '',
            date: '2026-01-01',
            osId: id,
          );
          expect(await svc.presentEvent(event), isFalse);
          expect(
            await svc.scheduleOnce(
              id: id,
              category: category,
              title: 'test',
              body: '',
              at: DateTime.now().add(const Duration(days: 3)),
            ),
            isFalse,
          );
        }
      }
      expect(
        await svc.scheduleOnce(
          id: NotificationService.idLowBattery,
          category: NotifCategory.device,
          title: 'test',
          body: '',
          at: DateTime.now().add(const Duration(days: 3)),
        ),
        isFalse,
      );
      for (final category in NotifCategory.values) {
        if (category != NotifCategory.device) {
          final wrongCategory = NotificationEvent(
            dedupeKey: 'test',
            category: category,
            title: 'test',
            body: '',
            date: '2026-01-01',
            osId: NotificationService.idLowBattery,
          );
          expect(await svc.presentEvent(wrongCategory), isFalse);
          final wrongSilent = NotificationEvent(
            dedupeKey: 'test',
            category: category,
            title: 'test',
            body: '',
            date: '2026-01-01',
            osId: NotificationService.idBandSilent,
          );
          expect(await svc.presentEvent(wrongSilent), isFalse);
          expect(
            await svc.scheduleOnce(
              id: NotificationService.idBandSilent,
              category: category,
              title: 'test',
              body: '',
              at: DateTime.now().add(const Duration(days: 3)),
            ),
            isFalse,
          );
        }
      }
    });

    test('daily and weekly schedules never reach the platform', () async {
      for (final id in [
        NotificationService.idBandSilent,
        NotificationService.idCharging,
        NotificationService.idWindDown,
        NotificationService.idMedsBase,
      ]) {
        for (final category in NotifCategory.values) {
          await svc.scheduleDaily(
            id: id,
            category: category,
            title: 'test',
            body: '',
            hour: 12,
            minute: 0,
          );
          await svc.scheduleWeekly(
            id: id,
            category: category,
            title: 'test',
            body: '',
            weekday: DateTime.monday,
            hour: 12,
            minute: 0,
          );
        }
      }
      expect(
        calls.where((call) => call.method.toLowerCase().contains('schedule')),
        isEmpty,
      );
    });

    test(
      'overdue data schedules tomorrow at 08:00, never immediately',
      () async {
        final before = tz.TZDateTime.now(tz.local);
        await SilentBand.arm(
          DateTime.now().subtract(const Duration(days: 3)),
          paired: true,
        );
        final scheduled = calls
            .where((c) => c.method == 'zonedSchedule')
            .toList();
        expect(scheduled.length, 1);
        final args = Map<Object?, Object?>.from(
          scheduled.single.arguments as Map,
        );
        final due = DateTime.parse(args['scheduledDateTime'] as String);
        final expected = DateTime(before.year, before.month, before.day + 1, 8);
        expect(due, expected);
        expect(calls.where((c) => c.method == 'show'), isEmpty);
      },
    );

    test('battery today moves pending silence to next day 08:00', () async {
      final today = DateTime.now();
      final now = DateTime(today.year, today.month, today.day + 1, 12);
      final noon = now;
      final pending = DateTime(now.year, now.month, now.day, 18);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        'band_silent_pending_ms',
        pending.millisecondsSinceEpoch,
      );
      final center = NotificationCenter.instance;
      center.clock = () => noon;
      center.presentSink = (e, {bool allowPermissionPrompt = true}) async =>
          true;
      expect(
        await center.emit(
          NotificationEvent(
            dedupeKey: 'battery',
            category: NotifCategory.device,
            title: 'Low battery',
            body: '',
            date: 'today',
            osId: NotificationService.idLowBattery,
          ),
        ),
        isTrue,
      );
      final scheduled = calls
          .where((c) => c.method == 'zonedSchedule')
          .toList();
      expect(scheduled.length, 1);
      final args = Map<Object?, Object?>.from(
        scheduled.single.arguments as Map,
      );
      final due = DateTime.parse(args['scheduledDateTime'] as String);
      expect(
        due,
        DateTime(
          pending.toUtc().year,
          pending.toUtc().month,
          pending.toUtc().day + 1,
          8,
        ),
      );
      expect(prefs.getInt('band_silent_pending_ms'), isNotNull);
    });
  });
}
