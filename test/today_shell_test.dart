import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/today_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Start each test from exactly [values]. [Prefs] caches its instance for the
/// life of the process, so without the reset the second test reads the first
/// test's answers.
Future<void> _stored(Map<String, Object> values) async {
  Prefs.debugReset();
  SharedPreferences.setMockInitialValues(values);
  await Prefs.ensureLoaded();
}

void main() {
  tearDown(Prefs.debugReset);

  test('bootstrap ships ledger once, over an older choice', () async {
    await _stored({TodayShellPrefs.storageKey: 'classic'});
    TodayShellPrefs.bootstrapAfterPrefsLoad();
    expect(TodayShellPrefs.resolve(), TodayShellStyle.ledger);
    expect(Prefs.getString(TodayShellPrefs.storageKey, ''), 'ledger');
    expect(Prefs.getBool(TodayShellPrefs.shippedKey, false), true);
    // Idempotent: a choice made after it shipped survives the next launch.
    TodayShellPrefs.set(TodayShellStyle.classic);
    TodayShellPrefs.bootstrapAfterPrefsLoad();
    expect(TodayShellPrefs.resolve(), TodayShellStyle.classic);
  });

  test('resolve defaults to ledger', () async {
    await _stored({});
    expect(TodayShellPrefs.resolve(), TodayShellStyle.ledger);
  });

  test('resolve respects explicit classic', () async {
    await _stored({TodayShellPrefs.storageKey: 'classic'});
    expect(TodayShellPrefs.resolve(), TodayShellStyle.classic);
  });

  test('a stored liquid reads as the layout it drew', () async {
    await _stored({TodayShellPrefs.storageKey: 'liquid'});
    expect(TodayShellPrefs.resolve(), TodayShellStyle.classic);
  });

  test('an unknown stored value falls back to ledger', () async {
    await _stored({TodayShellPrefs.storageKey: 'nonsense'});
    expect(TodayShellPrefs.resolve(), TodayShellStyle.ledger);
  });

  test('the settings row never offers liquid', () {
    expect(TodayShellPrefs.nextAfter(TodayShellStyle.classic),
        TodayShellStyle.ledger);
    expect(TodayShellPrefs.nextAfter(TodayShellStyle.ledger),
        TodayShellStyle.classic);
    expect(TodayShellPrefs.nextAfter(TodayShellStyle.liquid),
        TodayShellStyle.classic);
  });
}
