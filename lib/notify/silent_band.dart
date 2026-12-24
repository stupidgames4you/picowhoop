import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/day_label.dart';
import 'fired_keys.dart';
import 'notification_event.dart';
import 'notification_prefs.dart';
import 'notification_service.dart';

const _pendingKey = 'band_silent_pending_ms';
String bandAlertDayKey(DateTime day) => '${dayLabelOf(day)}:band_alert';

/// The 24-hour age is elapsed time; quiet hours use local calendar days.
tz.TZDateTime silentBandInstant(tz.TZDateTime lastData) {
  final due = lastData.add(const Duration(hours: 24));
  if (due.hour >= 22) {
    return tz.TZDateTime(due.location, due.year, due.month, due.day + 1, 8);
  }
  if (due.hour < 8) {
    return tz.TZDateTime(due.location, due.year, due.month, due.day, 8);
  }
  return due;
}

class SilentBand {
  static const _fired = FiredKeyStore();

  static Future<void> cancel() async {
    await NotificationService.instance.cancel(NotificationService.idBandSilent);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingKey);
  }

  static Future<void> arm(DateTime? lastData, {required bool paired}) async {
    final svc = NotificationService.instance;
    if (!await svc.migrateNotifications()) return;
    final nowBeforeCancel = DateTime.now();
    if (await silentAlreadyDue(nowBeforeCancel)) {
      await _fired.recordFired(bandAlertDayKey(nowBeforeCancel));
    }
    await cancel();
    if (!paired ||
        lastData == null ||
        !(await NotificationPrefs.load()).deviceEnabled) {
      return;
    }
    await svc.ensureTimezone();
    final now = tz.TZDateTime.now(tz.local);
    var due = silentBandInstant(tz.TZDateTime.from(lastData, tz.local));
    if (due.isBefore(now)) {
      // Already a day old while the app is running: the app itself says so.
      due = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, 8);
    }
    if (await _fired.hasFired(bandAlertDayKey(due))) {
      due = tz.TZDateTime(tz.local, due.year, due.month, due.day + 1, 8);
    }
    final prefs = await SharedPreferences.getInstance();
    final scheduled = await svc.scheduleOnce(
      id: NotificationService.idBandSilent,
      category: NotifCategory.device,
      title: 'No sync for a day',
      body: 'Open PicoWhoop near your band so last night isn’t lost.',
      at: due,
    );
    if (scheduled) await prefs.setInt(_pendingKey, due.millisecondsSinceEpoch);
  }

  /// A pending OS notification whose time has passed is treated as shown.
  static Future<bool> silentAlreadyDue(DateTime now) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final ms = p.getInt(_pendingKey);
    if (ms == null) return false;
    final due = DateTime.fromMillisecondsSinceEpoch(ms);
    return !due.isAfter(now) && dayLabelOf(due) == dayLabelOf(now);
  }

  static Future<void> afterBattery(DateTime now) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final ms = p.getInt(_pendingKey);
    if (ms == null) return;
    final due = DateTime.fromMillisecondsSinceEpoch(ms);
    if (dayLabelOf(due) != dayLabelOf(now) || !due.isAfter(now)) return;
    await NotificationService.instance.ensureTimezone();
    final local = tz.TZDateTime.from(due, tz.local);
    final next = tz.TZDateTime(
      tz.local,
      local.year,
      local.month,
      local.day + 1,
      8,
    );
    await NotificationService.instance.cancel(NotificationService.idBandSilent);
    await p.remove(_pendingKey);
    final scheduled = await NotificationService.instance.scheduleOnce(
      id: NotificationService.idBandSilent,
      category: NotifCategory.device,
      title: 'No sync for a day',
      body: 'Open PicoWhoop near your band so last night isn’t lost.',
      at: next,
    );
    if (scheduled) await p.setInt(_pendingKey, next.millisecondsSinceEpoch);
  }
}
