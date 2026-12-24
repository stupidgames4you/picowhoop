// Today home shell — byte-identical keys to NOOP StrandDesign [TodayShellStyle].
//
// Ledger is the default on Edge (Windows/web preview included). Classic keeps
// [RingTrio]. Liquid exists only so a stored value from NOOP still parses: it
// has no look of its own here, so it is not offered and reads as Classic.

import 'package:flutter/foundation.dart';

import '../state/prefs.dart';

enum TodayShellStyle { classic, liquid, ledger }

abstract final class TodayShellPrefs {
  static const storageKey = 'noop.todayShell';
  static const legacyLiquidKey = 'noop.liquidTodayEnabled';

  /// The layouts a person can pick.
  static const selectable = [TodayShellStyle.classic, TodayShellStyle.ledger];

  /// The next layout the Settings row cycles to.
  static TodayShellStyle nextAfter(TodayShellStyle current) =>
      selectable[(selectable.indexOf(current) + 1) % selectable.length];

  static TodayShellStyle resolve() {
    final raw = Prefs.getString(storageKey, '');
    if (raw.isEmpty) return TodayShellStyle.ledger;
    if (raw == TodayShellStyle.liquid.name) return TodayShellStyle.classic;
    return selectable.firstWhere(
      (s) => s.name == raw,
      orElse: () => TodayShellStyle.ledger,
    );
  }

  static void set(TodayShellStyle style) {
    Prefs.setString(storageKey, style.name);
    Prefs.setBool(legacyLiquidKey, style == TodayShellStyle.liquid);
    TodayShellNotifier.instance.notify();
  }

  static bool get usesLedgerChrome => resolve() == TodayShellStyle.ledger;

  /// One-shot: ship Ledger as the Edge home default (persists + rebuilds Home).
  static const shippedKey = 'noop.todayShell.ledgerDefaultShipped';

  /// Call once after [Prefs.ensureLoaded] in `main()`.
  static void bootstrapAfterPrefsLoad() {
    if (!Prefs.loaded) return;
    if (Prefs.getBool(shippedKey, false)) return;
    Prefs.setBool(shippedKey, true);
    set(TodayShellStyle.ledger);
  }
}

/// Bumps when the shell changes so [HomeScreen] can rebuild without a restart.
class TodayShellNotifier extends ChangeNotifier {
  TodayShellNotifier._();
  static final instance = TodayShellNotifier._();

  void notify() => notifyListeners();
}
